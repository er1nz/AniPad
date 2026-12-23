import asyncio
import json
import unittest
from unittest.mock import AsyncMock, patch
from websockets.asyncio.client import connect
from websockets.asyncio.server import serve
from websockets.exceptions import ConnectionClosed, InvalidStatus
from server import Rooms, RequestError, TTL, process_request

MEDIA = dict(url='https://animelib.org/ru/anime/15--a/watch?episode=1', position=12, playing=True)

class RoomTests(unittest.TestCase):
    def test_expiry_validation_and_limits(self):
        now = [10]
        rooms = Rooms(lambda: now[0])
        code = rooms.join(dict(type='create', **MEDIA), 'member')
        now[0] += TTL + 1
        rooms.cleanup()
        self.assertIn(code, rooms.rooms)
        rooms.rooms[code]['members'].clear()
        rooms.cleanup()
        self.assertNotIn(code, rooms.rooms)
        for query in ['episode=1&episode=2', 'team=1', 'episode=x', 'episode=1&token=12',
                      'team=1&episode=1', '%65pisode=1', 'episode=%31', 'episode=1&translation_type=2&team=3']:
            with self.assertRaises(RequestError):
                rooms.join(dict(type='create', **(MEDIA | dict(url='https://animelib.org/ru/anime/15--a/watch?' + query))), 'x')
        for value in [float('nan'), float('inf'), -1, True, 604801, '0']:
            with self.assertRaises(RequestError):
                rooms.join(dict(type='create', **(MEDIA | dict(position=value))), 'x')
        rooms.limit('join', 'ip', 2, 1)
        with self.assertRaisesRegex(RequestError, 'limited'):
            rooms.limit('join', 'ip', 2, 1)
        now[0] += 60
        rooms.limit('join', 'ip', 2, 1)

class SocketTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.rooms = Rooms()
        self.server = await serve(self.rooms.handler, '127.0.0.1', 0, process_request=process_request, max_size=8192)
        self.port = self.server.sockets[0].getsockname()[1]
        self.uri = f'ws://127.0.0.1:{self.port}/ws'

    async def asyncTearDown(self):
        self.server.close()
        await self.server.wait_closed()

    async def recv(self, ws):
        return json.loads(await asyncio.wait_for(ws.recv(), 2))

    async def test_transit_compensation_is_per_listener_and_only_while_playing(self):
        rooms = Rooms(lambda: 0)
        code = rooms.join(dict(MEDIA, type='create'), 'host')
        rooms.update(code, dict(MEDIA, type='update', revision=1), 0.12)
        state = rooms.state(code)
        self.assertAlmostEqual(state['position'], 12.06)
        for rtt, expected in [(0, 12.06), (0.18, 12.15), (3, 12.21)]:
            listener = AsyncMock(latency=rtt)
            await rooms.send(listener, state)
            self.assertAlmostEqual(json.loads(listener.send.call_args.args[0])['position'], expected)
        rooms.update(code, dict(MEDIA, type='update', playing=False, revision=2), 0.12)
        await rooms.send(listener, rooms.state(code))
        self.assertEqual(json.loads(listener.send.call_args.args[0])['position'], 12)

    async def test_sync_conflict_episode_reconnect_snapshot(self):
        async with connect(self.uri) as a, connect(self.uri) as b:
            await a.send(json.dumps(dict(type='create', **MEDIA)))
            initial = await self.recv(a)
            self.assertEqual(initial['revision'], 1)
            await b.send(json.dumps(dict(type='join', code=initial['code'])))
            self.assertEqual((await self.recv(b))['code'], initial['code'])
            await a.send(json.dumps(dict(type='update', revision=1, **(MEDIA | dict(position=30, playing=False)))))
            paused = await self.recv(a)
            self.assertEqual(paused, await self.recv(b))
            await b.send(json.dumps(dict(type='update', revision=1, **MEDIA)))
            self.assertEqual(await self.recv(b), paused)
            await a.send(json.dumps(dict(type='update', revision=2, **(MEDIA | dict(url=MEDIA['url'].replace('episode=1','episode=2'), position=0)))))
            switched = await self.recv(a)
            self.assertEqual(switched, await self.recv(b))
            self.assertIn('episode=2', switched['url'])
            with patch('server.SNAPSHOT_INTERVAL', .01):
                task = asyncio.create_task(self.rooms.snapshots())
                try:
                    self.assertEqual((await self.recv(a))['revision'], 3)
                    self.assertEqual((await self.recv(b))['revision'], 3)
                finally:
                    task.cancel()
                    with self.assertRaises(asyncio.CancelledError):
                        await task
        async with connect(self.uri) as c:
            await c.send(json.dumps(dict(type='join',code=initial['code'])))
            self.assertEqual((await self.recv(c))['revision'], 3)

    async def test_invalid_missing_full_and_spam(self):
        for raw, error in [('[]','invalid'), ('{','invalid'), (json.dumps(dict(type='join',code='A'*10)),'missing'), (b'{}','invalid')]:
            async with connect(self.uri) as ws:
                await ws.send(raw)
                self.assertEqual((await self.recv(ws))['error'], error)
                with self.assertRaises(ConnectionClosed):
                    await ws.recv()
        with patch('server.MAX_CLIENTS',0):
            async with connect(self.uri) as ws:
                self.assertEqual((await self.recv(ws))['error'], 'full')
        with patch.object(self.rooms, 'limit', side_effect=RequestError('limited')):
            async with connect(self.uri) as ws:
                self.assertEqual((await self.recv(ws))['error'], 'limited')
        async with connect(self.uri) as ws:
            await ws.send('x'*8193)
            with self.assertRaises(ConnectionClosed):
                await ws.recv()

    async def test_room_scope_and_capacity(self):
        async with connect(self.uri) as host:
            await host.send(json.dumps(dict(type='create', **MEDIA)))
            state = await self.recv(host)
            with patch('server.MAX_MEMBERS', 1):
                async with connect(self.uri) as guest:
                    await guest.send(json.dumps(dict(type='join', code=state['code'])))
                    self.assertEqual(await self.recv(guest), {'error': 'full'})
            change = dict(MEDIA, type='update', revision=1, url=MEDIA['url'].replace('15--a', '16--b'))
            await host.send(json.dumps(change))
            self.assertEqual(await self.recv(host), {'error': 'invalid'})
            self.assertEqual(self.rooms.state(state['code'])['url'], MEDIA['url'])

    async def test_health_and_origin(self):
        reader, writer = await asyncio.open_connection('127.0.0.1',self.port)
        writer.write(b'GET /healthz HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n')
        await writer.drain()
        self.assertIn(b'200 OK', await reader.read())
        writer.close()
        await writer.wait_closed()
        for uri, kwargs in [(self.uri,dict(origin='https://example.org')), (self.uri+'?code=secret',{})]:
            with self.assertRaises(InvalidStatus):
                async with connect(uri,**kwargs):
                    pass

if __name__ == '__main__':
    unittest.main()
