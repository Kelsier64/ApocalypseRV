# Title and failure screen

The game opens on a terminal of the supervisor's network that prints the next unit. The same terminal is the failure screen after a lost run. Design intent is in the [GDD](../../GDD.md#section-4); when a run is lost is described under [death and respawn](player.md#death-and-respawn).

## Features

| Function | Scope | Source |
|---|---|---|
| Screen | Sequence, menu, input, sound, and the start of a unit | [TitleScreen](../../title/title_screen.gd), [title_screen.tscn](../../title/title_screen.tscn) |
| Job text | The checks, the lost unit's errors, why nothing was printed, and the written-off file | [TitleLog](../../title/title_log.gd) |
| Job list | What runs under the menu | [TitleJobs](../../title/title_jobs.gd) |
| Drawing | Panes, log, body, status bar and the look of every event | [TitleView](../../title/title_view.gd) |
| Printed body | A figure of characters and its three misprints | [UnitPrint](../../title/unit_print.gd) |
| Commands | What the prompt answers | [TitleShell](../../title/title_shell.gd) |
| Events | Three small anomalies, four rare events and the wrong body | [TitleEvents](../../title/title_events.gd) |
| Lost run | Cuts picture and sound, files the loss and the unit's record, hands over to the screen | [RunEnding](../../title/run_ending.gd) |
| Unit history | How every lost unit ended | [UnitHistory](../../world/relay/unit_history.gd) |
| Difficulty | The level chosen for the run | [Difficulty](../../core/difficulty.gd) |

Font: [Spleen](../../assets/fonts/spleen/README.md). Tests: [test_title_screen](../../tests/test_title_screen.gd), [test_unit_history](../../tests/test_unit_history.gd), [test_run_lost](../../tests/test_run_lost.gd), and the [main-scene smoke](../../tests/main_scene_smoke.gd), which starts a unit from the title. The [playground](../../tests/playgrounds/title_screen_playground.tscn) starts every event on demand.

## Rules and values

- The menu does nothing by itself. Picking an item types its command at the prompt, in place of what stood there, and runs it: `settings`, `exit`, and `reboot` for the way from the failure screen to the main menu. Typing the command does the same. On the main menu, the dispatch item types nothing yet: it clears the typed line and opens the difficulty list. Picking again while it types finishes the typing.
- Arrow keys, mouse and gamepad move the menu, typing goes to the prompt, and Enter runs a typed command or, with an empty line, the selected item.
- Input works from the first frame. A typed character other than a space, or a picked item, finishes what is still running at once: the title and the body are in place and the prompt is ready.
- The hidden `cheat` command lists pending choices. Name one or more of `fuel power materials god skip` to flip them, optionally ending with `on` or `off` to set them. `cheat off` clears all five. `cheat seed <number>` overrides the next seed with a nonnegative 64-bit signed integer. `cheat seed off` restores the normal choice. Rebooting and returning after a loss start clean.
- The difficulty list opens with normal selected; its items type `dispatch unitN --easy`, `--normal` or `--hard`, and run it. The second click of a double click on the dispatch item is ignored. A `dispatch` typed by hand without a difficulty is answered with the options and opens the same list. `back`, Escape, B and Ctrl+C all interrupt and close the list. The failure screen's dispatch item types `dispatch unitN` and sends the next unit at once on the same difficulty, unless the typed command names one. The level scales [damage, hunger, loot and monster frequency](player.md#difficulty).
- The main menu runs `CHECKS` lines of checks, faster and faster. Half succeed; the rest is split between broken machines and missing people.
- The failure screen starts with the same errors as every [death record](player.md#death-and-respawn), then the log is cleared and the reprint is tried. It gets as far as it could and stops at the real reason (`TitleLog.BLOCKED`): no power, no material, no working fabricator, a print the player gave up, or the vehicle lost to the final strike. Then the unit's file is closed, and its record stays under the menu: days, bodies, deliveries, stations repaired, cause and the reason.
- Both then stop dead. After `HUSH` seconds of silence the terminal fails to reach command and gives the days since the last contact, counted from the real date, so the number grows while nobody plays. The log is cleared, the title appears, nobody answers whether to continue, and the next body is printed.
- Space, a click outside the menu, or B on a gamepad ends the run of lines being written. It does not shorten the silence.
- A question waits `PROMPT` seconds; a `y` or `n` answers it, and a no is not authorized.
- Every unit gets the same body, and the log says nothing about it. The failure screen never prints a wrong one, and nothing happens to its body afterwards. Printing never goes wrong in the game itself; a wrong body on this screen is only a horror event.
- A print comes out wrong with `UnitPrint.CHANCE`, whatever the unit number: two heads, a long neck, or a body on its hands. It is printed in the usual colour, and the job reports `cp: no errors found`. The first two then open their eyes. Afterwards, or at any key or click except an answer to the question, the usual body stands there and the log never mentioned it.
- The title, FATAL COPY ERROR, appears on this screen and nowhere else. The project keeps its name, because `config/name` decides the `user://` folder.- The small anomalies are a head that tilts and is back at once, eyes that open, blink and close, and a step closer. They come every `SMALL_GAP` seconds without input. Coming closer lasts until the next body; it can also happen on a key press.
- A rare event can come once per launch, from the third minute without input, with `CHANCE` for each further minute. Any key or click ends it, puts the log back as it was, and still does its own work. Moving the mouse only restarts the wait.
- Sound is a machine left running: a hum, a tick for each line and the print head. It stops when the lines stop and comes back once the job continues. The job list under the menu stands still with it.
- The next unit's approval is granted on the failure screen. After a loss under a strike (`RunEnding.denied`) it is refused, and the last approval is used.

## Implementation contracts

- The title is `run/main_scene`. The [exported demo](../guides/demo-release.md) starts in the ten-minute demo instead. It stands alone, without a world. Playgrounds and tests load their world scenes directly and never pass through it, except the [ten-minute demo](../../tests/playgrounds/dispatch_demo_playground.tscn), which shows the title as a child and names its own world in `RunEnding.world_scene`.
- [CheatCommand](../../core/cheat_command.gd) parses both shells. `TitleShell` owns choices only until dispatch. The screen assigns the seed before tree entry without changing `world_seed`. It hands switches to the dispatched Chassis and Player at wake, or on ready for a plain scene change. Missing owners are skipped. For up to five seconds after wake, an active orientation can take the normal `skip_tutorial()` route as soon as its checks pass.
- A world other than the main one loads under the terminal only if it has a `stage()`. Once its opening window is built, everything but the player runs and `stage()` is awaited before the bar fills; `wake()` is called as the unit wakes. Any other playground is started by a plain scene change.
- `start()` loads the world scene on a thread, adds it below the terminal and sets `WorldGenerator.gradual_opening`, so the opening window builds a slice per frame. The bar shows `opening_progress()`. Everything but the generator, entities, instances and environment is held with `PROCESS_MODE_DISABLED` until the unit wakes; the vehicle is released first so it settles. The title then frees itself.
- A world loaded any other way (playground, checkpoint, test) still builds its opening window in `_ready`.
- `RunEnding.begin` is the only way to lose a run and works once per run. It stops the one-shots of `Sfx` as well, because that autoload outlives the lost world. `Player.blame(source)` names what is about to do harm; it counts for harm in the same frame, otherwise the kind of injury is filed. What the network cannot identify is `unknown`.
- `RunEnding.record` holds what the failure screen shows besides the cause and the day. It lives for the session only and is not part of the history file. `BodyRecovery.reprint_blocker()` finds the reason from the stations; the final strike passes its own.
- Only the running game's title opens `user://unit_history.json`. Until then `UnitHistory` keeps entries in memory, so playgrounds and tests never write the player's file. The file is separate from the [checkpoint](saves.md). Only losses are recorded; quitting keeps the unit number. Units before `FIRST_UNIT` have an invented past.
- A lost playground run restarts its own scene from the failure screen.
- `TitleView` scales the font by whole numbers only. A larger window gets more columns and rows, and the log pane takes the extra.
- `TitleShell.run` is the only place that carries out a menu action, reached through `TitleScreen.submit`. A new menu item is a label and a command in `entries()`, with the work in the shell. Only opening and leaving the difficulty list happen without a command.
- Every sequence waits on a `TitleBeat`. Starting another one makes the old one's `wait` return false, and it must return at once.
