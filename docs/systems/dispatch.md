# Dispatch

The supervisor's delivery quota and the relay station demands. Design intent is in the [GDD world section](../../GDD.md#世界觀); the remaining work is in the [relay dispatch plan](../plans/relay-dispatch.md). Only the rules core exists: nothing in the running game creates a dispatch yet, and no station, screen or broadcast shows it. The device models are ready for the ones listed [below](#device-models).

## Features

| Function | Scope | Source |
|---|---|---|
| Tuning | Quota length, warning and strike timing, distance bands, item counts, rewards, online and stale shares, supply whitelist, list size and radius | [DispatchProfile](../../core/dispatch/dispatch_profile.gd), [dispatch_profile.tres](../../core/dispatch/dispatch_profile.tres) |
| Station demand | One station's state (online or abandoned, stale), band, reward, listed supply and count | [RelayDemand](../../core/dispatch/relay_demand.gd) |
| Quota | Countdown, warning, strike levels, deliveries, stale reveals and death | [DispatchQuota](../../core/dispatch/dispatch_quota.gd) |
| Supervisor list | Nearest stations that still take a delivery, with a rough bearing | [RelayDispatch](../../core/dispatch/relay_dispatch.gd) |
| World adapter | Relay records, the opening point and the tutorial relay from a `WorldField` | [RelayDirectory](../../world/terrain/relay_directory.gd) |

Automated test: [test_relay_dispatch.gd](../../tests/test_relay_dispatch.gd).

## Rules and values

Values live in `dispatch_profile.tres`; the script defaults hold the same numbers.

- The quota lasts `quota_days` game days. It starts counting once the RV is farther than `leave_radius` from the opening or from the station it last supplied.
- At the deadline the quota enters a warning for `warning_hours`, then strike level 1. The level rises every `strike_interval_hours` up to `max_strike_level`. A completed delivery at any station clears it.
- Time keeps running through sleep and death. Death lowers an active strike by one level, never below 1, and restarts the escalation interval.
- Each station accepts one delivery. Online stations ask for one whitelisted supply (`demand_recipes`, limited to recipes the player knows) in a count from 1 to the band's `band_counts` entry. Abandoned stations take one item from `power_items` in their battery socket.
- Bands follow the straight distance from the opening, split at `band_edges`. Each band sets the count limit and the reward kind in `band_rewards`.
- `online_share` of stations are online. `stale_share` of abandoned stations are listed with a supply until the player reveals them; the first reveal adds `stale_extension_hours` to a running quota and calls off a strike if the new deadline is still ahead.
- The relay nearest the opening within `tutorial_radius` is always abandoned and listed truthfully.
- The list holds up to `list_size` unsupplied stations within `list_radius` of the RV, nearest first, each with an eight-point bearing.

## Device models

The network's hardware is modeled before it gets game logic. View it in the [dispatch network playground](../../tests/playgrounds/dispatch_network_playground.tscn). Sources and build commands are in [art_source/dispatch_network](../../art_source/dispatch_network/README.md).

| Model | Size and mounting | Nodes the game drives |
|---|---|---|
| [RV dispatch screen](../../assets/models/dispatch_network/dispatch_screen.glb) | 0.60 × 0.49 × 0.31 m. Origin at the center, wall plate on -Z at 0.156 m, glass facing +Z. Meant for the post between the left middle and left rear panels, center 2.03 m in chassis space | `Screen` (4:3, UV 0–1), `PilotLens`, `RepeatButton` (presses along -Z) |
| [Supervisor terminal](../../assets/models/dispatch_network/supervisor_terminal.glb) | Cabinet 0.96 × 1.42 × 0.34 m, conduits down to the floor. Origin on the wall at the cabinet's middle, 1.5 m above the floor, glass facing +Z. Shelter walls stand 0.24 m into the room | `Screen` (4:3, UV 0–1), `PilotLens`, `RepeatButton` (presses along -Z) |

- The picture is a `SubViewport` shown through [crt_glass.gdshader](../../assets/models/dispatch_network/crt_glass.gdshader) on `Screen`.
- At the default 540-line 3D resolution the screen reads clearly from about 1.6 m with 80 px type on a 640 × 480 page. 56 px type is only reliable at about 1 m.
- Approved dispatch screen page: an inverse bar with the quota time left, then three rows of station code, bearing and frequency. Demands stay off the tube.
- Approved strike picture: the whole tube flashes inverse three times, 0.4 s inverse and 0.4 s normal, with `STRIKE` and the level. The list then holds for the same 2.4 s. The lamp blinks on the same beat throughout. The playground script holds these pictures until the equipment exists.
- Approved terminal page: an inverse bar with the station code and state, the demand with counts, and the quota at the bottom. While the supervisor speaks, the whole page changes to the current phrase in 80 px type over a moving voice trace, and the lamp blinks every 0.4 s.
- The terminal needs a light of its own: an `OmniLight3D` in the screen's green 0.6 m in front of the wall, without specular or shadows, brightening with the voice. With shadows on, the cabinet blacks out the wall around itself. Without them the light passes through walls, so check the neighboring rooms when the dispatch room is built.

## Implementation contracts

- Demands are pure functions of the world seed, the station id, the distance from the opening and the known recipes (`RelayDemand.random_for`, versioned by `RelayDemand.VERSION`). They are rebuilt, not saved. `RelayDispatch.set_known_recipes` drops cached demands.
- `DispatchQuota` reads only the times and points it is given, in `WorldClock.elapsed_seconds` and world XZ. It announces changes through `phase_changed` and `delivered`.
- Bearings treat -Z as north, matching `RegionPlanner` keys.
- Every whitelisted supply has a recipe made only of scavengeable materials, and a power item can always be crafted. The test also walks six greedy deliveries on several seeds and checks that the list never empties.
- Dispatch state is not part of the F6 checkpoint. A load starts a new quota, per the [save freeze](saves.md#freeze-policy).
