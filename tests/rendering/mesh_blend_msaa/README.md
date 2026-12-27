# Mesh Blend with MSAA

Run the Forward+ regression on a real GPU:

```sh
bin/godot.linuxbsd.editor.x86_64 --display-driver x11 --rendering-method forward_plus --rendering-driver vulkan --audio-driver Dummy --path tests/rendering/mesh_blend_msaa --script res://check.gd -- --out=/tmp/mesh-blend-msaa
```

The scene contains intersecting road/terrain surfaces, an elevated surface and a
silhouette against the background. It deliberately has no GI, SSR, SSAO, material
depth sampling or other consumer that might resolve the main MSAA depth buffer.
It captures a deterministic moving camera with Mesh Blend off and on, for disabled,
2x, 4x and 8x MSAA, and verifies that the blend remains visibly active in every mode.
The unshaded colors also make invalid black pixels distinguishable from shadows.

Before the fix the MSAA cases fail: the mask and blend read unresolved or differently
sampled scene depth instead of the depth attachment that produced the blend metadata.
This regression does not replace visual verification of authored game materials.

Repeat with `--with-ssao` after `--` to exercise the same surfaces while SSAO also
resolves scene depth. `position_check.gd` compiles the actual position helper on a
local GPU device and checks finite reconstruction plus rejection of background,
invalid depth, non-finite positions and a zero homogeneous denominator.

Run `gi_camera_check.gd` with the same GPU arguments (and `--fixed-fps 60`) to
exercise a moving object followed by a camera while HDDAGI scrolls its cascades.
A GPU readback checks the object's explicit blend group at an interior pixel,
with MSAA disabled, 2x, 4x and 8x, then repeats after stopping. Before the camera
UBO fix, 39 of 144 checks fail: the separate visibility pass uses a voxelization
camera on moving MSAA frames. All stationary and non-MSAA checks pass.
