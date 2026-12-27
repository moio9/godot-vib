extends "res://rigid_check.gd"

# Repeat the occluder test with the denoiser active. Only the road is visible,
# so a moving contact cannot be recovered from screen-space depth or motion.
func use_directional_probes() -> bool:
	const PREFIX := "rendering/global_illumination/hddagi/"
	ProjectSettings.set_setting(PREFIX + "advanced_screen_probes", true)
	ProjectSettings.set_setting(PREFIX + "quality", 2)
	ProjectSettings.set_setting(PREFIX + "screen_probe_denoiser", 1)
	ProjectSettings.set_setting(PREFIX + "rigid_contact_occlusion", 1.0)
	return true
