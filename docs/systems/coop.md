# Co-op

Up to four players, one of whom hosts. Design intent is in [GDD section 9](../../GDD.md), the remaining work in the [co-op plan](../plans/coop.md).

## Features

- The host runs the whole world. Every other machine builds the same world from the seed and shows replicas of everything that moves or changes.
- Solo play has no session: [Coop](../../coop/coop.gd) answers every question with "no" and costs nothing.
- There is no menu entry yet. Arguments after `--` open it, see [CoopEntry](../../coop/coop_entry.gd): `--coop-host[=port]` on the host and `--coop-join=address[:port]` on the others. The title screen then shows who is linked, and the host's dispatch starts the run for everyone.
- F6 and F9 do not work in co-op.

## Rules and values

- Joining is possible only before the host dispatches. A mismatched version, a full run or a departed one is refused with a reason.
- Every machine waits until all worlds can be played, then everyone wakes together. The host wakes on the print bed, the others beside it.
- Losing the host ends the run and returns everyone to the title. A teammate who leaves drops what they carried.
- A dead teammate is printed in the RV as in solo play. When nothing can print, they watch a living teammate (mouse to look around, the interact key for the next one) and the order is placed as soon as a station can take it.
- The run is lost for everyone at once: when all are dead and nothing can print, when everyone is dead and one of them gives up a stalled print, or by the final strike.
- A guest keeps looking for its host while on the title screen, so the windows may open in any order.
- Players pass through each other, and a teammate's body never pushes the RV.

## Implementation contracts

| Part | Owns |
|---|---|
| [CoopSession](../../coop/coop_session.gd) | The link, the roster, the start, and the Player of each machine |
| [CoopBodies](../../coop/coop_bodies.gd) | Poses of players, the RV, loose items and monsters, and the key presses a guest sends |
| [CoopState](../../coop/coop_state.gd) | Which items and monsters exist, the state of every node, requests to the host and one-off events |
| [CoopLink](../../coop/coop_link.gd) | One incoming stream and its playout clock |

- **Bodies.** A `puppet` is a Player moved by its owner's machine. A `mirrored` Player shows the host's word on health, items and seats and changes none of it. On the host a teammate is a puppet only, so the simulation treats it like any player. On a guest every Player is mirrored.
- **Poses** travel relative to the ground, the RV or an interior, stamped with physics ticks. A change of frame is taken whole.
- **Who moves a teammate.** Their own machine does, except while `held_by_host()`: a seat, a hold, a bed, death. When the host moves a teammate itself, `CoopBodies` notices the difference, raises the epoch and tells the owner. Poses from an older epoch are ignored.
- **Bronze statue.** The high bit of the movement mode byte carries the owner's fully closed eyelids. The host decides visibility, speed and contact. The host sends each landing and its movement timestamp reliably. Guests discard earlier poses and skip interpolation across jumps. The host sends the piano phrase index with each reveal (−1 for silence). Guests skip a phrase if their previous cue is still playing. Each peer freezes its visible player pose on a copper death.
- **Death.** The host runs [body_recovery.gd](../../player/body_recovery.gd) for every player. `Player.net_state()` carries its phase, and the owner's machine plays the fall, the record, the view of the bed and the wake-up from it. `WAITING` exists in co-op only.
- **The end.** `RunEnding.begin()` on the host tells every guest, with the host's account of the run.
- **Key presses** go to the host with the view they were made from, and run through `Player.feed_input`. Code that handles keys checks `acts_on_keys()`. Climbing is the owner's own movement and stays on their machine.
- **State.** A node takes part by having `net_state()` and `apply_net_state()`; `coop_state.gd` lists the rest of the contract. The host compares each node five times a second and sends what changed.
- **Replicas.** The host creates every Item and Monster. One that a guest creates itself is removed with a warning. `_physics_process` stops on a replica unless it has `const NET_TICKS := true`.
- **Outdoors.** Guests interpolate the host's [clock and weather](environment.md#the-clock-is-the-only-writer-for-outdoor-lighting). The [dispatch network and strike](dispatch.md#implementation-contracts) keep their authority on the host. A guest's feed shows the host's [opening orders](opening.md#implementation-contracts), and both garage leaves follow the host.
- **Seeded scenery.** [OutdoorChanges](../../world/outdoor_changes.gd) sends each spent mine and felled tree by its seeded id. Loaded tiles show the event and the guest's world field keeps the change when a tile loads later. The host decides contact and damage.
- **Requests.** A guest's menus call `Coop.ask(node, method, args)`. The method has to be in the node's `NET_CALLS`, and the host checks the request as it would a local one.
- **Sounds.** `Sfx.play` on the host also plays for every teammate in earshot. A sound that each machine makes from its own picture, such as a footfall, passes `each_machine`.
- `Coop` leaves its session untyped. Items load that file and the session knows every item, so a typed link would load them in a circle.
- Tests: [coop_peer.gd](../../tests/support/coop_peer.gd) starts guests as further headless processes behind a relay that delays and loses packets.
