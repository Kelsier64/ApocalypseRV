# World generation baselines

Use these commands from an imported checkout with the [pinned Godot version](../../.godot-version). The [world generation plan](../plans/world-generation-overhaul.md) tracks the stages that use these measurements.

## Reproduce the generation samples

```sh
uv run scripts/test.py --test-filter test_worldgen_baseline.gd
```

[The test](../../tests/test_worldgen_baseline.gd) pins 28 seed/band pairs across seeds 42, 913 and 1701. The 150 m bands include the opening, landform transitions, near and distant terrain, all six landforms, five site pools and all 28 site definitions produced by the default v20 profile. The most distant band starts at 183.3 km. Each test invocation reconstructs the plans in a fresh engine process.

Each pair in the [fixture](../../tests/support/worldgen_v20.json) records the first tree, landform and site IDs, definitions, pools of origin (in the IDs), placements and frames. The ordered forest digest covers every tree's band/index identity, mesh kind, position, normal, dimensions and angle. Each scatter layer hashes its ordered variant IDs and transforms using the production ground grid and forest exclusions. The grid digest covers every sampled height, exclusion bit, road edge and bank value. The ground-material digest samples every seventeenth mesh vertex for colour, normals and both material UV channels. The test records fog boxes, river flags and wetness, and samples dust tint, dryness, exposure and output under a dry 20 m/s wind at three stations per band.

The separate [road event fixture](../../tests/support/road_events_v20.json) samples seed 42 in safe sections, at crossings and on roads with mixed events. It compares ordered transforms, scenes, monster positions and yaws, and the blocked flag. Use `--record-events` to replace only that fixture. The highway test strips the zero column from tree IDs for comparison with the original forest digest.

Numeric components are rounded to the nearest hundredth in their native units before hashing. This makes positions centimetre bins, angles 0.01 radian bins and normals and basis components unitless bins. Colour uses 8-bit channels. Integers, strings, flags, ordering and counts compare exactly. SHA-256 is over ordered JSON arrays. A bin boundary can still expose a platform difference. The failure names the seed, band and category or scatter layer.

To deliberately replace the reference, run the recorder, inspect the fixture diff, then rerun the test. Stage 1 should pass with the existing fixture.

```sh
godot --headless --script tests/test_worldgen_baseline.gd -- --record
```

## Render the planning atlas

```sh
uv run scripts/worldgen_map.py 42 0 12000
uv run scripts/worldgen_map.py 913 60000 63000
```

Optionally pass `--godot <executable>`. The [sampler](../../scripts/worldgen_map.gd) writes the layer data, and the [renderer](../../scripts/worldgen_map.py) writes a PNG beside it under `.godot/worldgen-map-SEED-START-END.*`. Distances are metres along the world's −Z axis. Panels read left to right, then top to bottom, with transverse world X on the vertical axis. Both axes have their own scale. The aligned profile under each panel shows road elevation on a shared metre scale.

Colour identifies the landform and its coupled ecology recipe, including blends. The tree-density legend gives the recipe coefficient before placement tests. Shading derives from sampled surface heights. River banks follow the river plan across the strip. Road/deck classification is sampled every 5 m, and the brown valley tint shows longitudinal influence around the road. The width of this tint is schematic. Site markers use the entrance frame and the actual placement pool. The companion JSON includes site IDs and definitions, true river banks, route elevations and widths.

To add a layer, export the planner's geometry or samples from the Godot sampler in `(station, world X)` metres. Add a drawing function to `LAYERS` in compositing order and a matching legend key. Each function receives the clipped panel, data and world-to-pixel projection. Dashed lines mark highway chunk boundaries. Region boundaries, stand polygons and road-network segments can share the same projection. World-generation PRs on `codex/worldgen-*` branches publish the seed-42 overview as the `worldgen-review-map` Actions artifact.

## Measure streaming and cold F9

```sh
uv run scripts/benchmark-worldgen.py
uv run scripts/benchmark-worldgen.py --mode route --runs 3
uv run scripts/benchmark-worldgen.py --mode f9 --runs 3
```

The [runner](../../scripts/benchmark-worldgen.py) starts trials serially, each in a fresh rendered process. Keep other workloads and the power profile comparable. Logs, inputs and results are under `.godot/`. Each run directory contains per-trial logs, measurements, per-metric medians, Git revisions, OS, engine, adapter and display settings. The presentation uses Forward+, a 1024 × 720 window, project default outdoor quality, retro effect, disabled VSync and uncapped FPS. All three modes use seed 42. The default runs the highway route, production F9 and [open terrain loads](#open-terrain-preview).

- **Streaming.** The `--route` mode of [benchmark_streaming.gd](../../scripts/benchmark_streaming.gd) moves a forward-facing camera along the straight, level centreline at 20 m/s from 75 to 435 m. The production streamer maintains two bands ahead and two behind. It starts with five loaded bands, a directional light, and dynamic actor spawning disabled. After navigation and 30 warmup frames, the interval continues through arrival and publication of band 4. The log includes nearest-rank P95 of wall-clock frame intervals, the worst newly streamed chunk slice, and P95 and peak draw calls. The existing no-argument bands 0/3 CPU benchmark and `--fingerprint` remain available.
- **F9.** The [fixture writer and reader](../../scripts/benchmark_worldgen_f9.gd) use the current checkpoint schema. Once per batch, a headless process captures the opening world and writes three validated copies with a departed, skipped tutorial, the same actor payload and starter RV, and five destination bands. The player and RV are placed on the route at each destination. These controlled snapshots isolate distance and local scenery from accumulated play history. They live under `.godot/`.
- **Timing boundary.** Each reader boots the opening world, then calls the production F9 handler's `Checkpoint.load_world` entry point on its fixture. Wall time starts before file I/O and ends when the loaded scene is current, ready and restored. The reader checks player position and input availability. The longest frame is the largest wall-clock gap between process-frame callbacks, including the initial synchronous staging and final commit. Process launch and opening-world startup precede the timer. File-system, shader and driver caches can stay warm across processes.
- **Memory.** `initial_static_mib` and `peak_static_mib` are Godot allocator readings at the start and at frame boundaries including the final commit. `high_water_mib` also catches transient allocations between frames. Compare it with `prior_high_water_mib` to see whether the measured interval set a new process high. These figures cover the two worlds during staging and exclude GPU and untracked driver allocations. The highway baseline measures the whole load. From stage 2 onward, track peak region planning cache usage separately as well.

## Square grid load test

```sh
uv run scripts/test.py --test-filter test_grid_streaming.gd
uv run scripts/agent/launch-godot.py -- --headless --max-fps 60 res://tests/playgrounds/grid_streaming_playground.tscn -- --scenario=Forest --replay
```

The [test](../../tests/test_grid_streaming.gd) checks eight directions on both maps, an out-of-view spawn with a controlled pursuit target, retirement and an X-only return. [Grid streamer](../../tests/support/grid_streamer.gd) provides reproducible low hills, trunk and scatter plans and a fixed giant candidate. Choose `--scenario=Forest`, `--scenario=Fog` or `--scenario=Empty` for these controlled fixtures. The default Open scenario uses regional terrain and a real RV with a seated driver. `--headless-check` exits after startup.

The replay moves a ground probe at 20 m/s of wall time for two laps, including diagonals, sharp turns and reversals. It checks physical ground beneath the probe, nearest missing scenery against the landscape mist end, and queue drainage. The summary prints queue peaks and minimum clearance. `.godot/grid-times.json` records milliseconds from each request to build start, ground collision creation, scenery completion and each navigation publication. Use the rendered highway benchmark for frame times and draw calls.

## Open terrain preview

```sh
uv run scripts/test.py --test-filter test_open_world.gd
uv run scripts/open_world_map.py 42
uv run scripts/open_world_map.py 42 --group 2 --wilderness 0.34
uv run scripts/open_world_map.py 42 --density 1.15 0.5
uv run scripts/open_world_map.py 42 --density 2.6 1.25
uv run scripts/test.py --test-filter 'test_open_sites.gd,test_open_roads.gd,test_open_crossings.gd'
uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 -s res://tests/test_open_roads.gd -- --handling
uv run scripts/benchmark-worldgen.py --mode open --runs 3
```

The first map command uses the driving preview’s [profile](../../world/terrain/open_world_profile.gd) (B). The second uses A for comparison. The two density overrides change connected and wild targets per square kilometre. They append the two values to each filename. The JSON includes the actual site IDs, access, roles, roots and parking coordinates. Gold marks fuel stops, purple marks bunkers and white marks scavenging sites. Triangles mark wild sites. The JSON includes each road centreline, tier, length in metres and region. Each region lists its traversable neighbours in `links`. Trunk, county and dirt routes are gold, cream and brown. The optional handling run uses the same flat pad and RV for each contact material. It measures braking from 15 m/s and a separate two-second turn.

The [sampler](../../scripts/open_world_map.gd) reads 840 × 840 points from the live terrain field. The [atlas](../../scripts/open_world_map.py) saves PNG and JSON files under `.godot/open-world-SEED-SIZE-GROUP-WILDERNESS-COL-ROW.*`. Use `--center COL ROW` for signed region keys and `--size METRES` for region width. North is negative Z. The left panel shows relief, 10 m contours, water, thin tile lines and heavier region boundaries. The right panel labels the dominant landform at each region centre and shows which roads may be built. The companion `-soil.png` shows ground tints without the grid, contour lines, lighting or textures. It marks water in blue and estimates slope at atlas resolution (10 m by default). The mesh samples slope at the finer terrain step. The shelter, relay yards and accepted routes appear on both panels. In the JSON, each road has a surface tier in `kind` and a separate `use` of `ACCESS`, `SHORTCUT`, `LOOP` or `TRAIL`. The trail polyline includes the broken end. The wilderness probability applies only outside opening and relay regions.

The [open load benchmark](../../scripts/benchmark_open_world.gd) reads test fixtures at X/Z (652.15, −64.83), (−60035, −59998) and (−180069.8, −180055.7) metres. B terrain moved the former near and far starts onto slopes. The revised fixtures use clear ground in the same tiles and keep the 0.5 m arrival check. The driver's seat crosses a tile boundary at the middle destination. The opening world stays resident in a separate inactive viewport. Each timed reader starts at file I/O and ends with both navigation maps published around the driver. It checks the profile, location, real RV, fuel, battery, running engine, driver seat and input. These files are separate from F6/F9. Compare medians and high water with the same-machine [highway budgets](https://github.com/Kelsier64/ApocalypseRV/pull/92). The separate `region-cache.json` measures the increase in Godot allocator usage with the main and worker region and site plan caches populated, excluding meshes, trees and GPU memory.

```sh
uv run scripts/agent/launch-godot.py -- --headless res://tests/playgrounds/grid_streaming_playground.tscn -- --replay
uv run scripts/agent/launch-godot.py -- --headless res://tests/playgrounds/grid_streaming_playground.tscn -- --survey
uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 -s res://tests/test_open_world.gd -- --motion
uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/grid_streaming_playground.tscn -- --capture --at=-181,-286 --bounds
```

### Off-road recovery

Select **Winch** in Open on seed 42. Use first gear and full throttle until the wheels dig in. Follow the [winch controls](../systems/rv.md#winch-recovery) with the conifer ahead, across the tile boundary. Compare a pull in neutral with a pull assisted by steering and throttle. Check the route out of the cabin and back on foot. Retract the hook, hold F to detach the winch, then tap F at the rear bumper and check the outward hook direction before placing it. The [automated test](../../tests/test_open_winch.gd) moves the pedestrian between interaction marks.

For the [off-road review](../plans/world-generation-overhaul.md#第-45-階段驗收), start Open with seed 42. In Esc → Playground, select **Dirt** for the ruts, **Gully** for the direct approach or **Shallow line** for an angled approach nearby. Check tyre health in Esc → Playground after each run. The order is front left, front right, rear left, rear right. The off-road test disables distance wear for its paired slow and fast drives, then checks which tyres took the hits. Separate drop tests cover moderate and hard landings and contact between the frame and a narrow ridge. Select **Mud** at (134, 396) for the riverbank. Drive north across the grass toward the darker soil. Brake before the water, stop, then reverse up the same line. C selects first gear and Space releases the parking brake. The [off-road checks](../../tests/test_open_offroad.gd) compare the rendered mesh with wheel rays, query both navigation maps across a dirt seam and measure first-gear climbing, engine braking, rolling resistance, wheel slip and reverse recovery on controlled grades.

Open captures also print `SIGHT`. The [offline check](../../tests/support/terrain_sightlines.gd) sends 121 horizontal rays over 60° from the driver camera. It tests terrain, tree and shrub triangles and caps each result at the landscape mist distance. At each leaf hit the probe samples the base texture at the triangle UV and continues through cutouts. This approximates the visible silhouette without screen filtering or mip selection. It excludes the cab, other props, actors and fog shading. Compare the median, 90th percentile and count reaching the cap. Check the eye transform as parking can move to clear ground. The [review locations](../plans/world-generation-overhaul.md#第-25-階段驗收) use seed 42.

The [probe](../../tests/support/grid_route.gd) compares each terrain ray to the visible triangle, excluding props. Replay uses two short laps. Survey moves 2.4 km out to each cardinal extreme in turn, then returns to the start (about 15 km in 12½ minutes). It writes `.godot/grid-survey.json`. Both use real time at 20 m/s. The [motion check](../../tests/test_open_world.gd) drives an actual RV for six seconds from each start, including two distant starts, and prints the P95 difference between Z displacement and integrated velocity per tick. Capture writes the cab, exterior and optional boundary view to `.godot/open-X-Z*.png`. Without `--capture`, use Esc → Playground to restart near clear ground or toggle the boundary overlay.
