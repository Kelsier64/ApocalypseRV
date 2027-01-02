# /// script
# requires-python = ">=3.11"
# ///
"""Run a prototype scenario in two headless processes with a delaying, lossy UDP proxy between them."""
import argparse, ctypes, heapq, json, os, random, select, socket, subprocess, sys, threading, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / ".godot/coop-prototype"

def proxy(listen, target, rtt, jitter, loss, stop, stats):
    """ENet client -> listen -> target and back. Every datagram gets its own delay and its own chance to vanish."""
    if os.name == "nt": ctypes.windll.winmm.timeBeginPeriod(1)
    dice = random.Random(11)
    front = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); front.bind(("127.0.0.1", listen))
    back = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); back.bind(("127.0.0.1", 0))
    for s in (front, back): s.setblocking(False)
    client, queue, n = None, [], 0
    while not stop.is_set():
        limit = max(0.0, min(0.002, queue[0][0] - time.perf_counter())) if queue else 0.002
        for s in select.select([front, back], [], [], limit)[0]:
            while True:
                try: data, source = s.recvfrom(65535)
                except (BlockingIOError, ConnectionResetError): break
                stats[s is front] += len(data)
                if s is front: client = source
                if dice.random() < loss: continue
                n += 1
                heapq.heappush(queue, (time.perf_counter() + rtt / 2000 + dice.random() * jitter / 1000, n, s is front, data))
        while queue and queue[0][0] <= time.perf_counter():
            _, _, outward, data = heapq.heappop(queue)
            try:
                if outward: back.sendto(data, ("127.0.0.1", target))
                elif client: front.sendto(data, client)
            except OSError: pass

def main():
    p = argparse.ArgumentParser()
    p.add_argument("scenario"); p.add_argument("--rtt", type=float, default=100); p.add_argument("--jitter", type=float, default=10)
    p.add_argument("--loss", type=float, default=0.02); p.add_argument("--port", type=int, default=24600)
    p.add_argument("--set", action="append", default=[])
    a = p.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    tag = f"{a.scenario}-{a.rtt:g}-{a.loss:g}"
    stop, stats = threading.Event(), [0, 0]
    threading.Thread(target=proxy, args=(a.port + 1, a.port, a.rtt, a.jitter, a.loss, stop, stats), daemon=True).start()
    runs, begun = [], time.time()
    for role, port in (("host", a.port), ("guest", a.port + 1)):
        out = OUT / f"{tag}-{role}.json"; out.unlink(missing_ok=True)
        log = open(OUT / f"{tag}-{role}.log", "wb")
        runs.append((role, out, subprocess.Popen(["uv", "run", "scripts/agent/launch-godot.py", "--", "--headless", "--script", "res://prototype/coop/proto.gd",
            "--", f"role={role}", f"scenario={a.scenario}", f"port={port}", f"out={out.as_posix()}", *a.set], cwd=ROOT, stdout=log, stderr=subprocess.STDOUT)))
        time.sleep(2)
    for role, out, run in runs:
        try: code = run.wait(timeout=150)
        except subprocess.TimeoutExpired: run.kill(); code = "timeout"
        print(tag, role, "exit", code, "result", out.exists())
    stop.set()
    print("kB to guest", stats[0] // 1000, "kB to host", stats[1] // 1000, "seconds", round(time.time() - begun))

main()
