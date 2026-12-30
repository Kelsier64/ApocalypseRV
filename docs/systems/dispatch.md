# Dispatch

The supervisor's delivery quota and the relay station demands. Design intent is in the [GDD world section](../../GDD.md#世界觀); follow-ups are in the [backlog](../plans/README.md#待辦). Every relay shelter has a dispatch room that takes deliveries or a battery, and the RV carries the supervisor's screen. Stations on the air can be heard from the survey tablet, and the supervisor breaks into the cab speaker with urgent messages. An overdue quota ends in a strike on the player and, at the end of its countdown, in game over. Supplied stations open recipes, and some give an old survey record or a weather forecast.

## Features

| Function | Scope | Source |
|---|---|---|
| Tuning | Quota length, warning and strike timing, distance bands, item counts, recipe unlocks, survey record and forecast chances, online and stale shares, supply whitelist, list size and radius, relay coverage | [DispatchProfile](../../core/dispatch/dispatch_profile.gd), [dispatch_profile.tres](../../core/dispatch/dispatch_profile.tres) |
| Station demand | One station's state (online or abandoned, stale), band, listed supply and count | [RelayDemand](../../core/dispatch/relay_demand.gd) |
| Quota | Countdown, warning, strike, final strike, deliveries, repairs and stale reveals | [DispatchQuota](../../core/dispatch/dispatch_quota.gd) |
| Supervisor list | Nearest stations that still take a delivery, with a rough bearing | [RelayDispatch](../../core/dispatch/relay_dispatch.gd) |
| World adapter | Relay records, the opening point and the tutorial relay from a `WorldField` | [RelayDirectory](../../world/terrain/relay_directory.gd) |
| World network | Surveys the relays around the RV on a worker thread, owns the quota and the list, records deliveries, tells buildings their state and code, maps relay coverage, and sends HUD notices | [DispatchNetwork](../../world/relay/dispatch_network.gd), a child of `MainWorld` |
| Dispatch room | The machine wall, terminal, port, tube, sealed door, battery socket, beacon and light of one room, and their timing | [DispatchRoom](../../world/relay/dispatch_room.gd) |
| Delivery tube | Which items fit, and the goods on their way through the glass | [TubeRun](../../world/relay/tube_run.gd) |
| Relay station | Interactions, the supervisor's replies and the lights spreading through one interior | [RelayStation](../../world/relay/relay_station.gd) |
| Building sound | Air in every shelter room's ceiling duct, and horns that repeat the terminal in every other room | [StationDuct](../../world/relay/station_duct.gd) |
| Voice | Joins bank words into the lines the terminal and the RV screen speak | [SupervisorVoice](../../world/relay/supervisor_voice.gd) |
| RV dispatch screen | Craftable device, preinstalled on the left window post of both RV presets | [DispatchScreen](../../equipment/dispatch_screen.gd), [full page](../../equipment/dispatch_screen_ui.gd) |
| Cab alerts | Tone and message on the [cab speaker](rv.md#onboard-dispatch-speaker) for new demands, a quota about to run out, an overdue quota and a strike | [DispatchSpeaker](../../equipment/dispatch_speaker.gd) |
| Cab reminders | Fog, darkness, the previous unit and a giant taken for a working unit, once each | [SupervisorReminders](../../world/relay/supervisor_reminders.gd) |
| Strike | Siren, aiming, rounds, damage, the final strike and what protects from it | [StrikeControl](../../world/strike/strike_control.gd), a child of `DispatchNetwork` |
| Strike picture | One round: its fall, burst, crater, debris or dud | [StrikeImpact](../../world/strike/strike_impact.gd), [StrikeCrater](../../world/strike/strike_crater.gd) |
| Game over | The [failure screen](title.md) with the strike as the cause | [RunEnding](../../title/run_ending.gd) |
| Radio programmes | What every signal plays and when, with its shares, gaps and wording in one profile. The [Radar](items.md#radar) plays it | [SignalSchedule](../../core/audio/signal_schedule.gd), [signal_profile.tres](../../core/audio/signal_profile.tres), [SignalBulletins](../../world/relay/signal_bulletins.gd), [SignalProgrammes](../../world/relay/signal_programmes.gd), [SurveyMonitor](../../props/survey_monitor.gd) |
| Outside | Warning lamps and speaking horns on the roof and the station code on the wall | [AntennaTower](../../world/relay/antenna_tower.gd), [StationCode](../../world/relay/station_code.gd) |

Automated tests: [test_relay_dispatch.gd](../../tests/test_relay_dispatch.gd) covers the rules, [test_strike.gd](../../tests/test_strike.gd) the strike and both endings, [relay_station_contracts.gd](../../tests/support/relay_station_contracts.gd) (run by `test_poi_transition_persistence`) the rooms and deliveries, [test_dispatch_speaker.gd](../../tests/test_dispatch_speaker.gd) the RV screen and the alerts, and [test_open_world.gd](../../tests/test_open_world.gd) station reception. Walk the whole loop in the [relay run playground](../../tests/playgrounds/relay_run_playground.tscn).

## Rules and values

Values live in `dispatch_profile.tres`; the script defaults hold the same numbers.

- The quota lasts `quota_days` game days. It starts counting once the RV is farther than `leave_radius` from the opening or from the station it last supplied.
- At the deadline the quota enters a warning for `warning_hours`, then a strike for `strike_hours`, then the [final strike](#overdue-strike). A completed delivery at any station clears all of it, and a repair calls it off.
- Time keeps running through sleep and death.
- Each station accepts one delivery. Online stations ask for one whitelisted supply (`demand_recipes`, limited to recipes the player knows) in a count from 1 to the band's `band_counts` entry.
- Abandoned stations first take one item from `power_items` in their battery socket. This repair is not a delivery: it adds `repair_extension_hours` to a running quota, counted from now once the quota is overdue, so it always calls off a strike. A quota that is not running yet stays at its full length.
- A repaired station then asks for one supply like an online one, but never for a power item, and stays on the list until it is delivered. A station that was listed as online asks for the supply on that listing.
- Bands follow the straight distance from the opening, split at `band_edges`. Each band sets the count limit.
- `online_share` of stations are online. `stale_share` of abandoned stations are listed with a supply until the player reveals them; the first reveal adds `stale_extension_hours` to a running quota and calls off a strike if the new deadline is still ahead.
- The relay nearest the opening within `tutorial_radius` is always abandoned and listed truthfully.
- The list holds up to `list_size` unsupplied stations within `list_radius` of the RV, nearest first, each with an eight-point bearing.

### Recipes, records and forecasts

- Recipes in `unlocks` stay locked until enough stations are supplied, one for each `unlock_every`, in that order. Repairs and deliveries both count, but one station counts once. The crafting page answers `Not authorized` and shows no progress. The supervisor reads out an opened recipe. Found items are not restricted, and every world starts locked again.
- A repaired station holds an old survey record with `record_chance`. The machine reports it after the sign-on, and up to `record_sites` places within `record_radius` appear on the [Radar](items.md#radar) as dim diamonds with a kind. Places without a `survey_name` in their [definition](../../world/poi_definition.gd) are never on file. Every place exists; `record_error` of them carry the wrong kind. A mark disappears once the player has been there.
- A delivery is answered with a forecast at `forecast_chance`: the next heavy rain or dense fog within `forecast_hours`, or `nominal`. It reads the weather's own coming segments, so it is right unless something else sets the weather.
- Which stations have a record or a forecast is fixed by the seed and never shown beforehand. The rest give only the commendation.

### Supervisor line and station radio

- The supervisor has a private line to the cab speaker. It has no frequency and never shows on the spectrum, so tuning cannot lose it. Each station has its own carrier.
- The supervisor has no routine broadcast; every line follows an event. Quota, demands and strikes are alerts. An alert waits only for a handset reply or the RV screen's reading, and alerts queue in order. A speaker that is off or unpowered drops it; the HUD notice still appears.
- A station is announced once, when it first comes onto the list. The opening list is not announced. The quota alert comes `DUE_SOON` before the deadline, again after an extension.
- The rest are [reminders](../../world/relay/supervisor_reminders.gd). An alert cuts one short and goes ahead of those waiting, and the handset interrupts it. Far outside coverage a reminder loses words; an alert never does.
  - Fog and darkness are announced once each time they set in. What already holds when a world starts is not.
  - Once per run, when the RV first moves `leave_radius` from the opening shelter, the supervisor names the unit that had the van before.
  - Each giant has one roll of `giant_chance`, when it first comes within `giant_range` of the RV, to be reported as a unit in working order. Nothing is said without a giant there. Its number is the one a station may give for it.
- Reminders and new demands open with the same network ident as the stations. Quota and strike alerts open with their own attention tone instead.
- A station with power, including a repaired one, carries `SignalSurvey.BROADCAST_RANGE` and takes turns between a report and a song. The report opens with the [network ident](../../assets/audio/dispatch_speaker/README.md) and gives its code, state and remaining demand. A dead station has only its beacon, within the ordinary `RANGE`, also while the list still calls it online. Hearing nothing does not correct the list; arriving does. A station on the air is also silent between its turns.
- The voice starts with the antenna's sector on the station and fine tuning, and comes out of the static with reception quality. After a lock the receiver keeps the signal (`SignalSurvey.followed`): sound then depends on range and frequency only, until the RV leaves range, the frequency changes or the receiver loses power or stands by. A relay station within `SignalSurvey.NEAR_STATION` is followed on its frequency without a lock, whatever the sector or gain. A followed signal wins over another on the same frequency. Bearings, spectrum and waveform still follow the sector. Its lower pitch and the `Station` audio bus set it apart from the supervisor, who uses the same words.

### Programmes on the bands

Values live in `signal_profile.tres`; the script defaults hold the same numbers.

- An ordinary site's programme follows from the seed and its id, never from the kind of place: songs taking turns with a machine message, a message alone, morse, a faulty machine repeating one sentence, a show, or only a carrier. Shows have no content yet and only carry their carrier.
- Every turn is followed by a gap, long after a song and shorter after words, so two songs never follow each other. `songs` is empty: a song's turn is then only its long gap, and the bands are quiet most of the time.
- A signal always reads the same message. Most are wartime orders or shelter, evacuation and weather records. They never use the player's call letter or the code of a station that exists.
- `rule_share` of the messages are a survival rule, and one signal within `rule_radius` of the opening always is.
- `clue_share` are a clue: `survey record`, a real shelter or a station that was abandoned when the run began, and its distance and bearing from the transmitter.
- One signal in the world, within `roster_radius` of the opening, reads the lost units from one to the number before `DispatchNetwork.unit`, or all 99 when the numbers have started over, then rests as long as after a song.
- A station reads its demand once at the start of each report. While a giant walks within its broadcast range, `giant_chance` of the reports add its number and its way from the station.
- A repaired station starts with its report, followed directly by its song's turn, once the player steps outside.

### Relay coverage

- The opening shelter and every station on the air, including a repaired one, cover `coverage_radius` around them. `DispatchNetwork.coverage_gap` gives the distance to the nearest edge, negative inside.
- No Slender Speaker or lighthouse giant spawns inside or walks in, and one caught inside by a repair leaves. See [enemies](enemies.md#slender-speaker). Other monsters ignore coverage.
- The supervisor's line weakens across `coverage_fade`, from inside the edge to beyond it (`signal_at`). The [cab speaker](rv.md#onboard-dispatch-speaker) shows it on the meter. Alerts, the quota, strikes and HUD notices work everywhere.
- The [HUD](environment.md) shows LINK OK inside coverage and NO CARRIER outside (`linked_at`). The carrier drops at the edge and returns `link_margin` inside it, so the edge does not flicker. Inside a building the entry point outdoors decides. Without a network, before the first survey and with the rule off the link stays up, like the speaker's line.
- A `coverage_radius` of 0 turns the rule off. The ten-minute demo does this, because its giant takes the player outside a repaired station.
- In the ten-minute demo, successfully spawning its staged Slender Speaker after the player leaves the repaired station fails the RV engine for the rest of the run. The engine loses all durability and the service bay rejects repair or replacement. The battery still powers the fabricator for the final reprint. [Demo world](../../tests/playgrounds/dispatch_demo_world.gd)

### Overdue strike

The profile's `Strike` group holds the numbers. A pair runs from the authorization to the final strike.

- The body link plays high-low pairs outdoors and in vehicles. The sound has no position: distance and the RV do not change it. The baseline interval follows `strike_beat` at the fixed level `STEADY_DB`, which rises to `LOUD_DB` only with the acceleration. Over `strike_ramp` seconds the pairs accelerate steadily to one per `strike_top_gap` and hold that pace for `PEAK_PAIRS` whole pairs. The alarm then ends, rests `strike_rest` silent beats, and the directional whistle starts on the next beat, `strike_whistle` seconds before the hit. The moment is fixed per round, because a cut inside a pair sounds like a stumble. `StrikeControl` joins these pairs from `siren.wav` into one clip per round, so frame timing cannot shake them. The baseline returns after `RESUME`.
- Open the [alarm tuner](../../art_source/audio/strike.html) locally in Chrome or Edge to audition the first round. To apply the four timing controls, select [dispatch_profile.tres](../../core/dispatch/dispatch_profile.tres) and restart the game. The preview has no spatial effects.
- On foot an ordinary round locks its target `strike_lead` seconds before impact. It aims where the player will be, led by their velocity, off by up to `strike_error`. Standing still or keeping course gets hit; turning or sprinting clear after the whistle starts avoids it. Outdoors the whistle gives its direction. In an RV cabin it plays `CABIN_BOOST_DB` louder, so a driver hears it start over the engine.
- With the player in a vehicle a round mostly frightens. It keeps a place beside the hull until `StrikeImpact.SEEN` before the hit: `drive_front_share` of the misses in front, inside the windscreen, the rest left, right or behind. A miss stays `drive_clearance` beyond `blast_radius` from the hull, so it harms neither vehicle nor occupants.
- Whether the vehicle is hit is rolled at that last moment, or when the player gets out. The chance falls with its speed, from the first `drive_hit_chance` when parked to the second at `drive_hit_speed`. A hit lands on the roof of the rear half (`REAR`). A dud never lands in front of a moving vehicle.
- Every hit within `shake_radius` of a hull rocks that vehicle, harmed or not, with up to `shake_speed` away from the blast; a dud gives `DUD_SHAKE` of it. Aboard, the player also hears a muffled boom through the hull and a panel rattle, and a driver's view jolts and shakes for about a second.
- A round bursts on whatever it meets first. On an RV it bursts on the roof. Any roof shields the people under it, an RV's as long as that part of the hull still stands; a hole lets the blast in. It damages the hull, engine, equipment and monsters too. The crafting station and the dispatch screen always keep at least 1 health.
- About `dud_share` of the rounds are duds: a solid obstacle in the road. Craters and debris have no collision. All of them are forgotten `KEEP` metres away.
- Inside a building the network cannot place the body. On entry the alarm breaks up (`DROP`) and stays silent; no round is aimed, and the countdown runs on. A round already locked still lands outside, unheard. On leaving, the alarm returns at once, and the next round comes only after a few even pairs and a whole acceleration. A round still in the air resumes its own warning. A roof or an RV does not hide the player.
- During an ordinary strike, no round is aimed while a body is printing or for `reprint_grace` after it wakes. The next round locks as the grace ends, so its alarm accelerates in full during the grace. The siren is silent while the player is dead, except during the last body print of the final strike.
- The warning wakes a sleeping player, and beds refuse until a delivery or a repair. A sleep skip stops at the deadline.
- The dispatch screen counts down to the final strike under the plain label `STRIKE`. The HUD notice says only `Strike authorized.`: no text names the final strike or repeats the countdown.
- **Reprints.** From the authorization until a delivery or a repair calls the strike off (`DispatchNetwork.under_strike`), the supervisor denies the reprint of every death, whatever its cause. Its control link to the fabricator is broken, so the stop order gets no answer and the body prints on the usual terms. Only the [record](player.md) and the [failure screen](title.md) differ; cost, power and countdown do not.
- **Final strike.** At zero the next round waits until the player has been in the open or in a vehicle for a moment, then follows them. A delivery or repair still cancels it before it lands. The unit is then written off and the fabricator takes the order as after any death under a strike. Earlier jobs run in silence. Once the body starts printing, the alarm's pairs grow faster and louder with the job's progress, reach peak pace in the last layers, then stop. The gantry parks, the falling whistle starts, and the camera cuts straight from the finished body to the outside of the RV. The player never wakes. The round destroys the hull and every device aboard, including the fabricator, and [throws the finished body](player.md) through the fire. After `SHOWN` picture and sound cut to the failure sequence. If the body's print stalls after it starts, the alarm jumps to peak pace and the second round hits early, with the same exterior view and no body thrown. An order that can never start, including one stuck behind other work, ends the run without the second round. If the player is already dead at zero, the first round is skipped. The ten-minute demo sets the quota to `FINAL` during the last recovery without the notices and holds the outside view for about 2 s before impact. Other scenes use `OUTSIDE_LEAD` (0.9 s).
- Every ending leads to the [failure screen](title.md). The next unit starts from the opening shelter with a new seed and the next unit number.

### Relay stations in play

- The ground floor of every relay shelter has one dispatch room beside the hall. The space behind its sealed door stays empty in the layout, and the stairs door is never put in this room.
- Aim at the battery socket to fit a battery, which is locked for good, and at the terminal to hear the message again.
- The delivery port works by hand. E opens the hatch, E into the opening puts the held item in, and E on the hatch or the port's body closes it. With empty hands, E into an empty opening closes it too. Only closing sends an item; until then E into the opening takes it back out, unchanged. A press while the hatch or the item is still moving does nothing, so a double press never sends or undoes anything.
- The hatch can be opened again `CLEARED` after the suction, so several items travel at once. Each has its own thump and light behind the door.
- An item counts the moment the hatch closes on it. Leaving or dying while it travels loses nothing, and the last one shuts the hatch for good while it is still in the tube.
- Anything that fits is swallowed. A wrong item is lost and does not count; neither the prompts nor the supervisor say so beforehand. The supervisor answers once the tube is empty, in one speech for everything sent: received, refused with the demand read again, or the completed delivery.
- `TubeRun.takes` decides what fits: no two-handed item, nothing wider than the bore on its two shorter sides or longer than `LONGEST`. A gasoline can, full or empty, is the exception and gets squeezed in.
- The hatch does not open without power or once the station has everything. If the power fails with an item in the open port, the item can be taken out but not sent.
- An item left in the open port when the player leaves or dies lies on the floor in front of it on the next visit. It is then an ordinary item of the building, so F6 keeps it too.
- A battery wakes the machine wall in about 4 s, stops the beacon, then lights the other rooms one after another, `ROOM_DELAY` apart. The roof lamps and the [door lamp](world.md#relay-surroundings) come on at once. Bunker power changes on the next visit.
- The fans start with the lamps, first in the dispatch room. `SIGN_ON` later the building plays its ident, its code and the supervisor's reply, which ends with the station's demand and the quota left. The roof names the station once more, `STEP_OUT` after the player comes outdoors. `DispatchNetwork.roof_horns` turns the roof off; the ten-minute demo does this, so the station does not talk over the giant's melody.
- Everything the terminal says plays at the same time from a horn in every other room and from the roof. Horns also work in rooms whose lamps failed; their air stays off.
- A station with power always has moving air. A dead one has none.
- Commendations count from 4812. A repair and a delivery each get one.
- Shadow figures never appear in an online dispatch room. The relays hold for a second when the player walks in. The player's tube beats faster with lost health, and each death adds a flat line.
- The RV screen lists code, bearing and frequency, with the quota above. Its glass opens a full-screen page with every demand; its key has the supervisor read the quota and the list. It needs RV power. The quota reads `STANDBY` until the RV leaves the station.
- The station code is stencilled 20 m up, above the entrance, between the second storey's beams. A letter and a digit repeat only every 24 by 10 relay groups.

## Device models

View every model in the [dispatch network playground](../../tests/playgrounds/dispatch_network_playground.tscn). Sources and build commands are in [art_source/dispatch_network](../../art_source/dispatch_network/README.md).

| Model | Size and mounting | Nodes the game drives |
|---|---|---|
| [RV dispatch screen](../../assets/models/dispatch_network/dispatch_screen.glb) | 0.60 × 0.49 × 0.31 m. Origin at the center, wall plate on -Z at 0.156 m, glass facing +Z. Meant for the post between the left middle and left rear panels, center 2.03 m in chassis space | `Screen` (4:3, UV 0–1), `PilotLens`, `RepeatButton` (presses along -Z) |
| [Supervisor terminal](../../assets/models/dispatch_network/supervisor_terminal.glb) | 1.25 × 1.86 × 0.44 m. Origin on the back plate at the cabinet's middle, glass facing +Z. Hangs in the machine wall's bay at (0, 1.62, 0.56) in the wall's space | `Screen` (4:3, UV 0–1), `PilotLens`, `RepeatButton` (presses along -Z) |
| [Machine wall](../../assets/models/dispatch_network/supervisor_mainframe.glb) | 4.41 × 3.63 × 2.11 m deep with the tread plate; the head stops 0.1 m under a 3.6 m ceiling. Origin on the floor at the wall, which stands 0.24 m into the room. The head covers the shelter's ceiling duct and beam. The dais is 0.15 m high and needs a ramp collider, because the player cannot step up | `Tubes` (25) and `Lamps` (214): one mesh each, UV2.x is the number. `Cables` or `CablesTorn` |
| [Dispatch fittings](../../assets/models/dispatch_network/dispatch_fittings.glb) | Loose pieces, each at its own origin: chair on the floor facing +Z, lamp at the bulb, rail on the wall with nine hooks 0.22 m apart | `Chair`, `LampShade`, `LampBulb`, `MaskRail` |
| [Delivery port](../../assets/models/dispatch_network/delivery_port.glb) | 0.86 × 1.82 m to the tube flange, 0.98 m deep with the handle. Origin on the wall at floor level, hatch facing +Z, 1.03 m high. The tube leaves upward at (0, 1.82, 0.36) | `Hatch` (opens to -105° around Y), `Lever` (a quarter turn around Z frees the hatch), `Needle` (upright at mid scale), `PilotLens` |
| [Pneumatic tube kit](../../assets/models/dispatch_network/pneumatic_tube.glb) | 0.5 m tube, 0.6 m at the joints. Pieces start at their origin and run along -Z; the elbow (0.5 m radius) turns toward +Y. `Barrel` and `Glass` are 1 m and may be stretched to fit | `Barrel`, `Joint`, `Elbow`, `Glass`, `Hanger` (0.34 m below the ceiling), `Collar` (on the wall), `Broken` |
| [Sealed door](../../assets/models/dispatch_network/sealed_door.glb) | 1.40 × 2.56 × 0.17 m. Origin on the wall at floor level, facing +Z | `GapLight` (emission off except after a delivery) |
| [Beacon box](../../assets/models/dispatch_network/beacon_box.glb) | 0.33 × 0.76 × 0.20 m plus the aerial, which climbs to 1.90 m above the origin. Origin on the wall at the middle of the case, facing +Z. Hangs 1.42 m high on the inner face of a corner pier, where the aerial ends inside the beam | `Wheel` (30° around +Z per tick), `Contact` (0.19 rad around +Z drops the finger into a notch), `Lamp`, `Window`, `Aerial` |
| [Antenna tower](../../assets/models/dispatch_network/antenna_tower.glb) | 32.0 m high, 8 m across the horns, plinths 4.6 m square, cabinet reaching 3.6 m on +X. Origin on the roof deck, 0.26 m above the top of its volume, on the tower's axis | `LampTop`, `LampMiddle`, `LampLower` (one shared emission) |
| [Strike rocket](../../assets/models/dispatch_network/warhead.glb) | 2.40 m long, 0.50 m body, 0.94 m across the fins. Origin at the nose tip, tail toward +Y. A dud stands with 0.85 m of nose in the ground | None |
| [Strike debris](../../assets/models/dispatch_network/strike_debris.glb) | Eleven loose pieces of road, soil and casing, each resting on its own origin | One mesh each, for `MultiMesh` |

- The picture is a `SubViewport` shown through [crt_glass.gdshader](../../assets/models/dispatch_network/crt_glass.gdshader) on `Screen`.
- At the default 540-line 3D resolution the screen reads clearly from about 1.6 m with 80 px type on a 640 × 480 page. 56 px type is only reliable at about 1 m.
- Approved dispatch screen page: an inverse bar with the quota time left, then three rows of station code, bearing and frequency. Demands stay off the tube.
- Approved strike picture: the whole tube flashes inverse three times, 0.4 s inverse and 0.4 s normal, with `STRIKE` and the time left until the final strike. The list then holds for the same 2.4 s. The lamp blinks on the same beat throughout. [DispatchScreen](../../equipment/dispatch_screen.gd) holds the beat.
- Approved terminal page: an inverse bar with the station code and state, the demand with counts, and the quota at the bottom. While the supervisor speaks, the whole page changes to the current phrase in 80 px type over a moving voice trace, and the lamp blinks every 0.4 s.
- [monitor_bank.gdshader](../../assets/models/dispatch_network/monitor_bank.gdshader) draws all small tubes without viewports: flat lines, one heartbeat (`yours`, tube 16, right of the terminal), or the voice from 24 `levels`. `lit` wakes them in order with the player's tube last; `dead` and `missing` are bit masks. [lamp_bank.gdshader](../../assets/models/dispatch_network/lamp_bank.gdshader) blinks the lamps; stopping its `clock` freezes every relay. [MachineWall](../../world/relay/machine_wall.gd) shows how to drive both and where the colliders go.
- [floor_wear.gdshader](../../assets/models/dispatch_network/floor_wear.gdshader) wears the paint off along up to eight points on a flat mesh just above the floor, with optional foot hollows.
- Approved dispatch room: the shaded lamp over the dais is the only fixture, so [MegashelterRoom](../../world/megashelter/megashelter_room.gd) hangs no fluorescent lamp here. The rest is green light from the tubes, and the corners with the battery socket, the beacon and the masks stay black without a flashlight. A soft spot makes the lamp's pool, a small shadowed omni at the bulb lights the lining under the shade, and a weak one over the dais stands in for the bounce. Masks hang on the port's wall with the last hook free. The port stands clear of the machine's wing with its hatch open, in the mirrored room too. [DispatchRoom](../../world/relay/dispatch_room.gd) holds the placements and light values.
- The terminal needs a light of its own: an `OmniLight3D` in the screen's green 0.8 m in front of its back plate, without specular, brightening with the voice. It casts shadows, so the port, the tube and the chair stand out against the walls, the wall beside the machine stays dark, and no light passes into the neighboring rooms. The two unshadowed glows on the machine's wings must stay short of the side walls.
- The delivered item itself travels in the tube. [TubeRun](../../world/relay/tube_run.gd)`.fit` copies its visible meshes, turns the slimmest section across the tube and shrinks anything wider than the 0.43 m bore. Of the demand items only the gasoline can shrinks, to about half. Dark items are hard to see behind the glass; the user turned down a lamp in the glass sections.
- Keep at least 0.35 m of barrel between a glass section and an elbow, because the goods are drawn only while they overlap glass and would cut through a bend.
- The tube hangs 0.34 m below the 3.6 m ceiling, which clears the 3 m doorways. Stay 1.2 m from the north and south walls, where the beams are, and off the ceiling duct.
- Approved beacon: a tick every 1.5 s, on which the wheel jumps one of its 12 positions and the lamp flashes for about 0.2 s and fades. Position 6 has no notch, so every twelfth tick has no flash. The `OmniLight3D` in the lamp casts shadows, so the cage throws its bars on the wall; `Lamp` and `Window` must not cast any. A small pilot light behind the window shows the wheel on each flash, and the filament keeps a faint glow. It runs while the station is dead and stops where it stands when the wake-up finishes. [BeaconBox](../../world/relay/beacon_box.gd) holds the values.
- Approved warning lamps: all three breathe together, 4 s from one full glow to the next, down to 14%, and are off in a dead station. [warning_glow.gdshader](../../assets/models/dispatch_network/warning_glow.gdshader) draws the halo without fog and keeps a minimum size on screen, so the lamps show before the building does. They still disappear with the unloaded chunk.
- [AntennaTower](../../world/relay/antenna_tower.gd) holds the lamp values and `spot(plan)`, which places the tower on the tallest roof, clear of roof plant, parapets and taller wings. On seeds 1 to 1000 it always finds a place, 50 of them on a lower roof because the tallest has no room.
- Strike: the round shows for its last 0.42 s at 330 m/s as a dark shape on a burning trail. [strike_streak.gdshader](../../assets/models/dispatch_network/strike_streak.gdshader) covers the whole path: white-hot fire behind the motor, embers that glow on for about a second, then smoke lit by the scene, gone `LINGER` after the hit. The fire keeps a minimum width on screen, so it reads from afar and at night. A dud leaves the same trail. A blast leaves a ring 0.27 m high around a hole 3.9 m wide, soot out to 7.5 m and pieces out to 12 m. A dud leaves a ring 0.3 times that size, shudders for half a second and smokes. [StrikeImpact](../../world/strike/strike_impact.gd) holds the values and borrows the oil barrel's fire effect with [its own sounds](../../assets/audio/strike/README.md).
- [StrikeCrater](../../world/strike/strike_crater.gd) builds the ground from a seed over any `ground(x, z)` query, such as the chunk's `TerrainGrid`. [crater.gdshader](../../assets/models/dispatch_network/crater.gdshader) follows the view ray into a bowl 0.75 m deep, so the terrain and its collision stay as they are; anything standing in the hole appears to float. Only a dud has a collider.
- Approved delivery: about 3 s of travel, 1 s of silence, then the door's gap glows dark red for 0.9 s and fades. Put its `OmniLight3D` just behind the leaf's face, without specular or shadows, so it lights the floor and the tube but not the front of the door.

## Implementation contracts

- `SignalSchedule.at(time)` is pure: the same seed, id and time give the same segment. Its draws use their own `SitePlan.random_for` domains. Station reports hold a fixed `report_slot`, so a changed demand does not move what follows.
- `SurveyAntenna.programmes` holds the one clock all signals share. It runs without power or a listener, stops only with the game, and is never saved. A receiver that is picked up and mounted again starts a new one.
- `SignalBulletins` looks up real sites for clues and the guaranteed signals, so the receiver runs it on its worker thread together with the sources.
- A giant's unit number follows from `SlenderSpeaker.serial`, which the forest spawner takes from the encounter cell.

- Demands are pure functions of the world seed, the station id, the distance from the opening and the known recipes (`RelayDemand.random_for`, versioned by `RelayDemand.VERSION`). They are rebuilt, not saved. `RelayDispatch.set_known_recipes` drops cached demands.
- `DispatchQuota` reads only the times and points it is given, in `WorldClock.elapsed_seconds` and world XZ. It announces changes through `phase_changed`, `delivered` and `restored`. It also knows which stations are repaired; `RelayDemand.needs_power` only tells how a station started, so ask `DispatchQuota.needs_power` for the current state.
- `DispatchNetwork` converts the quota's game time to real seconds (`strike_seconds`, `strike_length`); `StrikeControl` works in real seconds and reads the countdown from there. It owns the round in the air, so `stand_down` removes it.
- `StrikeControl` treats a player inside a `PoiInstanceManager` as indoors. While they are inside it aims nothing; the manager's `stream_anchor` stands for their place outdoors, for a final round already on its way.
- `BodyRecovery.condemned` marks a unit the network has written off. It still wakes from a finished print, but never revives on the spot. `watched` keeps its death from closing the view or taking the camera back.
- Rounds share `BarrelExplosion.damage` with the oil barrel. `DispatchProfile.blast()` supplies the numbers.
- `StrikeControl` ends the run through `RunEnding.begin`. If god mode prevents the first death, the last round targets the occupied RV or the nearest RV in the same world without waiting for a reprint. The body survives and the unit is still lost.
- Bearings treat -Z as north, matching `RegionPlanner` keys.
- Every whitelisted supply has a recipe made only of scavengeable materials, and a power item can always be crafted. The test also walks six greedy deliveries on several seeds and checks that the list never empties.
- Where no `DispatchNetwork` is in the tree, a station counts as online and asks for nothing, so interiors can be shown and tested alone.
- `DispatchNetwork.station_of` maps an interior, its stairs or its bunker to the relay id `region:x,y:slot:relay`.
- `DispatchRoom` only moves the hatch and the goods. `RelayStation` holds the inventory record in the open port and what the supervisor still has to answer. `PoiInstanceManager` calls `RelayStation.leave_goods` before every interior snapshot, so an item is in the port or in the snapshot, never both.
- The open hatch and the opening are separate `RelayControl`s on the `REACH` layer, which the interaction ray meets and bodies do not.
- `PoiInterior` calls `RelayStation.wire` once all rooms stand; the horns hang on each shelter room's `duct_face`.
- The player is never outdoors when a station comes up, so `DispatchNetwork` keeps the roof's sign-on until the player and the building share a world.
- `SupervisorVoice.ident(pitch)` compensates for the tablet's lower playback speed, so the ident sounds the same everywhere.
- `StationCode` paints a worn dark field behind its characters, so they read on sunlit and shaded walls. It cuts the characters from [station_stencil.png](../../assets/materials/dispatch_network/station_stencil.png); its `GLYPHS` must match the order in [station_code.py](../../art_source/dispatch_network/station_code.py).
- Every item a station can ask for, and every line the supervisor speaks, needs its words in the [word bank](../../scripts/audio/dispatch_voice/words.json).
- Dispatch state is not part of the F6 checkpoint. A load starts a new quota, also during a strike, per the [save freeze](saves.md#freeze-policy).
