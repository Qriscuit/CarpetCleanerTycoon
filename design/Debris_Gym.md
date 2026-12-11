# First-school debris gym

The Gym opens on a Mixed carpet with crystals and hair above dirt-laden fabric. Separate Dirt, Crystals, Hair, and Wet exercises remain available. Every dry exercise uses the first shop's carpet dirt and brush cleaning. Open it from the home screen's settings, or run `res://scenes/test/rug_cleaning_gym.tscn`. These are repeatable practice fixtures: their coins, completion state, and resets do not change the production wallet, saved job, or unlocks.

The implementation lives in [gym.gd](../CarpetToy/scripts/gym.gd), [gym_debris.gd](../CarpetToy/scripts/gym_debris.gd), and [gym_hud.gd](../CarpetToy/scripts/gym_hud.gd). Reset draws another carpet design from the existing catalog. The shared [dirt controller](../CarpetToy/scripts/dirt_controller.gd) supplies the carpet shader, mask, brush footprint, stroke efficiency, and repeated-pass cleaning rules.

## Play and material states

Select a tool, then press and drag with the mouse or a finger. The working model appears only during contact; release hides it. Touch contact is offset above the finger. Carried material remains held between gestures, so a player can resume a route or touch the bin to dispose of it. Switching tools ends the current stroke. Reset and exercise switching clear the local exercise. The Gym has exactly two camera orientations: overhead and a fixed 25-degree pitch from overhead, both square to the rug. Every exercise, including Wet, uses these same views. Reset, resizing, and lifecycle framing retain the selected orientation. The camera button switches between Top and Pitched.

| Exercise | What to do | Material journey |
| --- | --- | --- |
| Mixed | Use Brush, Hammer, Roller, Vacuum, and Grab, or let the helper choose tools. | Dirty fabric, five crystal clusters, and five hair tufts: 192 fines, 20 shards, and five lifted tufts. |
| Dirt | Brush dirt out of the carpet, vacuum the released fines, then carry the sacks to the bin. | Continuous carpet dirt releases 192 fines through 64 clearance milestones. Every 24 vacuumed fines eject a sack. |
| Crystals | Tap the hammer or swing into crystals. Gather shards, then brush and vacuum the carpet beneath them. | Twelve clusters take three strikes each and become 48 collectible shards. The carpet contributes 192 fines; intact crystals obstruct the brush. |
| Hair | Roll tangled hair into a sack, then brush and vacuum the carpet dirt. | Fifteen tufts first detangle, then lift into the sack; the carpet contributes 192 fines. |

Each fresh hammer press can strike once. A held swing needs meaningful travel into a crystal; leave that crystal before swinging into it again. Holding still or tiny input jitter never repeats damage, and the 0.30-second recovery cannot create a delayed hit. A damped wrist motion tilts and sways the hammer with movement and settles at rest. Sway is 2.5 times the original strength; the bottom end cap of the handle stays anchored while the shaft and head rotate, including during recoil. Every successful player or helper hit, including the final fracture, produces a small gold-and-white spark burst. Brushing and rolling require movement. Only brush strokes clear the carpet mask. Bin contact arcs the carried sack over the rim and shrinks it into the bin. Ordinary idle time never destroys or disposes of waste.

The helper starts enabled and can finish an untouched Mixed, Dirt, Crystals, or Hair exercise without player input. He selects a job from the material in front of him, walks to it, equips the appropriate small tool, does the work, collects the released material, and takes sacks to the bin. Carpet dirt needs brushing and vacuuming; crystals need hammer strikes followed by gathering shards into a visible local pile and bagging them; hair needs rolling, lifting, and bagging. He clears crystals that block his brush and disposes of an incompatible sack before collecting a different material. He can also carry away ground sacks ejected by the player's vacuum. The helper button shows his current activity and can switch assistance off at any time.

Source work and disposal use the same material ledger and reward rules for both actors. The helper keeps his selected job through nearby player movement, tool changes, partial work on his target, and work elsewhere. He moves on when the current source or dirty sample is finished, the selected loose piece has been collected, or his target sack is no longer available. Normal sack-capacity and bin trips remain part of his own workflow. He never takes the player's held sack. His own sacks hold 24 dirt pieces, 12 crystal shards, or five hair tufts before a bin trip. Turning him off leaves any carried sack on the ground for collection; turning him back on resumes useful work. When the player picks up his sack, it adopts the normal player size and capacity. Focus loss, application pause, and a paused scene tree suspend work and rewards. He stops after the exercise is clean.

## Cartoon helper impacts

A moving brush sweep or deliberate hammer tap/swing can hit the helper directly. Nearby movement alone does not interrupt him, and stationary contact, tiny brush jitter, Roller, Vacuum, and Grab cannot trigger a hit. Hammer contact uses the same gesture and recovery gates as crystal strikes.

Impact strength follows the tool's horizontal speed at contact. Slow moves give a short nudge and restrained lean; faster swipes progressively add distance, rolling time, and flailing limbs, up to a long floor-level roll across the room. Strength rises from a nudge around 0.15 m/s to a full throw at 3 m/s, using actual pointer-sample time for both mouse and touch. A stationary hammer tap gives a small nudge. The helper and his clothes/tools are 18% larger, with matching contact, collision, and return-walk clearance.

Wall impacts use his actual speed on arrival. At or above 3 m/s, he compresses flat against the wall for 0.10 seconds, then springs straight inward with a trampoline-like boost and no tangential drift. Below that speed, he holds a spread-limb splat for 0.18 seconds, then flops down onto the floor over 0.34 seconds before getting up. The bin and pots retain their ordinary collision response. Both the Top and Pitched views remain fixed. [`gym_helper_tumble.gd`](../CarpetToy/scripts/gym_helper_tumble.gd) bounds the floor motion and wall reactions so repeated springs cannot extend the action indefinitely. [`gym_helper_space.gd`](../CarpetToy/scripts/gym_helper_space.gd) derives the room perimeter and prop positions from the room's authored transforms. He cannot be hit again during the tumble or the following 0.4-second recovery grace.

His carried sack stays with him without losing contents or awarding coins. Any interrupted gathering or vacuum transfer returns its existing pieces to the floor. Once upright, he walks around solid props to reach the same unfinished job; if the player finished it during the tumble, he chooses another task normally. The return uses a small finite waypoint route built after recovery, without changing his ordinary task choices. Pause freezes the animation; reset clears it. The body, limb, clothing, and tool nodes are reused throughout.

## Helper clothes

The helper begins in the outfit saved under **You → Clothes**. The fifteen choices include Original, four everyday looks, five adventure looks, and five legendary looks: Phoenix, Storm, Void, Verdant and Astral. The **Clothes** button at the upper right of the dry-practice panel cycles through local previews. These previews survive carpet resets and exercise changes, leave the real appearance save untouched, and do not reset the helper's current cleaning job or sack. To keep an outfit between visits, choose it from the home wardrobe. Clothing and modeled gear follow his body and limb poses while he brushes, hammers, rolls, vacuums and carries sacks. Legendary embers, lightning, shards, leaves and stars animate through the same work clock and freeze when work is suspended. See the [outfit model notes](../CarpetToy/assets/character/outfits/README.md).

## Carpet dirt

Dry practice uses the actual production carpet mask rather than raised mud meshes. Hair and crystals remain separate objects above the fabric. Removing either leaves the underlying dirt intact, and vacuuming collects already-released fines without cleaning bonded carpet dirt.

One invisible ledger source tracks the actual mask clearance. Sixty-four clearance milestones release three fines each while progress follows partial brush work continuously. The helper targets remaining dirty pixels and uses the same brush strokes as the player, including around the carpet fringe. The historical [`gym_mud_field.gd`](../CarpetToy/scripts/gym_mud_field.gd) and its standalone preview remain available for earlier art comparisons; they are not the active gym dirt.

## Filling and carrying sacks

Fine dirt follows `airborne → loose → vacuuming → reservoir → sacked → depositing → deposited`. Suction parcels visibly reach the real intake before entering the reservoir. A batch of 24 ejects a dirt sack; any final partial reservoir flushes once all source dirt is released and all remaining fines are collected. A sack follows `ejecting → ground → carried → depositing → deposited`. Crystal and hair sacks begin carried, accepting their respective pieces directly.

Only one player sack is held at a time. Grabbing another sack of the same material merges it when the combined count fits. Dirt sacks hold 96 fines, so four 24-fine sacks can merge before a bin trip. Crystal and hair capacities are 48 and 15. Incompatible or over-capacity sacks remain available on the ground. Merging creates no new waste or rewards. Deposited sack slots are reused.

The six painted sprites are separate transparent PNG assets: small/full dirt, crystal, and hair sacks. [`gym_sack_visual.gd`](../CarpetToy/scripts/gym_sack_visual.gd) faces them toward the camera from a knot pivot, adds carrying sway and a filling bounce, and grows their scale from 0.68 to 1.20 according to fill. The full artwork switches in at 55% capacity; a new 24/96 dirt sack uses the small artwork. The [asset notes](../CarpetToy/assets/gym_models/README.md#painted-sack-art) link all six source files and the exact built-in ImageGen prompt/provenance record.

## Practice rewards and completion

Each valid material transition pays once. Repeated contact with depleted sources, previously vacuumed dirt, or disposed material cannot pay again.

| Exercise | Release work | Vacuuming | Bin disposal | Completion bonus | Full exercise |
| --- | ---: | ---: | ---: | ---: | ---: |
| Dirt | 64 soil stages × 2 = 128 | 192 | 192 | 25 | **537** |
| Crystals | 128 soil + 36 strikes × 2 = 200 | 192 | 240 | 25 | **657** |
| Hair | 128 soil + 15 tufts × 3 = 173 | 192 | 207 | 25 | **597** |
| Mixed | 128 soil + 15 strikes × 2 + 5 tufts × 3 = 173 | 192 | 217 | 25 | **607** |

Helper vacuuming and disposal use the same per-piece reward accounting as player work. Progress assigns 60% to releasing source material and 40% to depositing all waste. Vacuuming pays a coin but does not count as disposal. The final 25-coin award fires once, after both work and disposal are complete. These are prototype reward budgets, not the campaign's upgrade economy.

## Interaction audio

[`gym_interaction_audio.gd`](../CarpetToy/scripts/gym_interaction_audio.gd) uses 23 original offline-generated WAVs from [`assets/audio/gym`](../CarpetToy/assets/audio/gym): five sustained contact loops (brush, roller, vacuum, hose, squeegee) and 18 cues for work, motor start/stop, sacks, bin drops, coins, completion, and UI actions. [`tools/build_gym_audio.py`](../tools/build_gym_audio.py) regenerates the mono 44.1 kHz PCM16 assets with NumPy and writes an audition timeline plus numerical peak/DC/loop-seam checks under `build/gym-audio/`. There is no runtime audio synthesis.

Playback uses five permanent loop voices and eight shared event voices. Per-event gaps throttle bursts; a coin burst produces one restrained tick instead of hundreds of overlapping sounds. Event priorities protect completion feedback. Contact loops have a 0.14-second refresh timeout, smooth attack/release, and one vacuum startup/tail per engagement. Quiet helper brush, roller, vacuum, and cloth loops follow his actual working states, while strikes, breaks, pickups, and deposits use the shared event cues. The combined linear-gain budget is 1.30. Effects preferences, application focus, pause, and audio context gate playback; restoring focus or unmuting does not replay stale events. Normal `--shop-test` runs exercise the streams with output muted.

## Geometry and mobile bounds

The [native model factory](../CarpetToy/scripts/gym_debris_models.gd) supplies shared opaque meshes. Crystals use pointed spires and a separated fracture variant; hair uses intersecting tapered tubes with visible loops and wisps. The carpet dirt uses its existing shader and mask. Older model and vacuum contact sheets preserve the earlier mud prototypes.

The controller reserves 18 source visuals, 480 waste slots, and 24 sack visuals. Mixed produces 217 pieces; Crystals produces the most at 240. All visible fine dirt shares one MultiMesh batch; individual waste MeshInstance3D nodes are hidden for dirt. Fragment motion uses bounded scripted updates. Contact is bounded to X ±1.65 m and Z ±1.85 m at Y=0.072 m. Swept dirt lands within X ±1.48 m and Z ±1.72 m, keeping every piece within collection reach. [`gym_crystal_hit_vfx.gd`](../CarpetToy/scripts/gym_crystal_hit_vfx.gd) reuses six brief spark bursts in one 42-instance batch, without per-hit node allocation or lights.

[`gym_vacuum_vfx.gd`](../CarpetToy/scripts/gym_vacuum_vfx.gd) replaces the small player vacuum and its narrow hose with a flared hollow mouth, teal conduit, cream ribs, a faint suction cone, and rotating wind streaks. Its three MultiMesh batches contain 18 tube segments, 23 ribs, and 36 wind segments. Together with mouth, outlet, and cone, it uses six permanent visual nodes and builds no per-frame mesh surfaces. The controller manually ticks it; it follows the contact point and hides on release. The sack outlet stays at `(1.2, 0.13, 0.6)` in controller-local coordinates.

Sack source PNGs are preserved, while Godot import settings limit all six textures to 512 pixels and generate mipmaps. The six imported textures are cached across sack instances; Sprite3D uses mipmapped linear filtering. Sacks and the faint suction cone introduce bounded transparent drawing in addition to the opaque geometry.

These bounds support phone-oriented implementation, but do not establish phone performance. Remaining device work: profile CPU/GPU frame times, draw calls, texture memory, transparency overdraw, and audio mixing on target Android hardware; test sustained heating, all released waste, accumulated sacks near the outlet, narrow portrait layouts, and touch routes to the bin. Shard and hair MeshInstance3D nodes remain separate potential draws; further batching should follow those measurements.

## Validation

Use **Godot 4.7.2 stable Mono/.NET only**, through `tools/run_godot.ps1`. Keep the matching GodotSharp bundle and export templates. All gameplay checks must receive the literal engine separator and isolated-save flag: `-- --shop-test`.

In PowerShell, pass an argument array and splat it. A bare `--` can be consumed by PowerShell's script argument parsing before the wrapper forwards the arguments, which leaves Godot without the required user-argument separator.

```powershell
$gymProjectPath = Join-Path $PWD 'CarpetToy'
$gymTestArgs = @('--headless', '--path', $gymProjectPath,
    '--script', '../tools/validate_debris_gym.gd', '--', '--shop-test')
& '.\tools\run_godot.ps1' @gymTestArgs

$gymRenderArgs = @('--path', $gymProjectPath,
    '--script', '../tools/validate_debris_gym.gd', '--', '--shop-test', '--debris-capture')
& '.\tools\run_godot.ps1' @gymRenderArgs

$gymRegressionArgs = @('--path', $gymProjectPath,
    '--script', '../tools/validate_gym.gd', '--', '--shop-test')
& '.\tools\run_godot.ps1' @gymRegressionArgs

$gymAudioArgs = @('--headless', '--path', $gymProjectPath,
    '--script', '../tools/validate_gym_audio.gd', '--', '--shop-test')
& '.\tools\run_godot.ps1' @gymAudioArgs

$gymHelperArgs = @('--headless', '--path', $gymProjectPath,
    '--script', '../tools/validate_gym_helper.gd', '--', '--shop-test')
& '.\tools\run_godot.ps1' @gymHelperArgs

$gymMixedArgs = @('--headless', '--path', $gymProjectPath,
    '--script', '../tools/validate_gym_mixed.gd', '--', '--shop-test')
& '.\tools\run_godot.ps1' @gymMixedArgs
```

Add `--log-file` with an absolute workspace path before the `--` separator if the default user-log directory is unavailable. The debris validator uses a disposable save and verifies both ledger contents and saved bytes remain unchanged. It covers source release, collection conservation, reward deduplication, completion, brush obstruction, paced strikes, mouse/touch routing, reset/switch behavior, pause/focus handling, helper work, and retained wet practice. Renderer captures are written under `build/debris-gym-validation/screenshots_<process-id>/`. The broader Gym validator covers existing wet tools and layout behavior. The audio validator covers asset formats, loop boundaries, fixed voice pools, envelopes, event bursts, priorities, mix limits, preferences, focus, pause, and ledger isolation. Append `--audition-audio` after `--shop-test` for an explicitly audible audition.

`tools/preview_gym_debris_models.gd` checks the native model geometry/cache contracts and renders its contact sheet when run with a display. `tools/preview_gym_mud_field.gd` renders the same seed at different coverage settings and a second seed at matching coverage. Current validator result footers and rendered captures are the evidence for a particular revision. Windows renderer checks do not substitute for Android device testing.

`tools/validate_gym_helper.gd` starts all three material exercises untouched and advances the helper's actual work clock until every piece reaches the bin. It also covers shared targets, player-held sacks, interruptions during gathering and carrying, reset, partial player vacuum intake, pause/focus, live activity labels and sounds, fixed node identities, exact rewards, and unchanged production saves. Remove `--headless` and append `--helper-capture` to save rendered action screenshots under `build/gym-helper-validation/`.

`tools/validate_gym_mixed.gd` checks dirty fabric in every dry mode, exact brush-mask equivalence with the first shop, tools that must leave bonded dirt untouched, full helper completion, waste/reward conservation, reset, wet-mode handoff, stable node pools, and save isolation. `tools/validate_gym_hammer.gd` checks deliberate strikes, held contact, jitter, swept collision, cooldown, wrist motion, player/helper spark events, and effect pooling. `tools/preview_gym_carpet.gd` renders the real dirty carpet, brushed track, and player/helper impacts under `artifacts/gym_carpet/`.

The older 2026-10-25 blob coverage measurements describe the retired mud prototype. On 2026-11-03, Godot 4.7.2 stable Mono validation passed with zero failures: rendered five-mode Gym camera/layout/wet/catalog regression **2,915 checks**, rendered mouse/touch hammer regression **69**, carpet-soil integration **41**, debris/sack integration **146** in both headless and rendered runs, and autonomous-helper regression **225**. Camera checks cover exactly two orientations across every mode, reset, resize and inherited lifecycle framing. Hammer checks verify the fixed handle-base pivot and stronger sway. The other suites cover exact production brush-mask equivalence, full helper completion at 60 Hz, interruptions, all waste and rewards conserved, and unchanged production save bytes.

The wall-reaction revision passed **239 headless and 469 rendered checks** in `tools/validate_gym_helper_bonk.gd`: fast inward spring release without tangential motion, slow splat-to-fall poses, enlarged geometry, identical slow/medium/fast strokes, gentle taps, consistent 30/60 Hz motion, slow sub-5mm samples at 60/120 Hz, and routed mouse/touch timing in both views. It retains grounded travel, prop collisions, continuous visibility above the HUD, return detours, carried-sack conservation, pause, reset, and save isolation. `tools/preview_gym_helper_tumble.gd` passed **123 checks** headless and rendered, including threshold boundaries, trampoline boost, ordered flat/fall/get-up phases, bounded reaction duration, scaled support, corner collisions, and outfit/tool restoration. The wider two-view camera previously passed **3,155 rendered Gym checks**, including room-edge visibility in portrait and landscape phone layouts. Rendered hit sequences are under `artifacts/gym_helper_bonk/`, including wall contact/release/fall in both views, and the timing contact sheet is `artifacts/gym_helper_tumble.png`.

## Follow-on design

Piezoelectric chain damage, purchased dry-tool upgrade tiers, variable mixed-material campaign carpets, a specialized crystal grinder, and room-upgrade return rates remain future work. The helper currently breaks crystals with his own hammer. The Mixed and individual practice fixtures establish the release → collection → disposal interaction and its accounting. Second-school purple liquid and the complete soften → scrub → squeegee progression are also separate from this first-school implementation.
