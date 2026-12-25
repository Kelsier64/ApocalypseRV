"""Launch Godot with the discovered executable and forward all engine arguments.

On Windows, foreground runs with --capture or --write-movie render on an invisible desktop, and so does
every foreground run started by Claude Code except --editor. --background always shows the window.
"""

import argparse
import os
import subprocess
import sys

import hidden_desktop
from tooling import ROOT, godot_console, require_tool, utf8_console


def hides_window(engine_args, environment=os.environ):
    names = {str(argument).split("=", 1)[0] for argument in engine_args}
    if "--headless" in names:
        return False
    # Claude Code sets CLAUDECODE in the shells it starts, not in the user's own terminal.
    from_agent = bool(environment.get("CLAUDECODE")) and not names & {"--editor", "-e"}
    return from_agent or bool(names & {"--capture", "--write-movie"})


def main():
    utf8_console()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="Use a specific executable")
    parser.add_argument("--background", action="store_true", help="Return immediately and leave Godot running")
    parser.add_argument("--hidden", action="store_true",
                        help="Render on an invisible desktop (Windows; automatic with --capture or --write-movie, "
                             "and when Claude Code starts the run)")
    parser.add_argument("engine_args", nargs=argparse.REMAINDER, help="Pass Godot arguments after --")
    args = parser.parse_args()
    if args.hidden and args.background:
        parser.error("--hidden cannot be combined with --background: nobody could close the window")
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
            if args.hidden or hides_window(engine_args):
                if os.name == "nt":
                    print("launch-godot: rendering on an invisible desktop; use --background to show the window",
                          file=sys.stderr, flush=True)
                return hidden_desktop.call(command)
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
