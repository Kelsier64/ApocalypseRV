"""Measure the seed-42 route, F9 and open terrain loads in fresh processes."""

import argparse
from datetime import datetime
import json
import os
import platform
import re
from statistics import median
import subprocess
import sys

from agent.tooling import ROOT, git, godot_console, require_tool, utf8_console

STATIONS = (675, 60075, 180075)
F9_SCRIPT = "scripts/benchmark_worldgen_f9.gd"
OPEN_SCRIPT = "scripts/benchmark_open_world.gd"


def run_trial(engine, directory, name, script, marker, *args, headless=False):
    log = directory / f"{name}.log"
    display = ["--headless"] if headless else [
        "--windowed", "--rendering-method", "forward_plus", "--resolution", "1024x720",
    ]
    command = [*engine, *display, "--path", str(ROOT), "--log-file", str(log),
               "--script", script, "--", *args]
    try:
        with (directory / f"{name}.console.log").open("wb") as console:
            subprocess.run(command, cwd=ROOT, stdout=console, stderr=subprocess.STDOUT,
                           check=True, timeout=240)
    except (OSError, subprocess.SubprocessError) as error:
        raise ValueError(f"{name} failed: {error}. See logs in {directory}") from error
    lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
    matches = [line for line in lines if line.startswith(marker + " ")]
    if len(matches) != 1 or any(line.startswith(("SCRIPT ERROR:", "ERROR:")) for line in lines):
        raise ValueError(f"Invalid trial: {log}")
    print(f"{name} {matches[0]}", flush=True)
    return {key: float(value) for key, value in re.findall(r"(\w+)=(-?[\d.]+)", matches[0])}


def save_json(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def benchmark(options):
    engine = [str(godot_console(require_tool("godot", override=options.godot)))]
    version = subprocess.check_output([*engine, "--version"], encoding="utf-8", timeout=10).strip()
    expected = (ROOT / ".godot-version").read_text(encoding="utf-8").strip()
    if not version.startswith(f"{expected}.stable."):
        raise ValueError(f"Expected Godot {expected}.stable, found {version}")
    if not (ROOT / ".godot/global_script_class_cache.cfg").is_file():
        raise ValueError("Import the project before benchmarking.")
    batch = datetime.now().strftime("%Y%m%d-%H%M%S-%f") + f"-{os.getpid()}"
    directory = ROOT / ".godot/worldgen-bench" / batch
    directory.mkdir(parents=True)
    commit = git(ROOT, "rev-parse", "HEAD").stdout.strip()
    merge_commit = git(ROOT, "rev-parse", "--verify", "MERGE_HEAD", check=False).stdout.strip()
    print(f"Worldgen benchmark {commit} | {directory}", flush=True)
    if options.mode in ("all", "f9"):
        run_trial(engine, directory, "fixtures", F9_SCRIPT, "F9_FIXTURES", "--fixtures", batch, headless=True)

    if options.mode in ("all", "open"):
        cache = run_trial(engine, directory, "open-fixtures", OPEN_SCRIPT, "OPEN_FIXTURES",
                          "--fixtures", batch, headless=True)
        save_json(directory / "region-cache.json", cache)
    trials = []
    groups = {}
    for index in range(1, options.runs + 1):
        if options.mode in ("all", "route"):
            name = f"route-{index}"
            metric = run_trial(engine, directory, name, "scripts/benchmark_streaming.gd", "ROUTE_RESULT", "--route")
            trials.append({"trial": name, "metrics": metric})
            groups.setdefault("route", []).append(metric)
        if options.mode in ("all", "f9"):
            for station in STATIONS:
                group = f"f9-{station}"
                name = f"{group}-{index}"
                metric = run_trial(engine, directory, name, F9_SCRIPT, "F9_RESULT", str(station), batch)
                trials.append({"trial": name, "metrics": metric})
                groups.setdefault(group, []).append(metric)
        if options.mode in ("all", "open"):
            for target in ("near", "seam", "far"):
                group = f"open-{target}"
                name = f"{group}-{index}"
                metric = run_trial(engine, directory, name, OPEN_SCRIPT, "OPEN_RESULT", target, batch)
                trials.append({"trial": name, "metrics": metric})
                groups.setdefault(group, []).append(metric)
        save_json(directory / "trials.json", trials)

    medians = {group: {key: median(row[key] for row in rows) for key in rows[0]} for group, rows in groups.items()}
    first_log = (directory / (trials[0]["trial"] + ".log")).read_text(encoding="utf-8", errors="replace")
    metadata = {
        "commit": commit, "merge_head": merge_commit or None, "os": platform.platform(),
        "engine": version, "machine": next(line for line in first_log.splitlines() if line.startswith("BENCH_MACHINE ")),
        "trials": trials, "medians": medians,
    }
    save_json(directory / "baseline.json", metadata)
    print(json.dumps(medians, indent=2))


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=("all", "route", "f9", "open"), default="all")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--godot")
    options = parser.parse_args()
    if not 1 <= options.runs <= 20:
        parser.error("--runs must be between 1 and 20")
    try:
        benchmark(options)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"benchmark-worldgen: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
