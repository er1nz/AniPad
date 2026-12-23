"""Local WebSocket integration smoke. Timings are diagnostics, not capacity claims."""
import asyncio
import contextlib
import json
import time
from contextlib import AsyncExitStack

from websockets.asyncio.client import connect
from websockets.asyncio.server import serve

from server import Rooms, process_request


async def receive(socket, revision=None):
    async with asyncio.timeout(5):
        while True:
            state = json.loads(await socket.recv())
            if 'error' in state:
                raise AssertionError(f"Server rejected fixture: {state['error']}")
            if revision is None or state['revision'] >= revision:
                return state


async def exercise(uri):
    samples = []
    async with AsyncExitStack() as stack:
        async def open_socket():
            return await stack.enter_async_context(connect(uri, proxy=None, max_size=8192))

        async def room(index):
            url = f'https://animelib.org/ru/anime/{index + 1}--test/watch?episode=42'
            host = await open_socket()
            await host.send(json.dumps(dict(type='create', url=url, position=12, playing=True)))
            state = await receive(host)

            async def join():
                guest = await open_socket()
                await guest.send(json.dumps(dict(type='join', code=state['code'])))
                joined = await receive(guest)
                assert joined['code'] == state['code'] and joined['url'] == url
                assert joined['revision'] == state['revision']
                return guest

            members = [host] + await asyncio.gather(*(join() for _ in range(9)))

            async def update(position, playing, target_url):
                nonlocal state
                started = time.monotonic()
                revision = state['revision'] + 1
                await host.send(json.dumps(dict(type='update', revision=state['revision'],
                                                url=target_url, position=position, playing=playing)))

                async def check(socket):
                    result = await receive(socket, revision)
                    assert result['revision'] == revision
                    assert result['url'] == target_url
                    assert result['playing'] is playing
                    assert position <= result['position'] <= position + 5
                    samples.append((time.monotonic() - started) * 1000)
                    return result

                states = await asyncio.gather(*(check(socket) for socket in members))
                state = states[0]

            return update, url

        # All clients share one address. Respect the 60 joins per minute limit.
        rooms = await asyncio.gather(*(room(index) for index in range(5)))
        await asyncio.sleep(61)
        rooms += await asyncio.gather(*(room(index) for index in range(5, 10)))
        for position, playing, episode in [(30, False, '42'), (90, False, '42'),
                                           (90, True, '42'), (0, True, '43')]:
            await asyncio.gather(*(update(position, playing, url.replace('episode=42', f'episode={episode}'))
                                   for update, url in rooms))
    samples.sort()
    print('PASS: 100 concurrent clients, 10 rooms, join, pause, seek, resume, episode switch')
    print(f'Broadcast observations: {len(samples)}, failures: 0')
    print(f'Local fanout ms: median={samples[len(samples) // 2]:.1f}, '
          f'p95={samples[int(len(samples) * .95)]:.1f}, max={samples[-1]:.1f}')


async def main():
    rooms = Rooms()
    async with serve(rooms.handler, '127.0.0.1', 0, process_request=process_request,
                     max_size=8192, max_queue=4, write_limit=16384, compression=None,
                     open_timeout=10, close_timeout=3, ping_interval=20, ping_timeout=20) as server:
        snapshots = asyncio.create_task(rooms.snapshots())
        try:
            port = server.sockets[0].getsockname()[1]
            await exercise(f'ws://127.0.0.1:{port}/ws')
        finally:
            snapshots.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await snapshots
    assert not rooms.clients, 'Client connections leaked after teardown'


if __name__ == '__main__':
    asyncio.run(main())
