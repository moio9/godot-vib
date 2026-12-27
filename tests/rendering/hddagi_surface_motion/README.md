# Moving HDDAGI screen-probe surfaces

`shader_check.gd` dispatches the actual SVGF shader on a local Vulkan RenderingDevice.
It checks matching history under depth and screen-space motion, starting/stopping,
identity changes, occlusion, uncovered pixels, out-of-screen reprojection, invalid
previous depth, and stationary surfaces. Baseline dispatches disable surface metadata
while corrected dispatches use the opaque prepass identity and previous raster depth.

Run with the editor using Forward+ and `--script res://shader_check.gd`.

`compile_probe.gd` compiles all 19 screen-probe shader variants, including
Stochastic, irradiance cache, Directional Gather, and specular paths.

`ground_check.gd` measures an emissive moving car's contribution on the floor,
separately from the car's own receiving surface. It checks Stochastic screen
radiance on/off, the first frame after movement, clearing the old location,
MSAA, and screen-radiance resource allocation without SVGF or specular effects.
It also isolates indirect sky occlusion with a black dynamic car and no ordinary
shadow maps, requiring the ground shadow to follow movement and clear its old
position. These assertions inspect floor pixels rather than the car itself.
Use `--baseline` to collect measurements without requiring the new behavior.
The historical `screen_probe_directional_screen_radiance` setting now enables
identity/depth-validated endpoint color in both diffuse screen-probe modes.
Opaque screen hits without valid endpoint color block the ray instead of
transmitting sky through an unvoxelized dynamic object.

Use `GeometryInstance3D.GI_MODE_DYNAMIC` for vehicles that should only
contribute through screen tracing. Use `GI_MODE_RIGID` for opaque, rigid
MeshInstance3D parts that also need to occlude HDDAGI light outside the view.
Avoid Static for moving vehicles. The rigid surface cache tracks transforms,
visibility and material changes. It assumes no skinning or blend shape animation.

`rigid_check.gd` runs in Forward+ with screen probes and direct lights off.
The near plane clips a black box above a white floor. The test samples the
floor on both sides before and after the box moves, including the first
frame, continuous motion and removal. Run from this directory with
`godot --rendering-method forward_plus --script res://rigid_check.gd`.
The rigid mesh cache is adapted from [Godot PR #122999, commit 4a8f64a](https://github.com/godotengine/godot/commit/4a8f64a6dd659a5c1093e551c4354c027363bcc4)
for this branch's dense cascades and localized probe history response.

A headless run cannot create the local Vulkan RenderingDevice.

`static_noise_check.gd` measures temporal RGB variance in the actual diffuse GI
buffer at Brake's High Stochastic sampling budget (probe size 4, two candidates,
SVGF High), with TAA and other screen-space effects disabled. This is a temporal
denoiser isolation: screen-radiance transport stays enabled, but the irradiance
cache and its multi-bounce training are disabled in both controls. Cache allocation
and representative selection depend on GPU atomic arrival order; entry/generation
values then seed multi-bounce rays, so equal frame numbers do not make that input
reproducible across processes. Cached transport is covered separately by
`ground_check.gd` and `scene_check.gd`.
The noise test compares normal and reactive
accumulation in separate processes with identical rendered-frame sample sequences,
first on fixed static geometry, then after moving and stopping a Dynamic mesh.
It verifies matching measurement frames, per-receiver noise and screenshots, and
limits additional noise to 15 percent plus 0.05 percent of the mean GI signal.
Pass `--baseline` to record a previous build without enforcing noise comparisons.

`dynamic_sampling_check.gd` dispatches the exact production adaptive-sampling
helpers on a local Vulkan device. It covers near/far receivers, fresh nearby
Dynamic geometry, depth separation, validated/reprojected history, invalid
history, disabled sampling, targets 1–8, perspective and orthographic cameras.
It also requires bit-identical original rays and a separate, count-independent
stream for extra rays. `--scene` runs the installed renderer and reads the actual
candidate counts from the trace debug texture: near car and ground, unaffected
scenery, movement, camera follow, stopping, MSAA, distant cars and actor removal.
Scene GPU timings include the diagnostic montage and are not game benchmarks.
Both modes accept `--out=<directory>` and report `DYNAMIC_SAMPLING_RESULT`.

The renderer emits metadata only in the existing HDDAGI motion-vector depth prepass.
Depth, normal, velocity and metadata resolve from the same MSAA sample. Each viewport
keeps its own previous metadata, cleared on reconfiguration and freed when the screen
probe motion consumers are disabled. Ordinary meshes, including skinned meshes, have
stable geometry IDs independent of render-list order. MultiMesh and particle elements
keep the previous conservative behavior because per-element identities are unavailable.

`scene_check.gd` renders a fast moving car in Stochastic and Directional Gather,
checks live surface IDs and indirect-light buffers, exercises custom paint-like
varyings, MSAA and resize, and saves stationary/moving captures. It can optionally
load authored car geometry with `--car=res://path/to/body.tscn` in an isolated asset
project. The consuming game's native extensions and gameplay are not required.

## Advanced directional probes

The opt-in `rendering/global_illumination/hddagi/advanced_screen_probes`
path adapts [dynamic_gi_6 at 3790227883](https://github.com/maidopi-usagi/godot/tree/3790227883b1bc44947dd79bffbd0e2fd573dddc)
to the local dense cascades. Use full-resolution GI buffers. Select performance
(0), balanced (1) or quality (2) with the HDDAGI `quality` project setting.
Enable `screen_probe_specular_reflections` for full-range GGX. Optional importance
sampling and short-range AO have independent switches. Disable advanced probes
to use the original stochastic sampling, cache and diagnostic views.

The directional path reads the existing two-channel surface attachment.
Bit 31 of a nonzero mesh identity flags a dynamic receiver even while stopped.
The dense voxel mask preserves all 26 directions and its valid-cell flag at
bit 26. Emission guidance uses bit 28. Disocclusion is a separate R8 image.
World reflections use the full probe history while diffuse updates remain
responsive to moving rigid occluders.

Run `compile_directional.gd` to compile the normal and wide shader variants
and the SVGF filters. Run `directional_check.gd` with Forward+ to read the
actual render buffer dimensions at odd viewport sizes, exercise MSAA, change
quality and sampling modes, and switch between pipelines in one viewport.
Use `rigid_check.gd` to test offscreen occlusion independently of screen traces.
Run `rigid_directional_check.gd` to repeat the occlusion test with advanced
probes and diffuse SVGF. The current fine cascade supplies near-ground contact
visibility after temporal filtering. Set `rigid_contact_occlusion` to 0 to
measure the uncorrected filtered diffuse output.
