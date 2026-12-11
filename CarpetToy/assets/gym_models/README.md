# Cleaning gym models

Reusable native props are authored in [`scripts/gym_debris_models.gd`](../../scripts/gym_debris_models.gd). The factory builds each prop mesh once, caches it, and supplies the same resources to every instance. Exercise mud uses the seeded [`gym_mud_field.gd`](../../scripts/gym_mud_field.gd) generator once on reset. Solid props use opaque vertex colors without model imports, external textures, lights, physics bodies, or shadow casters. The separate sack sprites and vacuum cone described below use transparency.

## Factory contract

- `mesh(kind) -> Mesh`: one-surface indexed `ArrayMesh` with baked vertex colors. Kinds: `mud`, `crystal`, `crystal_cracked`, `shard`, `hair`, `hair_loose`, `dirt`, `pile`. The old names `mud_crescent`, `mud_ridge`, `mud_star`, and `mud_ring` remain compatibility aliases for different organic noise seeds; they no longer produce those authored motifs.
- `material(kind) -> StandardMaterial3D`: two shared opaque material groups (crystal and matte). Vertex colors are enabled. Do not change these shared materials per instance.
- `create_tool(kind) -> Node3D`: `brush`, `hammer`, `roller`, `vacuum`, or `grab`. Contains one merged `Model` mesh. Contact is at Y=0 and forward is -Z. The small `vacuum` model remains available for previews; the live player vacuum uses `gym_vacuum_vfx.gd`.
- `create_bin() -> Node3D`: hollow open bin, approximately 0.36 m wide and 0.40 m tall, centered in XZ with its base at Y=0.
- `create_helper() -> Node3D`: orange featureless toy matching the existing avatar's palette and proportions, 0.31 m tall and facing -Z. Direct `Body`, `LeftFoot`, `RightFoot`, `LeftArm`, and `RightArm` mesh children support procedural walking and work poses. Five additional direct meshes, `Brush`, `Hammer`, `Roller`, `Vacuum`, and `Grab`, are pooled once and selected by visibility. The vacuum backpack and hose belong to the vacuum tool; the body has no permanent cleaning equipment. There is no skeletal animation or ragdoll overhead.

The five helper body parts also contain pooled, fitted garment meshes for fourteen outfits: four everyday looks, five adventure looks, and Phoenix, Storm, Void, Verdant and Astral legendary looks. `set_outfit(id)` selects an outfit without rebuilding geometry or affecting the cleaning tool. Clothing and gear follow each existing body-part transform; the ten direct body/tool nodes remain intact. Legendary effects use three fixed MultiMesh batches beneath `Body`, advanced by `animate_work` and frozen with the helper's work clock. The geometry table below describes the original body and tools, excluding these optional clothes and effects. See [outfit models and budgets](../character/outfits/README.md).

Place roots at the carpet surface height. Debris geometry begins at or just above Y=0. Crystal clusters are 0.30 m across / 0.325 m tall; damaged clusters splay apart up to 0.37 m across. The static mud prop is about 0.34 m across / 0.065 m tall; exercise patches have native dimensions determined by coverage and seed. Hair is roughly 0.33 m across / 0.07 m tall, with the loosened version lifting to 0.10 m. Dirt clods are 0.13 m across; collected piles are 0.35 m across / 0.14 m tall. Tools span roughly 0.30-0.44 m.

The old `pile` mesh is retained for reuse; current collection displays painted sacks.

## Seeded mud coverage

`MudField.generate(seed_value, coverage, count = 18, bounds = Rect2(-0.90, -1.42, 1.8, 2.84))` builds the actual filled mud geometry. Coverage is clamped to 0.08–0.82 and measures the union of mud footprints divided by the supplied bounds area. The default bounds cover the interior of the 2 × 3 m carpet, leaving a clean edge margin. The pure mud exercise requests 18 logical patches; the mixed exercise requests eight.

A seeded, coherent 2D FastNoiseLite field modulates each patch's density boundary, orientation, height, and brown shading. Best-candidate site placement avoids a repeated grid. Spatial cells bound each patch without overlap. Density is made monotonic along 32 contour rays so thresholding produces one filled blob with no holes or disconnected crumbs. Two contour smoothing passes round the shoulders, and a minimum footprint scales with coverage to keep sparse patches readable. A bounded threshold search calibrates the measured polygon area to the requested coverage. The contours, noise samples, and meshes are generated only on reset.

The returned dictionary contains `patches`, `requested_coverage`, `actual_coverage`, `occupied_area`, `bounds`, `seed`, `threshold`, and `triangle_count`. Each patch supplies:

- `position`: its parent-local origin, with Y=0. Add the carpet surface height when placing it.
- `mesh`: a native-scale, one-surface ArrayMesh. Assign directly; do not rotate it or refit it to the old fixed mud dimensions.
- `dimensions`, `area`, `footprint_bounds`, and `max_radius`: measurement metadata.
- `footprint`: a filled local XZ polygon with 32 vertices.
- `work_points`: eight distinct interior local Vector3 positions, relative to `position`; `work_radius` is 0.16 m.

The controller converts those work points to world contact positions and owns eight independently cleaned work zones. Its opaque zone shader removes completed regions while retaining the same mesh resource during play. Brushing uses the footprint and local work points, so touching a distant edge does not erase the whole patch at once. Generation retains no growing mesh cache; old exercise resources are released when the controller replaces them.

## Geometry budgets

| Mesh | Triangles | Surfaces |
| --- | ---: | ---: |
| Mud patch / static mud alias | 288 | 1 |
| Pure mud field, 18 patches | 5,184 | 18 |
| Mixed mud field, eight patches | 2,304 | 8 |
| Crystal | 100 | 1 |
| Cracked crystal | 200 | 1 |
| Shard | 20 | 1 |
| Hair / loose hair | 1,008 each | 1 |
| Dirt | 35 | 1 |
| Pile | 120 | 1 |
| Brush | 454 | 1 |
| Hammer | 128 | 1 |
| Roller | 144 | 1 |
| Vacuum | 124 | 1 |
| Grab glove | 272 | 1 |
| Open bin | 160 | 1 |
| Helper body / feet / arms | 520 | 5 |
| Helper with brush | 974 | 6 |
| Helper with hammer | 648 | 6 |
| Helper with roller | 664 | 6 |
| Helper with vacuum | 760 | 6 |
| Helper with gathering gloves | 832 | 6 |
| Helper: all pooled parts, including hidden tools | 1,798 | 10 |

Hair is ten opaque curved strands merged into one mesh. Four-sided tapered tubes retain loops, crossings, and wisps from the game camera; no spherical particles or alpha cards are used. Crystal destruction switches to a separated-spire mesh, then reuses the tiny shard mesh. Physics and fragment lifetime limits belong to the cleaning simulation.

## Autonomous helper presentation

[`gym_helper_visual.gd`](../../scripts/gym_helper_visual.gd) is attached by `create_helper()`. The controller owns navigation, work, inventory, damage, and rewards. The visual node has no automatic frame or physics tick; the controller calls these methods:

- `set_work_tool(kind)`: accepts `brush`, `hammer`, `roller`, `vacuum`, `grab`, or an empty string. It changes the selected cached tool.
- `animate_work(state, delta)`: supports `idle`, `walking`, `brushing`, `hammering`, `rolling`, `vacuuming`, `gathering`, `bagging`, `carrying`, `depositing`, `waiting`, and `done`. It updates existing transforms only. Walking keeps the selected tool visible; carrying and depositing use the two gathering gloves. Idle, waiting, and done hide work tools.
- `play_strike()`: call when a real helper hammer hit applies damage and sound. It puts the head at impact, then recovers to a raised ready pose over 0.30 seconds. There are no independent timed hammer swings between hits.
- `visual_state()`: inspection data for the selected/visible tool, work state, state age, and strike age.

The helper's hands lift for carrying, the feet swing around hip pivots, and completion has one short cheer that settles into a still pose. All ten mesh nodes are created before an action begins; their mesh resources are shared across helper instances. Tool changes never allocate replacement geometry. The helper's painted sack is supplied by the controller, at scale 0.40 and local attachment `(0, 0.17, -0.14)` in the validated action sheet. Its capacities are 24 dirt clods, 12 crystal shards, or five hair tufts; these are controller limits, not geometry settings.

## Side vacuum and wind

[`gym_vacuum_vfx.gd`](../../scripts/gym_vacuum_vfx.gd) contains the large flared intake, real dark throat, teal chute, cream accordion ribs, fixed sack outlet, faint transparent suction cone, and rotating wind streaks. The six permanent visual nodes comprise three MultiMesh batches plus the mouth, outlet, and cone. The batches reserve 18 tube segments, 23 ribs, and 36 wind segments. It changes transforms and shader uniforms without constructing mesh surfaces each frame.

The controller calls `set_target(Vector3)`, `set_running(bool)`, `set_active(bool)`, and `tick(delta)`; the effect does not tick itself. Positions are local to the parent controller. `get_intake_position()` supplies the actual particle destination, offset `(0.24, 0.23, -0.02)` from contact. `get_outlet_position()` returns `(1.2, 0.13, 0.6)`. Stopping contact hides the entire effect; deactivation freezes its clock without freeing geometry. The tube extends right beyond the playable view.

## Painted sack art

Six separate transparent PNG source assets were produced with the built-in ImageGen tool. [`generation.json`](../ui/gym_sacks/generation.json) records the generation date, complete base prompt, five variation prompts, original output filenames, and transparency setting. The images were created as a consistent family of cloth sacks suspended from a top knot, readable at small screen sizes.

| Contents | Light fill source | Full source |
| --- | --- | --- |
| Dirt | [`dirt_small.png`](../ui/gym_sacks/dirt_small.png) | [`dirt_full.png`](../ui/gym_sacks/dirt_full.png) |
| Crystals | [`crystals_small.png`](../ui/gym_sacks/crystals_small.png) | [`crystals_full.png`](../ui/gym_sacks/crystals_full.png) |
| Hair | [`hair_small.png`](../ui/gym_sacks/hair_small.png) | [`hair_full.png`](../ui/gym_sacks/hair_full.png) |

The source PNGs retain their original resolution. Each checked-in `.png.import` sets `process/size_limit=512`, `mipmaps/generate=true`, and alpha-border fixing. [`gym_sack_visual.gd`](../../scripts/gym_sack_visual.gd) caches at most six imported textures, uses mipmapped linear filtering, and renders one unshaded camera-facing Sprite3D per active sack without shadows.

`set_contents(kind, count, capacity)` resolves dirt/crystal/hair artwork and switches to the full variant at 55% capacity. Scale grows from 0.68 to 1.20 using the square root of fill. `animate_carried(delta, velocity)` applies knot-pivot sway, filling bounce, and a subtle hair-sack motion; it does not change contents or rewards. The controller owns sack states and capacity: 24-fine dirt batches eject into 96-capacity player sacks, compatible sacks merge, player crystal sacks hold 48 shards, and player hair sacks hold 15 tufts. The helper carries smaller sacks of 24 dirt, 12 shards, or five tufts. The visual pool is bounded at 24 sacks.

## Interaction sound assets

The Gym's 23 original offline-generated WAV assets live in [`assets/audio/gym`](../audio/gym), with generation code in [`tools/build_gym_audio.py`](../../../tools/build_gym_audio.py). They are mono 44.1 kHz PCM16, with five four-second contact loops and 18 discrete cues. The builder writes the audition timeline and peak/DC/seam metadata under `build/gym-audio/`.

[`gym_interaction_audio.gd`](../../scripts/gym_interaction_audio.gd) reuses five loop voices and eight event voices, throttles repeated events, preserves higher-priority cues, and caps aggregate linear gain at 1.30. Focus, pause, effects preference, and context gating stop stale audio. Audio generation and playback are separate from the model/sack factories.

## Inspect and render

From the repository root, run the pinned wrapper with the isolated save flag:

```powershell
$gymModelArgs = @('--headless', '--path', './CarpetToy',
    '--script', '../tools/preview_gym_debris_models.gd', '--', '--shop-test')
& '.\tools\run_godot.ps1' @gymModelArgs
```

This checks the original model set's cache identity, one-surface geometry, ground placement, helper animation node names, and prints mesh counts. Run without `--headless` to render a contact sheet to `artifacts/gym_models_preview.png` and exit automatically. Supply an absolute `--log-file` inside the workspace when the default user-data directory is unavailable. Preserve the argument array: PowerShell can consume a bare `--` before the wrapper sees it.

For the helper's tool and animation contract, use the same command with `--script '../tools/preview_gym_helper_actions.gd'`. This checks resource reuse, bounded child count through 500 action changes, work/quiet/carry tool visibility, settled completion, and event-driven hammer impacts. Without `--headless`, it renders `artifacts/gym_helper_actions.png` and exits automatically.

For seeded coverage, use `--script '../tools/preview_gym_mud_field.gd'`. It checks deterministic seeds, requested versus measured area, eight interior work points, bounds, non-overlapping filled polygons, and fixed triangle counts for eight and 18 patches. Without `--headless`, it renders a contact sheet comparing 18%, 38%, and 68% coverage plus a different seed.

The [model contact sheet](../../../artifacts/gym_models_preview.png), [helper action sheet](../../../artifacts/gym_helper_actions.png), and [organic mud coverage sheet](../../../artifacts/gym_mud_field.png) show the current model family. The older [vacuum preview](../../../artifacts/gym_vacuum_preview.png) remains a reference for the side tube only. For integrated sack, reward, input, audio, and save-isolation validation, use the commands in [Debris_Gym.md](../../../design/Debris_Gym.md#validation). Fixed geometry and texture limits are implementation bounds; phone frame rate, thermal behavior, audio mixing, and transparency cost still require Android device profiling.
