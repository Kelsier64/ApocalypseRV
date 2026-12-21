# Dispatch

The supervisor's delivery quota and the relay station demands. Design intent is in the [GDD world section](../../GDD.md#世界觀); the remaining work is in the [relay dispatch plan](../plans/relay-dispatch.md). Only the rules core exists: nothing in the running game creates a dispatch yet, and no station, screen or broadcast shows it.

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

## Implementation contracts

- Demands are pure functions of the world seed, the station id, the distance from the opening and the known recipes (`RelayDemand.random_for`, versioned by `RelayDemand.VERSION`). They are rebuilt, not saved. `RelayDispatch.set_known_recipes` drops cached demands.
- `DispatchQuota` reads only the times and points it is given, in `WorldClock.elapsed_seconds` and world XZ. It announces changes through `phase_changed` and `delivered`.
- Bearings treat -Z as north, matching `RegionPlanner` keys.
- Every whitelisted supply has a recipe made only of scavengeable materials, and a power item can always be crafted. The test also walks six greedy deliveries on several seeds and checks that the list never empties.
- Dispatch state is not part of the F6 checkpoint. A load starts a new quota, per the [save freeze](saves.md#freeze-policy).
