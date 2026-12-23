"""Single-process AniPad WebSocket room server."""
import argparse
import asyncio
import contextlib
import http
import json
import logging
import math
import os
import re
import secrets
import string
import time
from urllib.parse import urlsplit
from websockets.asyncio.server import serve
from websockets.exceptions import ConnectionClosed

MAX_BODY = 8192
MAX_ROOMS = 1000
MAX_CLIENTS = 512
MAX_MEMBERS = 12
TTL = 21600
SNAPSHOT_INTERVAL = 12
ALPHABET = string.ascii_uppercase + string.digits
EPISODE = re.compile(
    r'https://animelib\.org/ru/anime/[A-Za-z0-9_-]+/watch\?episode=[0-9]{1,16}'
    r'(?:&team=[0-9]{1,16})?(?:&translation_type=[0-9]{1,16})?'
)


class RequestError(Exception):
    pass


def in_transit(position, playing, rtt):
    # Keep unusually slow pongs from turning into visible seeks.
    return min(position + min(rtt / 2, 0.15), 604800) if playing else position


def playback(data):
    url, position, playing = (data.get(key) for key in ('url', 'position', 'playing'))
    if not isinstance(url, str) or len(url) > 4096 or not EPISODE.fullmatch(url):
        raise RequestError('Invalid URL')
    if type(position) not in (int, float) or not math.isfinite(position) or not 0 <= position <= 604800:
        raise RequestError('Invalid position')
    if type(playing) is not bool:
        raise RequestError('Invalid playing')
    return url, float(position), playing


class Rooms:
    def __init__(self, clock=time.monotonic):
        self.clock = clock
        self.rooms = {}
        self.clients = set()
        self.rates = {}

    def limit(self, action, ip, global_limit, ip_limit):
        now = self.clock()
        for key, limit in [((action, ip), ip_limit), ((action, '*'), global_limit)]:
            if key not in self.rates and len(self.rates) >= 8192:
                raise RequestError('limited')
            start, count = self.rates.get(key, (now, 0))
            if now - start >= 60:
                start, count = now, 0
            if count >= limit:
                raise RequestError('limited')
            self.rates[key] = (start, count + 1)

    def cleanup(self):
        now = self.clock()
        self.rates = {k: v for k, v in self.rates.items() if now - v[0] < 60}
        self.rooms = {k: r for k, r in self.rooms.items() if r['members'] or now - r['seen'] < TTL}

    def state(self, code):
        r = self.rooms[code]
        position = r['position'] + (self.clock() - r['updated'] if r['playing'] else 0)
        return {k: r[k] for k in ('url', 'playing', 'revision')} | {'code': code, 'position': min(position, 604800)}

    def join(self, data, ws):
        self.cleanup()
        if data.get('type') == 'create':
            url, position, playing = playback(data)
            if len(self.rooms) >= MAX_ROOMS:
                raise RequestError('full')
            code = ''.join(secrets.choice(ALPHABET) for _ in range(10))
            while code in self.rooms:
                code = ''.join(secrets.choice(ALPHABET) for _ in range(10))
            self.rooms[code] = dict(url=url, position=position, playing=playing, revision=1,
                                    updated=self.clock(), seen=self.clock(), members=set())
        elif data.get('type') == 'join':
            code = data.get('code')
            if not isinstance(code, str) or re.fullmatch('[A-Z0-9]{10}', code) is None:
                raise RequestError('invalid')
            if code not in self.rooms:
                raise RequestError('missing')
        else:
            raise RequestError('invalid')
        r = self.rooms[code]
        if len(r['members']) >= MAX_MEMBERS:
            raise RequestError('full')
        r['members'].add(ws)
        return code

    def update(self, code, data, rtt):
        if data.get('type') != 'update' or type(data.get('revision')) is not int or data['revision'] < 1:
            raise RequestError('invalid')
        url, position, playing = playback(data)
        r = self.rooms[code]
        if urlsplit(url).path != urlsplit(r['url']).path:
            raise RequestError('invalid')
        if data['revision'] != r['revision']:
            return False
        r.update(url=url, position=in_transit(position, playing, rtt), playing=playing, revision=r['revision'] + 1,
                 updated=self.clock(), seen=self.clock())
        return True

    async def send(self, ws, state):
        if state.get('playing'):
            state = dict(state, position=in_transit(state['position'], True, ws.latency))
        try:
            async with asyncio.timeout(3):
                await ws.send(json.dumps(state, allow_nan=False))
        except (ConnectionClosed, TimeoutError):
            ws.transport.abort()

    async def broadcast(self, code):
        state = self.state(code)
        await asyncio.gather(*(self.send(ws, state) for ws in tuple(self.rooms[code]['members'])))

    async def handler(self, ws):
        ip = str(ws.remote_address[0]) if ws.remote_address else 'unknown'
        code = None
        window, count = self.clock(), 0
        try:
            if len(self.clients) >= MAX_CLIENTS:
                raise RequestError('full')
            self.limit('connect', ip, 1200, 120)
            self.clients.add(ws)
            async with asyncio.timeout(10):
                raw = await ws.recv()
            data = self.decode(raw)
            if data.get('type') == 'create':
                self.limit('create', ip, 120, 10)
            else:
                self.limit('join', ip, 600, 60)
            code = self.join(data, ws)
            await self.send(ws, self.state(code))
            # shortcut: connections last 24 hours, reconnect by room code for longer sessions.
            async with asyncio.timeout(86400):
                async for raw in ws:
                    if self.clock() - window >= 60:
                        window, count = self.clock(), 0
                    count += 1
                    if count > 120:
                        raise RequestError('limited')
                    self.limit('message', ip, 12000, 1200)
                    data = self.decode(raw)
                    if self.update(code, data, ws.latency):
                        await self.broadcast(code)
                    else:
                        await self.send(ws, self.state(code))
        except RequestError as error:
            message = str(error)
            await self.send(ws, {'error': message if message in ('missing', 'limited', 'full') else 'invalid'})
            await ws.close(code=1008)
        except (ValueError, OverflowError, RecursionError, TimeoutError):
            await self.send(ws, {'error': 'invalid'})
            await ws.close(code=1008)
        except ConnectionClosed:
            pass
        finally:
            self.clients.discard(ws)
            if code is not None:
                self.rooms[code]['members'].discard(ws)
                self.rooms[code]['seen'] = self.clock()

    @staticmethod
    def decode(raw):
        if not isinstance(raw, str):
            raise RequestError('invalid')
        data = json.loads(raw)
        if not isinstance(data, dict):
            raise RequestError('invalid')
        return data

    async def snapshots(self):
        while True:
            await asyncio.sleep(SNAPSHOT_INTERVAL)
            self.cleanup()
            await asyncio.gather(*(self.broadcast(code) for code, r in tuple(self.rooms.items()) if r['members']))


def process_request(connection, request):
    if request.path == '/healthz':
        return connection.respond(http.HTTPStatus.OK, 'OK\n')
    if request.path != '/ws':
        return connection.respond(http.HTTPStatus.NOT_FOUND, 'Not found\n')
    # X-Forwarded-For is deliberately ignored. Only the socket peer is trusted.
    if 'Origin' in request.headers:
        return connection.respond(http.HTTPStatus.FORBIDDEN, 'Forbidden\n')


async def run(host, port):
    rooms = Rooms()
    logger = logging.getLogger('anipad.websocket')
    logger.addHandler(logging.NullHandler())
    logger.propagate = False
    async with serve(rooms.handler, host, port, process_request=process_request, logger=logger,
                     max_size=MAX_BODY, max_queue=4, write_limit=16384, compression=None,
                     open_timeout=10, close_timeout=3, ping_interval=20, ping_timeout=20):
        task = asyncio.create_task(rooms.snapshots())
        try:
            await asyncio.Future()
        finally:
            task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await task


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--host', default='127.0.0.1')
    parser.add_argument('--port', type=int, default=int(os.environ.get('PORT', '8765')))
    args = parser.parse_args()
    try:
        asyncio.run(run(args.host, args.port))
    except KeyboardInterrupt:
        pass


if __name__ == '__main__':
    main()
