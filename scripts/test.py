"""Import once, then run each selected Godot test in a separate process."""

import argparse
import fnmatch
import json
import os
import platform
import re
import signal
import subprocess
import sys
import time
from datetime import datetime

from agent.tooling import ROOT, git, godot_console, require_tool, utf8_console

SMOKE = "main-scene"
FATAL_LOG = re.compile(r"SCRIPT ERROR:|ERROR:|FAIL:|Program crashed", re.IGNORECASE)
CERTIFICATE_DIAGNOSTIC = "ERROR: Failed to read the root certificate store."


def select_checks(root, filters, smoke, smoke_only):
    available = sorted(path.name for path in (root / "tests").glob("test_*.gd") if path.is_file())
    if filters is not None and smoke_only:
        raise ValueError("--smoke-only cannot be combined with --test-filter")
    if filters is None:
        return ([] if smoke_only else available) + [SMOKE]
    if not filters:
        raise ValueError("At least one test filter is required")
    selected = set()
    for argument in filters:
        for raw_pattern in argument.split(","):
            pattern = raw_pattern.strip()
            if not pattern:
                raise ValueError("Test filters cannot be empty")
            matches = fnmatch.filter([name.lower() for name in available], pattern.lower())
            if not matches:
                raise ValueError(f"No tests discovered for filter: {pattern}")
            selected.update(name for name in available if name.lower() in matches)
    return sorted(selected) + ([SMOKE] if smoke else [])


def take_shard(checks, shard):
    """Every COUNT-th check, so neighbours with similar names and costs spread out."""
    if shard is None:
        return checks
    index, count = shard
    selected = checks[index - 1::count]
    if not selected:
        raise ValueError(f"Shard {index}/{count} holds none of the {len(checks)} selected checks")
    return selected


def terminate_tree(process):
    if os.name == "nt":
        killed = subprocess.run(["taskkill", "/PID", str(process.pid), "/T", "/F"], capture_output=True)
        if killed.returncode and process.poll() is None:
            process.kill()
            process.wait()
            raise RuntimeError("Unable to terminate test descendants. Remaining checks stopped.")
    else:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    process.wait()


def log_failure(output, exit_code, pass_pattern):
    if exit_code:
        return f"Exit code {exit_code}"
    if not output.strip():
        return "Empty engine log"
    errors = [line for line in output.splitlines() if FATAL_LOG.search(line)
              and not line.startswith(CERTIFICATE_DIAGNOSTIC)]
    if errors:
        return "\n".join(errors)
    if pass_pattern and not re.search(pass_pattern, output, re.MULTILINE):
        return "Missing PASS marker"
    return ""


def run_check(root, engine, log, extra, timeout, pass_pattern):
    log.touch()
    started = time.monotonic()
    status, exit_code, fatal = "FAIL", None, False
    command = [*engine, "--headless", "--path", str(root), "--log-file", str(log), *extra]
    try:
        with subprocess.Popen(command, cwd=root, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                              start_new_session=os.name != "nt",
                              creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0) as process:
            try:
                exit_code = process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                status, detail = "TIMEOUT", f"Exceeded {timeout} seconds"
                try:
                    terminate_tree(process)
                except (OSError, RuntimeError) as error:
                    fatal, detail = True, str(error)
                    if process.poll() is None:
                        process.kill()
            except KeyboardInterrupt:
                terminate_tree(process)
                raise
            else:
                detail = log_failure(log.read_text(encoding="utf-8", errors="replace"), exit_code, pass_pattern)
                if not detail:
                    status = "PASS"
    except OSError as error:
        detail, fatal = str(error), True
    seconds = round(time.monotonic() - started, 3)
    return {"name": log.stem, "status": status, "seconds": seconds,
            "exit_code": exit_code, "detail": detail, "log": str(log)}, fatal


def run_suite(root, engine, options, checks):
    actual = subprocess.check_output([*engine, "--version"], encoding="utf-8", timeout=10).strip()
    expected = (root / ".godot-version").read_text(encoding="utf-8").strip()
    if not actual.startswith(f"{expected}.stable."):
        raise ValueError(f"Expected Godot {expected}.stable, found {actual}")
    mode = "smoke" if options.smoke_only else "selected" if options.test_filter is not None else "all"
    if options.shard:
        mode = "shard-{}-of-{}".format(*options.shard)
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:-3]
    directory = root / ".godot/test-logs" / f"{stamp}-{mode}-{os.getpid()}"
    directory.mkdir(parents=True)
    report = {
        "metadata": {
            "mode": mode, "commit": git(root, "rev-parse", "HEAD", check=False).stdout.strip(),
            "working_tree": git(root, "status", "--porcelain", check=False).stdout.strip(),
            "engine": actual, "os": platform.platform(), "real_time": options.real_time,
            "import": not options.skip_import, "timeout_seconds": options.timeout_seconds,
            "keep_going": options.keep_going,
        },
        "selected": [{"name": name if name == SMOKE else name.removesuffix(".gd")} for name in checks],
        "results": [],
    }
    results = report["results"]
    print(f"Godot {actual} | {mode} | {len(checks)} checks\nLogs: {directory}", flush=True)
    started = time.monotonic()

    def save_results():
        report["elapsed_seconds"] = round(time.monotonic() - started, 3)
        pending = directory / "results.json.tmp"
        pending.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
        pending.replace(directory / "results.json")

    pending_checks = []
    if not options.skip_import:
        pending_checks.append(("import", ["--editor", "--import", "--quit"], None))
    for name in checks:
        script = "main_scene_smoke.gd" if name == SMOKE else name
        marker = r"^PASS: WORLD_READY_FOR_PLAY\b" if name == SMOKE else r"^PASS:"
        fixed_fps = [] if options.real_time else ["--fixed-fps", "60"]
        pending_checks.append((name.removesuffix(".gd"), ["-s", f"res://tests/{script}", *fixed_fps], marker))

    failures = []
    try:
        if options.skip_import and not (root / ".godot/global_script_class_cache.cfg").is_file():
            raise ValueError("--skip-import requires a previously imported project. Run once without it.")
        for name, args, marker in pending_checks:
            result, fatal = run_check(root, engine, directory / f"{name}.log", args, options.timeout_seconds, marker)
            results.append(result)
            save_results()
            print(f"{result['status']}: {name} ({result['seconds']:.2f}s)", flush=True)
            if result["status"] == "PASS":
                continue
            print(result["detail"])
            print("\n".join((directory / f"{name}.log").read_text(encoding="utf-8", errors="replace").splitlines()[-30:]))
            if not options.keep_going or fatal or name == "import":
                raise ValueError(f"{name} failed. See {result['log']}")
            failures.append(name)
        if failures:
            raise ValueError(f"{len(failures)} checks failed: {', '.join(failures)}. Logs: {directory}")
    finally:
        save_results()
        print(f"Finished in {report['elapsed_seconds']:.2f}s. Slowest checks:")
        print(f"{'name':36} {'status':8} seconds")
        for entry in sorted(results, key=lambda row: row["seconds"], reverse=True)[:5]:
            print(f"{entry['name']:36} {entry['status']:8} {entry['seconds']:7.2f}")


def shard_argument(text):
    match = re.fullmatch(r"([1-9]\d*)/([1-9]\d*)", text)
    if not match or int(match[1]) > int(match[2]):
        raise argparse.ArgumentTypeError("use INDEX/COUNT with INDEX from 1 to COUNT, such as 2/3")
    return int(match[1]), int(match[2])


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="Godot executable (discovered by default)")
    parser.add_argument("--test-filter", action="append", help="Glob or comma-separated globs; repeat to add filters")
    parser.add_argument("--timeout-seconds", default=240, type=int, metavar="1-600")
    parser.add_argument("--list", action="store_true", help="List checks without launching Godot")
    parser.add_argument("--smoke", action="store_true", help="Also run main-scene smoke with filtered tests")
    parser.add_argument("--smoke-only", action="store_true")
    parser.add_argument("--shard", type=shard_argument, metavar="INDEX/COUNT",
                        help="Run one of COUNT equal parts of the selected checks (CI runs the parts in parallel)")
    parser.add_argument("--skip-import", action="store_true")
    parser.add_argument("--real-time", action="store_true")
    parser.add_argument("--keep-going", action="store_true")
    options = parser.parse_args(argv)
    if not 1 <= options.timeout_seconds <= 600:
        parser.error("--timeout-seconds must be between 1 and 600")
    return options


def main():
    utf8_console()
    options = parse_args()
    try:
        checks = take_shard(select_checks(ROOT, options.test_filter, options.smoke, options.smoke_only), options.shard)
        if options.list:
            print("\n".join(name.removesuffix(".gd") for name in checks))
            print(f"Selected {len(checks)} checks. Engine not launched.")
        else:
            engine = godot_console(require_tool("godot", override=options.godot))
            run_suite(ROOT, [str(engine)], options, checks)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"test: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
