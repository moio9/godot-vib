# Standard contact shadows migration

Run on a Vulkan desktop with `--path tests/rendering/contact_shadows_migration --script res://check.gd`.
The test checks real SSCS GPU output with MSAA disabled, 2x and 4x, confirms that
legacy Environment toggles no longer allocate or multiply another shadow pass,
and loads an old serialized Environment resource. Legacy properties remain
script-compatible and hidden from the Inspector. The old SSS debug enum displays
the first standard contact-shadow layer and is labeled Contact Shadows in the UI.
