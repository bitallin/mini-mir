"""An isolated TCP relay whose middle hop crosses a netem-shaped loopback."""

import argparse
import asyncio
import json
import socket
import subprocess
import time


async def copy(reader, writer):
    while data := await reader.read(8192):
        writer.write(data)
        await writer.drain()


async def relay(reader, writer, host, port):
    upstream = None
    tasks = []
    try:
        upstream_reader, upstream = await asyncio.open_connection(host, port)
        tasks = [asyncio.create_task(copy(reader, upstream)), asyncio.create_task(copy(upstream_reader, writer))]
        await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
    except (ConnectionError, OSError):
        pass
    finally:
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)
        for stream in (writer, upstream):
            if stream is not None:
                stream.close()
        for stream in (writer, upstream):
            if stream is not None:
                try:
                    await stream.wait_closed()
                except (ConnectionError, OSError):
                    pass


async def echo(reader, writer):
    try:
        await copy(reader, writer)
    except (ConnectionError, OSError):
        pass
    finally:
        writer.close()
        await writer.wait_closed()


async def serve(args):
    subprocess.run(["tc", "qdisc", "add", "dev", "lo", "root", "netem", "delay", f"{args.delay_ms}ms",
                    "loss", f"{args.loss_percent}%", "limit", "1000"], check=True)
    inner = await asyncio.start_server(lambda r, w: relay(r, w, args.host, args.port), "127.0.0.1", 7778)
    outer = await asyncio.start_server(lambda r, w: relay(r, w, "127.0.0.1", 7778), "0.0.0.0", 7777)
    echo_server = await asyncio.start_server(echo, "127.0.0.1", 7779)
    print("netem relay ready", flush=True)
    async with inner, outer, echo_server:
        await asyncio.gather(inner.serve_forever(), outer.serve_forever(), echo_server.serve_forever())


async def probe():
    reader, writer = await asyncio.open_connection("127.0.0.1", 7779)
    writer.get_extra_info("socket").setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    samples = []
    try:
        for _ in range(3):
            start = time.monotonic()
            writer.write(b"x")
            await writer.drain()
            await reader.readexactly(1)
            samples.append(round((time.monotonic() - start) * 1000, 1))
    finally:
        writer.close()
        await writer.wait_closed()
    print(json.dumps(samples))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--probe", action="store_true")
    parser.add_argument("--host")
    parser.add_argument("--port", type=int)
    parser.add_argument("--delay-ms", type=int)
    parser.add_argument("--loss-percent", type=float)
    args = parser.parse_args()
    if args.probe:
        asyncio.run(probe())
    else:
        if None in (args.host, args.port, args.delay_ms, args.loss_percent):
            parser.error("relay host, port, delay and loss are required")
        asyncio.run(serve(args))


if __name__ == "__main__":
    main()
