class_name TouchControls
extends Control
## Phone controls. A floating stick appears wherever the left thumb lands (up = nose down, sideways = roll);
## the throttle lever runs down the right edge; weapon and system buttons sit by the right thumb; dragging
## anywhere else on the right half looks around. Buttons send the same input actions as the keyboard.
##
## Optional TILT steering: the phone's tilt, measured from how it was held when tilt started (or
## CALIBRATE was tapped), flies the aircraft instead of the stick. Touching the stick overrides tilt.

const STICK_RADIUS := 0.17 # of the screen height
const TILT_FULL := 25.0 # degrees of phone tilt for full stick
const TILT_DEAD := 2.5
const LOOK_SENSITIVITY := 0.006 # radians per UI unit dragged

var session: Session
var tilt_enabled := false
var stick := Vector2.ZERO # x roll right, y nose down
var tilt := Vector2.ZERO

var _touches := {} # touch index -> {kind, origin, pos, action}
var _js: JavaScriptObject
var _neutral := Vector2.INF # (roll, pitch) phone angles when calibrated
var _font: Font = ThemeDB.fallback_font
var _box := StyleBoxFlat.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.set_corner_radius_all(10)
	_box.set_border_width_all(2)
	set_tilt(bool(GameMode.load_value("touch_tilt", false)))


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		release_all()


func _player() -> Aircraft:
	if session == null or not is_instance_valid(session) or session.player == null or not is_instance_valid(session.player):
		return null
	return session.player


func release_all() -> void:
	for t: Dictionary in _touches.values():
		if (t.kind == "hold" or t.kind == "button") and t.action != "_calibrate":
			_send(t.action, false)
	_touches.clear()
	stick = Vector2.ZERO
	_apply_axes()
	queue_redraw()


func set_tilt(on: bool) -> void:
	tilt_enabled = on
	tilt = Vector2.ZERO
	_neutral = Vector2.INF
	GameMode.save_value("touch_tilt", on)
	if on and OS.has_feature("web"):
		# iOS only grants motion data from a tap; the page asks on the next one.
		JavaScriptBridge.eval("window.skyTilt && (window.skyTilt.want = true)", true)
	queue_redraw()


# ------------------------------------------------------------------ layout

func _radius() -> float:
	return size.y * STICK_RADIUS


func _lever_rect() -> Rect2:
	var w := size.y * 0.11
	return Rect2(size.x - w - size.y * 0.03, size.y * 0.24, w, size.y * 0.62)


## [rect, label, action, hold]. Actions starting with "_" are handled here.
func _buttons() -> Array:
	var out := []
	var u := size.y * 0.1 # button height
	var gap := u * 0.22
	var lever := _lever_rect()
	# System row along the top right.
	var row := [["MENU", "pause"], ["CAM", "camera"], ["GEAR", "gear"], ["FLAPS", "flaps"], ["RESET", "restart"]]
	var w := u * 1.45
	var x := size.x - gap - (w + gap) * row.size() + gap
	for b in row:
		out.append([Rect2(x, gap, w, u * 0.8), b[0], b[1], false])
		x += w + gap
	var ac := _player()
	var right := lever.position.x - gap * 2.0
	if ac != null and ac.type_id == "f16":
		var g := u * 1.75
		out.append([Rect2(right - g, size.y - g - gap * 2.0, g, g), "GUN", "fire_gun", true])
		out.append([Rect2(right - g - gap - u * 1.3, size.y - u - gap * 2.0, u * 1.3, u), "MSL", "fire_missile", false])
		out.append([Rect2(right - g - gap - u * 1.3, size.y - u * 2.0 - gap * 3.0, u * 1.3, u), "FLARE", "flares", false])
		out.append([Rect2(right - g + (g - u * 1.3), size.y - g - u - gap * 3.0, u * 1.3, u), "TARGET", "cycle_target", false])
	# Rudder and brakes along the bottom middle, out of the thumbs' way.
	var bw := u * 1.25
	var cx := size.x * 0.42
	out.append([Rect2(cx - bw * 1.5 - gap, size.y - u - gap, bw, u), "< RUD", "yaw_left", true])
	out.append([Rect2(cx - bw * 0.5, size.y - u - gap, bw, u), "BRAKE", "brake", true])
	out.append([Rect2(cx + bw * 0.5 + gap, size.y - u - gap, bw, u), "RUD >", "yaw_right", true])
	if tilt_enabled:
		out.append([Rect2(gap, gap, u * 2.4, u * 0.8), "CALIBRATE" if _neutral != Vector2.INF else "TAP TO ALLOW TILT", "_calibrate", false])
	return out


# ------------------------------------------------------------------ input

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			_press(e.index, e.position)
		else:
			_release(e.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var e := event as InputEventScreenDrag
		if _touches.has(e.index):
			var t: Dictionary = _touches[e.index]
			if t.kind == "look" and CameraRig.instance != null:
				CameraRig.instance.look(e.relative * LOOK_SENSITIVITY)
			t.pos = e.position
			_update_touch(t)
		get_viewport().set_input_as_handled()


func _press(index: int, pos: Vector2) -> void:
	for b: Array in _buttons():
		if (b[0] as Rect2).grow(size.y * 0.015).has_point(pos):
			var action: String = b[2]
			if action == "_calibrate":
				_neutral = Vector2.INF
			else:
				_send(action, true)
			_touches[index] = {"kind": "hold" if b[3] else "button", "action": action}
			queue_redraw()
			return
	if _lever_rect().grow(size.y * 0.04).has_point(pos):
		_touches[index] = {"kind": "lever", "pos": pos}
		_update_touch(_touches[index])
		return
	var kind := "stick" if pos.x < size.x * 0.5 else "look"
	for t: Dictionary in _touches.values():
		if t.kind == kind:
			return # one thumb per stick
	_touches[index] = {"kind": kind, "origin": pos, "pos": pos}
	_update_touch(_touches[index])


func _release(index: int) -> void:
	if not _touches.has(index):
		return
	var t: Dictionary = _touches[index]
	_touches.erase(index)
	if t.kind == "hold" or t.kind == "button" and t.action != "_calibrate":
		_send(t.action, false)
	if t.kind == "stick":
		stick = Vector2.ZERO
		_apply_axes()
	queue_redraw()


func _update_touch(t: Dictionary) -> void:
	match String(t.kind):
		"stick":
			var v: Vector2 = ((t.pos as Vector2) - (t.origin as Vector2)) / _radius()
			v = v.limit_length(1.0)
			stick = Vector2(v.x, -v.y)
			_apply_axes()
		"lever":
			var ac := _player()
			if ac != null:
				var r := _lever_rect()
				var f := clampf((r.end.y - (t.pos as Vector2).y) / r.size.y, 0.0, 1.0)
				ac.throttle = f * (1.1 if ac.spec.has_afterburner else 1.0)
	queue_redraw()


## Held buttons go through Input.action_press so polling sees them; taps become action events so
## _unhandled_input handlers (gear, missile, menu) fire as they do for keys.
func _send(action: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	Input.parse_input_event(ev)


## Stick or tilt into the pitch/roll actions; strengths under 0.99 pass straight through the
## player controller like an analogue stick.
func _apply_axes() -> void:
	var v := stick
	if v == Vector2.ZERO and tilt_enabled:
		v = tilt
	# Gentle expo: fine control near centre, full throw at the rim.
	v = Vector2(signf(v.x) * pow(absf(v.x), 1.4), signf(v.y) * pow(absf(v.y), 1.4))
	_axis("roll_right", "roll_left", v.x)
	_axis("pitch_down", "pitch_up", v.y)


func _axis(pos_action: String, neg_action: String, value: float) -> void:
	if value > 0.02:
		Input.action_press(pos_action, value)
		Input.action_release(neg_action)
	elif value < -0.02:
		Input.action_press(neg_action, -value)
		Input.action_release(pos_action)
	else:
		Input.action_release(pos_action)
		Input.action_release(neg_action)


func _process(delta: float) -> void:
	if tilt_enabled:
		_update_tilt(delta)
		_apply_axes()
	queue_redraw()


# ------------------------------------------------------------------ tilt

## Phone attitude from the browser's gravity vector in screen axes: roll is how far the right edge has
## dropped, pitch how far the top edge has tipped away. INF when no sensor data has arrived.
func _phone_angles() -> Vector2:
	if not OS.has_feature("web"):
		return Vector2.INF
	if _js == null:
		_js = JavaScriptBridge.get_interface("skyTilt")
		if _js == null:
			return Vector2.INF
	if not bool(_js.ok):
		return Vector2.INF
	var a := deg_to_rad(float(_js.angle))
	var x := float(_js.x)
	var y := float(_js.y)
	var z := float(_js.z)
	var u := Vector3(x * cos(a) - y * sin(a), x * sin(a) + y * cos(a), z)
	if u.length_squared() < 1.0:
		return Vector2.INF
	# iOS and Android report gravity with opposite signs; angles are relative to the calibrated pose.
	if u.dot(Vector3(0, 1, 1)) < 0.0:
		u = -u
	u = u.normalized()
	return Vector2(rad_to_deg(asin(-u.x)), rad_to_deg(atan2(u.z, u.y)))


func _update_tilt(delta: float) -> void:
	var ang := _phone_angles()
	if ang == Vector2.INF:
		tilt = Vector2.ZERO
		return
	if _neutral == Vector2.INF:
		_neutral = ang
	var rel := Vector2(wrapf(ang.x - _neutral.x, -180.0, 180.0), wrapf(ang.y - _neutral.y, -180.0, 180.0))
	var target := Vector2(_tilt_axis(rel.x), _tilt_axis(rel.y))
	tilt = tilt.lerp(target, 1.0 - exp(-delta / 0.05))


func _tilt_axis(deg: float) -> float:
	var m := maxf(absf(deg) - TILT_DEAD, 0.0) / (TILT_FULL - TILT_DEAD)
	return signf(deg) * minf(m, 1.0)


# ------------------------------------------------------------------ drawing

func _held(action: String) -> bool:
	for t: Dictionary in _touches.values():
		if t.get("action", "") == action:
			return true
	return false


func _draw() -> void:
	var r := _radius()
	var stick_touched := false
	for t: Dictionary in _touches.values():
		if t.kind == "stick":
			stick_touched = true
			var o: Vector2 = t.origin
			draw_circle(o, r, Color(1, 1, 1, 0.08))
			draw_arc(o, r, 0, TAU, 48, Color(1, 1, 1, 0.4), 2.0, true)
			draw_circle(o + ((t.pos as Vector2) - o).limit_length(r), r * 0.36, Color(1, 1, 1, 0.5))
	var fs := int(size.y * 0.03)
	if not stick_touched:
		var hint := "TILT TO FLY  (THUMB HERE OVERRIDES)" if tilt_enabled else "LEFT THUMB: FLY"
		draw_string(_font, Vector2(size.x * 0.04, size.y * 0.62), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.35))

	# Throttle lever.
	var lr := _lever_rect()
	var ac := _player()
	var thr := 0.0
	var cap := 1.0
	if ac != null:
		cap = 1.1 if ac.spec.has_afterburner else 1.0
		thr = ac.throttle / cap
	_box.bg_color = Color(0, 0, 0, 0.35)
	_box.border_color = Color(1, 1, 1, 0.35)
	draw_style_box(_box, lr)
	var fill := Rect2(lr.position.x, lr.end.y - lr.size.y * thr, lr.size.x, lr.size.y * thr)
	var ab := ac != null and ac.throttle > 1.0
	draw_rect(fill.grow(-4.0), Color(1.0, 0.5, 0.15, 0.55) if ab else Color(0.35, 1.0, 0.5, 0.35))
	if cap > 1.0:
		var y := lr.end.y - lr.size.y / cap
		draw_line(Vector2(lr.position.x, y), Vector2(lr.end.x, y), Color(1, 0.6, 0.2, 0.8), 2.0)
	var knob_y := lr.end.y - lr.size.y * thr
	draw_rect(Rect2(lr.position.x - 6, knob_y - 6, lr.size.x + 12, 12), Color(1, 1, 1, 0.85))
	draw_string(_font, Vector2(lr.position.x - lr.size.x * 0.5, lr.position.y - fs * 0.5), "THR %d%%" % int(round(thr * cap * 100.0)),
		HORIZONTAL_ALIGNMENT_CENTER, lr.size.x * 2.0, fs, Color(1, 1, 1, 0.85))

	for b: Array in _buttons():
		var rect: Rect2 = b[0]
		var held := _held(b[2])
		_box.bg_color = Color(1.0, 0.58, 0.16, 0.6) if held else Color(0, 0, 0, 0.38)
		_box.border_color = Color(1, 1, 1, 0.4)
		draw_style_box(_box, rect)
		draw_string(_font, rect.position + Vector2(0, rect.size.y * 0.5 + fs * 0.36), b[1],
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, Color(1, 1, 1, 0.92))
