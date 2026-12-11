class_name Lite
extends RefCounted
## Phone / browser build switches. `on` trims graphics so the Compatibility renderer holds 60 fps in a
## browser; `touch` adds the on-screen controls. Try them on desktop with `godot --path . -- --lite --touch`.

static var on: bool = OS.has_feature("web") or OS.has_feature("mobile") \
		or OS.get_cmdline_user_args().has("--lite")
static var touch: bool = DisplayServer.is_touchscreen_available() \
		or OS.get_cmdline_user_args().has("--touch")

## Web canvases run at the device's full pixel density (a phone is ~2500 x 1170), which is what makes
## web builds crawl. The 3D view renders at a fixed height instead and is upscaled; the UI stays sharp.
## LOW / MEDIUM / HIGH: [name, 3D render height in pixels, sun shadow range in m (0 = off), glow].
const QUALITY := [["LOW", 540, 0.0, false], ["MEDIUM", 720, 0.0, true], ["HIGH", 900, 600.0, true]]
## Logical UI height on touch screens, so text and buttons are thumb-sized.
const TOUCH_UI_HEIGHT := 600

## Physics steps one frame may run to catch up. More than this and a slow frame makes the next one
## slower (single-threaded WebAssembly), so the sim slows down briefly instead.
const MAX_PHYSICS_STEPS := 4


static func quality() -> int:
	return clampi(int(GameMode.load_value("lite_quality", 1 if touch else 2)), 0, QUALITY.size() - 1)
