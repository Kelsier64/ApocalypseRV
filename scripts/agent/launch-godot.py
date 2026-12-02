"""Launch Godot with the discovered executable and forward all engine arguments."""

import argparse
import os
import subprocess
import sys

from tooling import ROOT, godot_console, require_tool, utf8_console


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="Use a specific executable")
    parser.add_argument("--background", action="store_true", help="Return immediately and leave Godot running")
    parser.add_argument("engine_args", nargs=argparse.REMAINDER, help="Pass Godot arguments after --")
    args = parser.parse_args()
    engine_args = args.engine_args
    if engine_args and engine_args[0] == "--":
        engine_args = engine_args[1:]
    try:
        engine = require_tool("godot", override=args.godot)
        # The executable with a terminal console is useful for foreground logs.
        if not args.background:
            engine = godot_console(engine)
        command = [engine, "--path", ROOT, *engine_args]
        if not args.background:
            return subprocess.call(command)
        process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                   start_new_session=os.name != "nt",
                                   creationflags=subprocess.DETACHED_PROCESS if os.name == "nt" else 0)
        print(f"Godot started in background (PID {process.pid}). Check the game window or its --log-file.")
    except (OSError, ValueError) as error:
        print(f"launch-godot: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
