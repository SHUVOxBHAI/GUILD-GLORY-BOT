#!/usr/bin/env python3
"""Tiny TCP port-forwarder.

Render only routes traffic to $PORT, while the panel binds its own fixed port.
This forwards $PORT -> the port the panel actually listens on, so the shielded
app.py stays byte-identical (the integrity pin never trips).

usage: portproxy.py <listen_port> [target_port]
       portproxy.py --find <exclude_port>
"""
import asyncio
import sys


def listening_ports():
    ports = set()
    for path in ("/proc/net/tcp", "/proc/net/tcp6"):
        try:
            with open(path, "r") as fh:
                rows = fh.read().splitlines()[1:]
        except OSError:
            continue
        for row in rows:
            cols = row.split()
            if len(cols) < 4 or cols[3] != "0A":  # 0A = LISTEN
                continue
            try:
                ports.add(int(cols[1].split(":")[1], 16))
            except (IndexError, ValueError):
                continue
    return ports


async def pipe(reader, writer):
    try:
        while True:
            chunk = await reader.read(65536)
            if not chunk:
                break
            writer.write(chunk)
            await writer.drain()
    except Exception:
        pass
    finally:
        try:
            writer.close()
        except Exception:
            pass


async def handle(cr, cw, target):
    try:
        sr, sw = await asyncio.open_connection("127.0.0.1", target)
    except Exception:
        try:
            cw.close()
        except Exception:
            pass
        return
    await asyncio.gather(pipe(cr, sw), pipe(sr, cw))


async def main():
    if sys.argv[1] == "--find":
        exclude = int(sys.argv[2]) if len(sys.argv) > 2 else -1
        found = sorted(p for p in listening_ports() if p != exclude)
        print(found[0] if found else "")
        return

    listen_port = int(sys.argv[1])
    target = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    if not target:
        print("[proxy] no target port", flush=True)
        return
    print(f"[proxy] 0.0.0.0:{listen_port} -> 127.0.0.1:{target}", flush=True)
    server = await asyncio.start_server(
        lambda r, w: handle(r, w, target), "0.0.0.0", listen_port, limit=1 << 20
    )
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
