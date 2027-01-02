# /// script
# requires-python = ">=3.11"
# ///
"""Print the numbers the plan asks for from one scenario's two result files."""
import json, math, sys
from pathlib import Path
OUT = Path(__file__).resolve().parents[2] / ".godot/coop-prototype"
tag = sys.argv[1]
H, G = (json.loads((OUT / f"{tag}-{r}.json").read_text()) for r in ("host", "guest"))
def pct(v, q): v = sorted(v); return v[min(len(v) - 1, int(q * len(v)))] if v else float("nan")
def show(name, v, unit="mm", k=1000): print(f"  {name}: median {pct(v,.5)*k:.2f} p95 {pct(v,.95)*k:.2f} p99 {pct(v,.99)*k:.2f} max {(max(v) if v else 0)*k:.2f} {unit}")
def dist(a, b): return math.dist(a, b)
def event(run, name): return next((e[0] for e in run["events"] if e[1] == name), None)
print(tag, f"guest buffer {G['buffer']*1000:.0f} ms, starved {G['starved']}/{G['link_ticks']} ticks")
if tag.startswith("ride"):
    for who, run in (("host", H), ("guest", G)):
        t = run["ticks"]; go, walk = event(run, "drive"), event(run, "walk")
        still = [r for r in t if go + .5 < r["u"] < walk]
        print(who, run.get("mode"), {k: run[k] for k in ("took", "dropped", "retook") if k in run})
        print("  standing still, drift over the whole loop: %.1f mm" % (1000 * dist(still[0]["me"], still[-1]["me"])))
        show("body moves in the RV per tick while standing", [dist(a["me"], b["me"]) for a, b in zip(still, still[1:])])
        show("teammate as seen moves in the RV per tick", [dist(a["other"], b["other"]) for a, b in zip(still, still[1:])])
        xs = [r["me"] for r in t if r["u"] > go]
        print("  body stayed inside x %.2f..%.2f y %.2f..%.2f z %.2f..%.2f" % tuple(f(p[i] for p in xs) for i in range(3) for f in (min, max)))
        # Jitter of the RV itself: second difference of position per tick, against the host's own physics.
        p = [r["rv"] for r in t if go + .5 < r["u"] < go + 32]
        show("RV path second difference per tick", [math.hypot(*[a[i] - 2*b[i] + c[i] for i in range(3)]) for a, b, c in zip(p, p[1:], p[2:])])
        items = [r["item"] for r in t if "item" in r and go + 3 < r["u"] < walk]
        if items: show("loose item moves in the RV per tick", [dist(a, b) for a, b in zip(items, items[1:])])
    # Guest RV against the host's own path at the same instant of host time.
    path = sorted((r["now"], r["rv"]) for r in H["ticks"])
    print("  top speed %.1f m/s" % max(r["speed"] for r in H["ticks"]))
    if G.get("mode") == "driver":
        seen = []
        for e in G["events"]:
            if e[1] != "control": continue
            hit = next((r["u"] for r in G["ticks"] if r.get("seq") is not None and r["seq"] >= e[2] and r["u"] >= e[0]), None)
            if hit: seen.append(hit - e[0])
        show("pedal or wheel to the RV answering on the driver's screen", seen, "ms")
if tag.startswith("grab"):
    bad = 0; won = {"host": 0, "guest": 0}
    for i, (h, g) in enumerate(zip(H["rounds"], G["rounds"])):
        owners = len(h["host"]) + len(h["guest"])
        ok = owners == 1 and h["left"] == 0 and h["guest"] == g["guest"] and g["left"] == 0
        bad += not ok
        if owners == 1: won["host" if h["host"] else "guest"] += 1
        if not ok: print("  round", i, h, g)
    print("  rounds", len(H["rounds"]), "bad", bad, "won", won)
if tag.startswith("monster"):
    beats = lambda run: [e[3] for e in run["events"] if e[1] == "beast"]
    print("  attack events host", len(beats(H)), "guest", len(beats(G)), "same order", beats(H) == beats(G))
    print("  ", beats(H)[:30])
    print("  health events host", [e[2:] for e in H["events"] if e[1] == "health"], "guest", [e[2:] for e in G["events"] if e[1] == "health"])
    print("  final", H["health"], G["health"], "guest arms on host", H["arms"])
    # Compare what each screen shows at the same host time.
    host = [(r["now"], r["beast"]) for r in H["ticks"] if "beast" in r]
    j = same = phase = n = 0
    offset = None
    lag = min(r["now"] - r["play"] for r in G["ticks"])
    # Both processes count ticks from their own start, so line the clocks up through wall time.
    hu = H["ticks"][0]["u"] - H["ticks"][0]["now"]
    shown = []
    for r in G["ticks"]:
        if "beast" not in r: continue
        t = r["play"]
        while j + 1 < len(host) and host[j + 1][0] <= t: j += 1
        n += 1; same += host[j][1][0] == r["beast"][0]; phase += host[j][1][1] == r["beast"][1]
    print(f"  same target {same}/{n}, same attack phase {phase}/{n}, targets seen", sorted({r['beast'][0] for r in G['ticks'] if 'beast' in r}))
if tag.startswith("bunker"):
    print("  built", H["built"], G["built"], "structure", H["structure"], G["structure"], "equal", H["structure"] == G["structure"])
    print("  contents", len(H["contents"]), len(G["contents"]), "equal", sorted(H["contents"]) == sorted(G["contents"]))
    print("  taken", H["taken"] == G["taken"], len(H["taken"]), "items left", H["left"], G["left"]); print("  after host", H["after"]); print("  after guest", G["after"])
    a, b = event(H, "build"), event(H, "built")
    for name, lo, hi in (("before", 2, a), ("building", a, b), ("underground", b + 1, 39), ("after", 42, 51)):
        rows = [f for f in H["frames_ms"] if lo < f[0] < hi]
        show(f"host {name} process+physics ({hi-lo:.1f} s)", [f[1] + f[2] for f in rows], "ms", 1)
        gaps = [q["u"] - p["u"] for p, q in zip(H["ticks"], H["ticks"][1:]) if lo < q["u"] < hi]
        show(f"   gap between ticks", gaps, "ms")
