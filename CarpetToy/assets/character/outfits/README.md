# Character outfits

These are native, opaque 3D garments fitted to both the original avatar and the smaller Gym helper. The everyday IDs are `teacher`, `cleaner`, `gardener`, and `casual`; the adventure IDs are `astronaut`, `aviator`, `diver`, `ranger`, and `racer`; the legendary IDs are `phoenix`, `storm`, `void`, `verdant`, and `astral`. `none` hides all clothing and effects and retains the original body. All fifteen choices are free cosmetics in **You → Clothes** and the Gym's local **Clothes** picker. Body color, hats, work tools, animations, and the companion skeleton remain independent.

| Outfit | Modeled details | Static / skinned triangles | Helper triangles |
| --- | --- | ---: | ---: |
| Teacher | Burgundy cardigan, cream collar and shirt insert, tie, buttons, navy trousers, brown shoes | 3,072 | 788 |
| Cleaner | Teal overalls with raised bib, straps, buttons and pocket; cream tee | 2,568 | 748 |
| Gardener | Sage apron, straps and pocket; mustard shirt, dark trousers and boots | 2,600 | 772 |
| Casual | Blue hoodie with raised hood, drawstrings and pocket; charcoal trousers, sneakers | 3,056 | 708 |
| Astronaut | Ivory pressure suit, orange bands, ribbed collar, chest controls, knee pads, vented life-support pack | 3,688 | 1,148 |
| Aviator | Brown flight jacket, shearling collar and cuffs, rust scarf, harness buckles, olive trousers | 3,230 | 770 |
| Diver | Teal and navy suit, brass neck seal, gauge, hoses, twin air tanks and retaining straps | 3,544 | 1,012 |
| Ranger | Forest vest, kerchief, chest pockets, belt pouches, strapped bedroll and boots | 3,200 | 828 |
| Racer | Red and charcoal suit, modeled 07 patch, stripes, fitted elbow pads, knee pads, segmented back protector | 3,452 | 906 |
| Phoenix Sovereign | Crimson and gold armor, layered flame-feather wings, faceted chest core, split tail feathers | 3,756 | 1,264 |
| Stormforged Knight | Steel pauldrons and breastplate, turquoise lightning inlays, lightning crest and armored boots | 3,404 | 912 |
| Void Oracle | Plum mantle, layered spires and collar, faceted violet core, split robe panels | 3,652 | 1,160 |
| Verdant Colossus | Bark breastplate, asymmetric branching shoulders, modeled leaves, vine panels and jade core | 3,680 | 1,196 |
| Astral Navigator | Midnight and ivory coat, brass armillary rings, star details and blue core | 4,012 | 1,432 |

Counts cover the active clothes only, excluding the separately bounded effects below. The original avatar body adds 2,992 triangles; the five helper body parts add 520. Each avatar outfit uses one opaque material surface. Each helper outfit uses five surfaces, one per independently moving body part. The clothing material uses vertex colors, with no clothing textures, transparency, shadow casting, cloth physics, or per-frame mesh construction.

Accessories use chamfered blocks, low-sided tubes, faceted feathers and capped rings merged into those same surfaces. Rigid pieces inherit a nearby body skin anchor; limb pieces attach to the matching moving limb. Racer elbow pads use fitted sleeve geometry and interpolated skin weights to avoid sleeve intersections during bent-arm poses. Collars leave the head open so existing hats can still be worn. Legendary is a visual collection label; these outfits change appearance only and do not add cleaning power, progression gates or prices.

## Legendary effects

[`avatar_outfit_effects.gd`](../../../scripts/avatar_outfit_effects.gd) gives Phoenix curling embers, Storm traveling electric arcs, Void orbiting shards and glyphs, Verdant drifting leaves, and Astral orbiting stars and blue arcs. Each actor owns three permanent MultiMesh nodes with capacity for twelve motes, sixteen arc segments and four glyphs. Presets use 12–28 visible instances and one to three draws. Meshes and the opaque unshaded material are shared; there are no lights, transparent particle layers, physics bodies or frame-by-frame mesh allocations. Helper effects have thicker strokes for visibility at their smaller scale.

The effect node never processes itself. `configure(units, helper)` sets its scale, `set_outfit(id)` selects a preset, `advance(delta)` updates pooled transforms, and `set_motion_enabled(enabled)` freezes or resumes its phase. `envelope_aabb()` returns unscaled local bounds. Preview frames and paid companion effects advance at 30 Hz; the Gym advances through its existing work clock. Closing, pausing or losing focus stops the owning clock, and the wardrobe's Motion switch also freezes effects. Mundane outfits hide all three batches.

Static effects inherit the avatar body transform; skinned effects attach to the spine with its inverse rest transform. The helper mount is below `Body`, preserving its ten direct body/tool children. The wardrobe measures both garment bounds and the full effects envelope once, so selection and effect motion do not cause camera zoom jumps. `debug_pose`, `debug_color` and `transform_signature` expose fixed CPU mirrors for the headless renderer; the dedicated validator also compares them with actual GPU MultiMesh transforms under Compatibility.

## Attachment contracts

[`avatar_outfit_models.gd`](../../../scripts/avatar_outfit_models.gd) creates `ArrayMesh` resources from body topology. Horizontal garment boundaries are clipped before face coloring, so hems stay clean. Raised panels use front-surface barycentric projection and interpolated, normalized skin weights. A temporary XY triangle grid bounds projection work during construction; it is not retained by the mesh. Helpers average coincident displacement normals to keep faceted seams closed while preserving their flat shading.

`mesh_for(source, outfit, profile, units, part, offset)` accepts the authored `static`, `rig`, and `helper` profiles. The mesh cache is bounded to 128 resources and keyed by profile, outfit, scale and body part, never by actor instance ID. The fourteen outfits use 112 resources when static, unscaled rig, scaled companion rig and five helper parts are all warm. Actors with matching profiles share meshes. This API assumes the repository's current body topology; new body shapes need a new profile/cache key and fitting pass.

[`avatar_wardrobe.gd`](../../../scripts/avatar_wardrobe.gd) is a per-actor `RefCounted` presentation object:

- `setup_avatar(avatar, units = 1.0)` creates fourteen sibling `Outfit_<id>` mesh nodes beside the body. Static previews use `units = 1`; level companions attach after `_bake_runtime_scale()` and pass `model_scale`. Garments copy the body's transform, skin, and skeleton path. Attach before creating hats.
- `setup_helper(helper)` creates fourteen garment children beneath each of `Body`, `LeftFoot`, `RightFoot`, `LeftArm`, and `RightArm`. The helper keeps its ten original direct mesh children: five body parts and five interchangeable tools. Clothing follows each part's existing work animation.
- `set_outfit(id)` selects existing nodes by visibility; unknown IDs select `none`. Selection allocates no new meshes or nodes.
- `advance_effects(delta)`, `set_effects_motion(enabled)` and `effects_bounds()` expose the effects' manual clock and actor-space envelope.
- `debug_stats()` returns `outfit_id`, `pooled_meshes`, `visible_meshes`, `visible_triangles`, `cache` (`meshes`, `limit`) and a separate `effects` dictionary. Avatar actors pool fourteen clothing nodes and show zero or one; helpers pool seventy and show zero or five.

`avatar_preview.gd` and `level_companion.gd` expose their `wardrobe` object and apply `appearance.outfit_id`. The Gym helper exposes `set_outfit(id)`, `outfit_id`, and `visual_state().wardrobe`; `create_helper()` initializes its fixed wardrobe pool. The unscaled avatar is approximately 2.16 m tall, and the helper is approximately 0.31 m.

## Rebuild previews and import

Geometry is generated by the model script on first attachment and shared thereafter. [`preview_avatar_outfits.gd`](../../../../tools/preview_avatar_outfits.gd) renders the real models, saves the [contact sheet](../../../../artifacts/avatar_outfits.png), and writes five 512 × 512 studio thumbnails to [`../thumbnails`](../thumbnails). Adding `--outfit-poses` renders the [seated, dusting and climbing sheet](../../../../artifacts/avatar_outfit_poses.png) instead. The normal sheet also checks the running rig and the working helper.

Add `--adventure-outfits` for the five adventure outfits and their thumbnails, with outputs named `avatar_adventure_outfits.png` and `avatar_adventure_outfits_poses.png`. Add `--mythic-outfits` for the legendary collection and outputs named `avatar_mythic_outfits.png` and `avatar_mythic_outfits_poses.png`. Use `--outfit-rear-views` to inspect the static rear, running three-quarter rear and helper rear views, including wings and rings. `--outfit-effects-loop` renders ninety frames into `build/mythic-effect-frames/`; the resulting [effect reel](../../../../artifacts/avatar_mythic_effects.gif) shows the real engine effects.

Run from the repository root with the pinned Godot 4.7.2 stable Mono wrapper. PowerShell arrays and splatting preserve the literal `-- --shop-test` separator; do not pass the whole argument list as one quoted string. Both data directories stay inside the repository for these checks.

```powershell
$env:APPDATA = Join-Path (Get-Location) 'build/wardrobe/appdata'
$env:LOCALAPPDATA = Join-Path (Get-Location) 'build/wardrobe/localappdata'
New-Item -ItemType Directory -Force -Path $env:APPDATA, $env:LOCALAPPDATA | Out-Null
$outfitArgs = @('--path', './CarpetToy', '--script', '../tools/preview_avatar_outfits.gd', '--', '--shop-test')
& '.\tools\run_godot.ps1' @outfitArgs
$poseArgs = $outfitArgs + @('--outfit-poses')
& '.\tools\run_godot.ps1' @poseArgs
$importArgs = @('--headless', '--path', './CarpetToy', '--editor', '--import', '--quit', '--', '--shop-test')
& '.\tools\run_godot.ps1' @importArgs
```

The previews have been rendered with Compatibility on desktop and inspected in standing, running, working, seated, dusting, and climbing poses. The budgets are bounded; Android frame time, startup cost, and memory still require profiling on a target phone.

Validation uses `tools/validate_helper_outfits.gd` with `-- --shop-test`; append `--outfit-models-only` for the geometry/pose checks. It checks valid skin weights, distinct meshes independent of color, triangle budgets, 112 shared cached resources, unchanged resources across repeated switches and autonomous Mixed completion in every outfit. `validate_avatar_outfit_effects.gd` passed 47 headless checks and 52 rendered Compatibility checks covering moving transforms, opaque instance colors, freeze/resume, effect bounds and stable resource identities. The appearance and UI suites cover persistence, touch selection, scrolling, framing, pause and reduced motion.

The fourteen-outfit run passed 768 helper/model/effect checks and 196 appearance-state checks. Every dressed helper completed Mixed with 217 deposited pieces, 607 practice coins and all five tools. The fifteen-choice rendered wardrobe passed 11,811 checks, including 320 × 568 and 568 × 320 touch scrolling, eight preview rotations and ten viewport sizes. The paid-companion suite passed 123 checks, including visible parked effects during hose/squeegee use, unchanged physics/pose and focus/menu/pause freezes. With Astral and its live effects selected, the desktop preview measured 29.986 fps against its 30 fps update target. These are desktop results, not a phone performance measurement.
