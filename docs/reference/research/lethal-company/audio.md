# Audio in Lethal Company and ApocalypseRV

What can a player infer before seeing the threat? The clearest difference is how the two games separate distance, intent and location. Lethal Company gives some threats a distinct distant sound. ApocalypseRV already communicates pursuit through rhythm and makes the RV shell, wind and engine affect what reaches the listener. The most useful experiment is whether a player in the bunker can tell **which way a threat can reach them**.

## One action, two recordings

The RadMech prefab has an `InitialBlast` source and a child named `ChargeForwardSFXFar`. Their assigned clips have nearly identical durations. The distant recording concentrates much more energy in the bass, even before Unity applies distance attenuation.

| Measurement | StartChargeForward | StartChargeForwardFar |
|---|---:|---:|
| Duration | 1.050 s | 1.055 s |
| Whole-clip RMS relative to full scale | −16.86 dB | −19.71 dB |
| Energy below 250 Hz | 78.8% | 93.0% |
| Energy at or above 1 kHz | 3.47% | 0.19% |
| Source volume | 1.00 | 0.85 |
| Configured maximum distance | 70 | 90 |
| Selected custom curve keys (normalized distance, gain) | (0.20, 1), (0.47, 0.51), (1, 0) | (0.32, 0), (0.51, 0.34), (0.71, 1), (1, 0) |

Turning down the first clip alone would leave its spectral proportions unchanged. The second clip also has a curve that rises with distance before falling away. Together these settings allow a distant impact to carry the warning while leaving the sharper attack to the nearer source. The asset data cannot establish their playback timing or the processing used to make the recordings.

ApocalypseRV's Lighthouse Giant [walking step](../../../../assets/audio/events/lighthouse_giant/step.tres) and [stomp](../../../../assets/audio/events/lighthouse_giant/stomp.tres) draw from the same five samples. The stomp raises the event level from −5 to 0 dB, priority from 1 to 2 and maximum distance from [65](../../../../assets/audio/attenuation/giant_close.tres) to [110](../../../../assets/audio/attenuation/giant.tres). These are different actions. Walking also layers a pad sound. The [giant controller](../../../../enemies/lighthouse_giant/lighthouse_giant_audio.gd) deliberately leaves distant patrol warning to the beam. A good first comparison would change only the distant **stomp** and preserve that rule. Check laptop speakers as well as headphones since a bass-heavy warning may disappear on small speakers.

## What the monster tells you

| Local Unity object | Observed configuration | What to listen for |
|---|---|---|
| ForestGiant | NearSFX, VoiceSFX and FarWideSFX have maxima of 17, 45 and 80. FarWideSFX has gain keys of 0, 0.67 and 0 at normalized distances 0.38, 0.72 and 1. | Can the player detect size or presence before resolving individual steps? The far source has no default clip, so its actual content needs a live check. |
| SpringMan | The footstep source spelled `FoostepSFX` ends its linear curve at 11, VoiceSFX at 28. | Losing the footstep cue need not mean the enemy has left. Test each cue separately. |
| NutcrackerEnemy and MouthDog | TurnBodySFX has a looping 0.428 s turn clip. The dog's VoiceAudio has a looping 20.211 s breathing clip. | A short mechanical cycle can mark an action. A long breath bed can indicate continued presence. Loop flags alone give no start or stop rules. |
| Centipede | ClingToPlayer2DSFX has a constant spatial blend of 0 and an 8.449 s local clip. VoiceSFX has a blend of 1. | A sound attached to the listener can communicate bodily danger without suggesting a direction to turn. |

ApocalypseRV already has a strong example of communicating intent. The [Raker](../../../../enemies/raker_audio.gd) alternates wandering calls every 5–10 seconds, sniffs every 1.9–2.6 seconds while searching and pants every 1.18–0.58 seconds during pursuit, with ±8% timing variation. The pursuit interval shortens as the Raker closes from 14 to 2.5 units on its target or last known position. A hidden player can hear urgency without gaining certainty that the monster has located them. Footfalls follow gait and foot bones independently. Preserve this distinction when testing any muffling effect.

## Rooms, walls and voices

The local Unity files expose three separate controls over space.

- **Background.** Six LevelAmbienceLibrary objects pair ForestType, Level1Type and MansionType with Mineshaft variants. Names show grouping, without establishing playback odds.
- **Room response.** DeepShaftTile contains both LargeRoomReverb and CaveReverb trigger paths. The mine elevator has its own trigger. Twelve named ReverbPreset assets include Elevator, ConcreteTunnel, SmallRoomReverb and OutsideForest. A change in room response could mark a threshold even when [visibility](rendering-visibility.md) is poor.
- **Source treatment.** OccludeAudio appears on the mech's far blast, giant sources and SpatializedPlaybackPrefab. That voice prefab also carries VoicePlayback, reverb and low/high-pass components. Some filters start disabled. This supports treating communication as part of the space. It does not establish the wall test, filter settings during play or whether voices travel through doorways.

In ApocalypseRV the [instance manager](../../../../world/instances/poi_instance_manager.gd) selects a listener viewport and room profile. The [bunker](../../../../world/instances/catalog/bunker.tres) uses one small-room reverb and tone across its halls, rooms and stairs. It disables [random indoor sounds](../../../../world/world_ambience.gd), leaving more room for real activity. This profile alone provides no acoustic landmark at a stair landing.

The [Sfx mixer](../../../../core/audio/sfx.gd) already makes the RV a meaningful listening position. Full shell cover moves the affected bus from 20.5 kHz to 1.5 kHz and reduces it by 8 dB over 0.3 seconds. Engine or wind masking can take another 6 dB from Exterior, using the stronger of the two. Full wind reduces Exterior one-shot panning strength to 0.4. A player can therefore hear a threat yet have trouble locating it. Test opening the RV and stopping the engine separately.

Keep player perception separate from enemy hearing. The [dormant Raker check](../../../../enemies/raker_bunker_behavior.gd) compares vertical separation and straight-line distance with the noise limits, then records a location to investigate. Changing the player's reverb or filtering would leave this check unchanged.

## Suggested listening tests

1. **Blocked route first.** Use [bunker seed 2](interiors.md) with the listener in room 13 and a controlled moving sound in 15. The direct link is blocked. The route starts toward 11, then 7, then 15. Compare current placement with an experimental version that softens the direct sound and places a quieter cue at the first open doorway. Ask separately where the creature is and which door it will reach first. Repeat with the link open. Record wrong first turns, missed warnings and response time.
2. **Stair recognition.** On a multi-floor seed, replay the same footsteps on a landing and in a corridor at equal distance. Compare the existing profile with a short transition to a distinct stair reverb. Count correct room identifications and check that players can still distinguish sniffing from panting.
3. **Outdoor warning.** Keep the beam, distance and animation fixed. Compare the current stomp with a darker distant version at matched RMS. Ask whether listeners heard a heavy impact, identified the action and located its bearing. Repeat under wind and with the engine running. Reject a change that makes routine walking sound like an attack.

## Evidence and limits

Read-only inspection of Steam app 1966720, build 22825947, using UnityPy 1.25.4. Unity sources and clips above come from `sharedassets1.assets`, interior examples from `sharedassets3.assets` and the voice prefab from `resources.assets`. The scan of top-level asset and level files found 1,058 AudioSource records, 293 OccludeAudio components and 291 AudioReverbTrigger components. These totals include templates, test objects and repeated placements. They do not measure concurrent playback.

For the two mech effects, decode stereo 48 kHz 16-bit PCM, compute RMS across both channels, then sum channel powers from 2,048-sample Hann windows at 50% overlap with zero-padded ends. Band shares use FFT bin centers and total power. RMS matching does not guarantee equal perceived loudness. No game recordings or extracted assets are included.

ApocalypseRV comparison uses source and resources at `0fb1f3d9`. Unity distances are serialized settings in engine units. Neither game was auditioned live for this study. Listener judgments, runtime overrides and the proposed comparisons remain unverified.
