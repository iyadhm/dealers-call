extends Node3D
## First-person seat camera with look mode, clamped yaw/pitch, optional table
## lean, and scripted camera pans (used for the top-down showdown view).
##
## Attach this script to a Node3D positioned by the match controller before it
## enters the tree. Escape toggles look mode; holding right mouse while looking
## leans forward over the table.

signal look_mode_changed(looking: bool)

const SEAT_CAMERA_NAME: StringName = &"SeatCamera"
const SEAT_CAMERA_FOV: float = 68.0
const SEAT_CAMERA_NEAR: float = 0.05
const SEAT_CAMERA_FAR: float = 80.0
const LEAN_RESPONSE: float = 8.0
const LEAN_DISTANCE: float = 0.5
const LEAN_DROP: float = 0.10
const LEAN_ZERO_SNAP: float = 0.0001
## Subtle camera turn toward the bot who is acting (off with reduced motion).
const GLANCE_RESPONSE: float = 3.2
const GLANCE_MAX_DEG: float = 16.0

var camera: Camera3D
var look_sensitivity: float = 0.0025
var invert_y: bool = false
var reduced_motion: bool = false
var lean_enabled: bool = true
var initial_pitch_deg: float = 0.0
## Look limits: you can turn to your neighbours and lean over the table, but
## not look far behind you.
var yaw_limit_deg: float = 55.0
var min_pitch_deg: float = -32.0
var max_pitch_deg: float = 24.0
## Finger drag speed for touch look, and whether touch look is active.
var touch_look_sensitivity: float = 0.0045
var touch_look_enabled: bool = false

var _base_position: Vector3 = Vector3.ZERO
var _looking: bool = false
var _lean: float = 0.0
var _lean_held: bool = false
var _cinematic: bool = false
var _pan_tween: Tween = null
var _glance_target: float = 0.0
var _glance_current: float = 0.0


func _ready() -> void:
	_base_position = position
	camera = Camera3D.new()
	camera.name = SEAT_CAMERA_NAME
	camera.fov = SEAT_CAMERA_FOV
	camera.near = SEAT_CAMERA_NEAR
	camera.far = SEAT_CAMERA_FAR
	camera.rotation.x = deg_to_rad(initial_pitch_deg)
	add_child(camera)
	camera.current = true


func set_looking(enabled: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if enabled else Input.MOUSE_MODE_VISIBLE
	if not enabled:
		_lean_held = false
		_lean = 0.0
		if camera != null and not _cinematic:
			position = _base_position
	if _looking == enabled:
		return
	_looking = enabled
	look_mode_changed.emit(_looking)


func is_looking() -> bool:
	return _looking


## True while a scripted pan owns the camera pose; look input and lean are
## ignored until the pan finishes.
func is_cinematic() -> bool:
	return _cinematic


## Turns the view gently toward a world point (the bot who is acting). The
## offset is clamped and eased; clear_glance() returns to the look direction.
func glance_at(world_point: Vector3, max_angle_deg: float = GLANCE_MAX_DEG) -> void:
	if reduced_motion:
		_glance_target = 0.0
		return
	var offset: Vector3 = world_point - _base_position
	if offset.x * offset.x + offset.z * offset.z < 0.01:
		_glance_target = 0.0
		return
	var yaw: float = atan2(-offset.x, -offset.z)
	var limit: float = deg_to_rad(minf(max_angle_deg, GLANCE_MAX_DEG))
	_glance_target = clampf(yaw, -limit, limit)


func clear_glance() -> void:
	_glance_target = 0.0


func get_glance_yaw() -> float:
	return _glance_current


func reset_view() -> void:
	_kill_pan_tween()
	_cinematic = false
	_glance_target = 0.0
	_glance_current = 0.0
	rotation.y = 0.0
	if camera != null:
		camera.rotation.x = deg_to_rad(initial_pitch_deg)
		camera.rotation.y = 0.0
		camera.fov = SEAT_CAMERA_FOV
	position = _base_position
	_lean = 0.0
	_lean_held = false


## Eases the camera to an arbitrary pose (seat rotation.y is yaw; the camera
## child carries pitch). Look input and lean are ignored until the pan ends.
func pan_camera(target_position: Vector3, target_yaw: float, target_pitch_deg: float, target_fov: float, duration: float) -> void:
	_cinematic = true
	_lean_held = false
	_lean = 0.0
	_glance_target = 0.0
	_glance_current = 0.0
	if camera != null:
		camera.rotation.y = 0.0
	_kill_pan_tween()
	if camera == null:
		return
	if duration <= 0.0:
		_apply_pose(target_position, target_yaw, target_pitch_deg, target_fov)
		return
	_play_pan_tween(target_position, target_yaw, target_pitch_deg, target_fov, duration, Callable(), false)


## Eases the camera back to the seated view (yaw 0, initial pitch, seat FOV)
## and releases look control on arrival.
func pan_to_seat(duration: float, on_done: Callable = Callable()) -> void:
	_cinematic = true
	_lean_held = false
	_lean = 0.0
	_glance_target = 0.0
	_glance_current = 0.0
	if camera != null:
		camera.rotation.y = 0.0
	_kill_pan_tween()
	if camera == null:
		_cinematic = false
		if on_done.is_valid():
			on_done.call()
		return
	if duration <= 0.0:
		_apply_pose(_base_position, 0.0, initial_pitch_deg, SEAT_CAMERA_FOV)
		_cinematic = false
		if on_done.is_valid():
			on_done.call()
		return
	_play_pan_tween(_base_position, 0.0, initial_pitch_deg, SEAT_CAMERA_FOV, duration, on_done, true)


func _play_pan_tween(
	target_position: Vector3,
	target_yaw: float,
	target_pitch_deg: float,
	target_fov: float,
	duration: float,
	on_done: Callable,
	release_on_finish: bool
) -> void:
	_pan_tween = create_tween().set_parallel(true)
	_pan_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_pan_tween.tween_property(self, "position", target_position, duration)
	_pan_tween.tween_property(self, "rotation:y", target_yaw, duration)
	_pan_tween.tween_property(camera, "rotation:x", deg_to_rad(target_pitch_deg), duration)
	_pan_tween.tween_property(camera, "fov", target_fov, duration)
	_pan_tween.chain().tween_callback(_on_pan_finished.bind(on_done, release_on_finish))


func _on_pan_finished(on_done: Callable, release_on_finish: bool) -> void:
	_pan_tween = null
	if release_on_finish:
		_cinematic = false
	if on_done.is_valid():
		on_done.call()


func _apply_pose(pose_position: Vector3, yaw: float, pitch_deg: float, fov: float) -> void:
	position = pose_position
	rotation.y = yaw
	if camera != null:
		camera.rotation.x = deg_to_rad(pitch_deg)
		camera.fov = fov


func _kill_pan_tween() -> void:
	if _pan_tween != null and _pan_tween.is_valid():
		_pan_tween.kill()
	_pan_tween = null


func _input(event: InputEvent) -> void:
	if _cinematic:
		return
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if (
			key_event.pressed
			and not key_event.echo
			and (key_event.keycode == KEY_ESCAPE or key_event.physical_keycode == KEY_ESCAPE)
		):
			set_looking(not is_looking())
			get_viewport().set_input_as_handled()
		return
	handle_pointer_event(event)


## Mouse look and right-button lean. main.gd forwards mouse events here because
## mouse input is not delivered into the SubViewport that hosts the 3D world.
func handle_pointer_event(event: InputEvent) -> void:
	if _cinematic or camera == null:
		return
	if event is InputEventMouseButton:
		var button_event: InputEventMouseButton = event as InputEventMouseButton
		if button_event.button_index == MOUSE_BUTTON_RIGHT:
			if button_event.pressed:
				_lean_held = _looking
			else:
				_lean_held = false
		return

	if event is InputEventMouseMotion:
		if not _looking:
			return
		var motion_event: InputEventMouseMotion = event as InputEventMouseMotion
		apply_look_delta(motion_event.relative.x, motion_event.relative.y)


## Mouse look, clamped to the yaw and pitch limits.
func apply_look_delta(rel_x: float, rel_y: float) -> void:
	if camera == null:
		return
	_apply_look(rel_x * look_sensitivity, rel_y * look_sensitivity)


## One-finger touch drag look, with the same limits as mouse look.
func handle_screen_drag(relative: Vector2) -> void:
	if _cinematic or camera == null or not (_looking or touch_look_enabled):
		return
	_apply_look(relative.x * touch_look_sensitivity, relative.y * touch_look_sensitivity)


func _apply_look(yaw_delta: float, pitch_delta: float) -> void:
	var yaw_limit: float = deg_to_rad(yaw_limit_deg)
	rotation.y = clampf(rotation.y - yaw_delta, -yaw_limit, yaw_limit)
	var pitch_step: float = -pitch_delta
	if invert_y:
		pitch_step = -pitch_step
	camera.rotation.x = clampf(
		camera.rotation.x + pitch_step,
		deg_to_rad(min_pitch_deg),
		deg_to_rad(max_pitch_deg)
	)


func _process(delta: float) -> void:
	if camera == null or _cinematic:
		return
	# Ease the speaker-turn offset on the camera child, so the player's own
	# look yaw (on this node) stays untouched.
	var glance_target: float = 0.0 if reduced_motion else _glance_target
	var glance_weight: float = 1.0 - exp(-GLANCE_RESPONSE * delta)
	_glance_current = lerpf(_glance_current, glance_target, glance_weight)
	if absf(_glance_current) < 0.0002 and absf(glance_target) < 0.0002:
		_glance_current = 0.0
	camera.rotation.y = _glance_current
	var wants_lean: bool = _looking and _lean_held and lean_enabled and not reduced_motion
	var target: float = 1.0 if wants_lean else 0.0
	var weight: float = 1.0 - exp(-LEAN_RESPONSE * delta)
	_lean = lerpf(_lean, target, weight)
	if target == 0.0 and _lean < LEAN_ZERO_SNAP:
		_lean = 0.0
	# Use only this node's yaw so leaning moves horizontally toward the table.
	var yaw_basis: Basis = Basis(Vector3.UP, rotation.y)
	position = (
		_base_position
		- yaw_basis.z * (LEAN_DISTANCE * _lean)
		+ Vector3.DOWN * (LEAN_DROP * _lean)
	)
