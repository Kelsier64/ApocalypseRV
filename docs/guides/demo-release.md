# Demo release

How to build the Windows demo and publish it for players. They download a zip from [GitHub Releases](https://github.com/Kelsier64/ApocalypseRV/releases/latest) and need neither Godot nor the repository.

The demo is the [ten-minute demo](playgrounds.md#complete-scene-catalog-2026-11-02) behind the main menu. The export preset `Windows Demo` in [export_presets.cfg](../../export_presets.cfg) sets the feature `demo`. The feature selects the demo's scene through `run/main_scene.demo` in [project.godot](../../project.godot) and leaves out the Playground tab in [dispatch_demo_world.gd](../../tests/playgrounds/dispatch_demo_world.gd). Runs from the project folder do not have the feature.

## Install the export templates

Once per machine and Godot version: open the editor, choose Editor → Manage Export Templates, and download the templates for the version in [.godot-version](../../.godot-version).

## Build and check

```console
uv run scripts/export-demo.py --check
```

[export-demo.py](../../scripts/export-demo.py) writes `.godot/demo/ApocalypseRV-Demo-Windows.zip` with the program, the [player instructions](../../scripts/demo/README.txt) and the licenses. `--check` plays every scenario of the demo in the exported program on an invisible desktop, which takes about six minutes, and leaves logs and pictures under `.godot/demo/check/`. The check skips the main menu. Start the program once by hand after a change to the title screen or to how a run starts.

- **All resources are exported,** because code builds some paths from strings, which Godot cannot follow. The preset leaves out docs, scripts and tests.
- **A parse error about a null constant** can appear for a playground that reads a preloaded resource in a constant expression. The exporter does not run resource scripts, so the value is empty there and nowhere else. If the demo does not need the playground, add it to `exclude_filter`, as for `dispatch_network_playground`.
- **New third-party assets** whose license asks for its text to be included go into `LICENSES` in the script.

## Publish

Push the commit first, then create a release from it. Keep the file name, so that the [direct download link](https://github.com/Kelsier64/ApocalypseRV/releases/latest/download/ApocalypseRV-Demo-Windows.zip) always serves the newest demo.

```console
gh release create demo-YYYY-MM-DD .godot/demo/ApocalypseRV-Demo-Windows.zip --target <commit> --title "Demo YYYY-MM-DD" --notes-file <file>
```

The program is not signed, so Windows SmartScreen may warn players. The instructions tell them how to continue.
