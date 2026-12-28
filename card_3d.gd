extends Node3D

## Procedural card prop used for every rank. Cards are approximately 70 cm wide
## and 1 m long in the table's scene scale; scale the instance for tighter hands.

const DISPLAY_NAMES := ["10", "JOKER", "QUEEN", "KING", "ACE"]
const FACE_SYMBOLS := ["10", "J", "Q", "K", "A"]
## Accent colour for each rank's pips: 10, Joker, Queen, King, Ace.
const RANK_ACCENTS: Array[Color] = [
	Color("3d7180"),
	Color("b17d2d"),
	Color("b3526a"),
	Color("2f7b70"),
	Color("9a6c2f"),
]

@export_range(0, 4) var rank := 4
@export var face_up := true

var _revealing := false
var _flip_tween: Tween = null
var _front_label: Label3D
var _corner_top: Label3D
var _corner_bottom: Label3D
var _back_mark: Label3D
var _pip_top: MeshInstance3D
var _pip_bottom: MeshInstance3D


func _ready() -> void:
	_build_card()
	_apply_face_state()


func setup(card_rank: int, show_face: bool) -> void:
	_kill_flip_tween()
	_revealing = false
	rank = clampi(card_rank, 0, 4)
	face_up = show_face
	if is_node_ready():
		_update_rank_text()
		_apply_face_state()


func set_face_up(show_face: bool) -> void:
	_kill_flip_tween()
	_revealing = false
	face_up = show_face
	if is_node_ready():
		_apply_face_state()


func reveal(duration: float = 0.28) -> void:
	if face_up or _revealing:
		return
	face_up = true
	_update_rank_text()
	if duration <= 0.0:
		_finish_reveal()
		return
	_revealing = true
	_kill_flip_tween()
	var end_rotation := rotation.x + PI
	_flip_tween = create_tween()
	_flip_tween.set_trans(Tween.TRANS_CUBIC)
	_flip_tween.set_ease(Tween.EASE_OUT)
	_flip_tween.tween_property(self, "rotation:x", end_rotation, duration)
	_flip_tween.finished.connect(_finish_reveal)


func _kill_flip_tween() -> void:
	if _flip_tween != null and _flip_tween.is_valid():
		_flip_tween.kill()
	_flip_tween = null


func _finish_reveal() -> void:
	_flip_tween = null
	rotation.x = 0.0
	_revealing = false


func _build_card() -> void:
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.70, 0.055, 1.0)
	_add_panel("CardCore", body_mesh, Vector3.ZERO, Color("c4b28a"), self)

	var front_mesh := BoxMesh.new()
	front_mesh.size = Vector3(0.64, 0.008, 0.94)
	_add_panel("CreamFace", front_mesh, Vector3(0.0, 0.032, 0.0), Color("f2e9d3"), self)

	var back_mesh := BoxMesh.new()
	back_mesh.size = Vector3(0.665, 0.008, 0.965)
	_add_panel("TealBack", back_mesh, Vector3(0.0, -0.032, 0.0), Color("234650"), self)

	# Brass frame on the back: outer rails, a thin inner rail pair, and a large
	# centre diamond so the face-down card reads clearly on the low-res table.
	_add_panel("BackTopTrim", _box(Vector3(0.56, 0.008, 0.025)), Vector3(0.0, -0.039, -0.39), Color("cfaa61"), self)
	_add_panel("BackBottomTrim", _box(Vector3(0.56, 0.008, 0.025)), Vector3(0.0, -0.039, 0.39), Color("cfaa61"), self)
	_add_panel("BackLeftTrim", _box(Vector3(0.025, 0.008, 0.76)), Vector3(-0.27, -0.039, 0.0), Color("cfaa61"), self)
	_add_panel("BackRightTrim", _box(Vector3(0.025, 0.008, 0.76)), Vector3(0.27, -0.039, 0.0), Color("cfaa61"), self)
	_add_panel("BackInnerTop", _box(Vector3(0.36, 0.008, 0.018)), Vector3(0.0, -0.038, -0.25), Color("6f9a9e"), self)
	_add_panel("BackInnerBottom", _box(Vector3(0.36, 0.008, 0.018)), Vector3(0.0, -0.038, 0.25), Color("6f9a9e"), self)
	_add_panel("BackInnerLeft", _box(Vector3(0.018, 0.008, 0.44)), Vector3(-0.19, -0.038, 0.0), Color("6f9a9e"), self)
	_add_panel("BackInnerRight", _box(Vector3(0.018, 0.008, 0.44)), Vector3(0.19, -0.038, 0.0), Color("6f9a9e"), self)

	# Rank-coloured pips above and below the centre glyph.
	var pip_mesh := _box(Vector3(0.064, 0.008, 0.064))
	_pip_top = _add_panel("TopPip", pip_mesh, Vector3(0.0, 0.0385, -0.31), Color("9a6c2f"), self)
	_pip_top.rotation.y = PI * 0.25
	_pip_bottom = _add_panel("BottomPip", pip_mesh, Vector3(0.0, 0.0385, 0.31), Color("9a6c2f"), self)
	_pip_bottom.rotation.y = PI * 0.25

	_front_label = Label3D.new()
	_front_label.name = "RankLabel"
	_front_label.position = Vector3(0.0, 0.041, 0.0)
	_front_label.rotation.x = -PI * 0.5
	_front_label.font_size = 64
	_front_label.pixel_size = 0.0038
	_front_label.modulate = Color("27363a")
	_front_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_front_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_front_label.no_depth_test = false
	add_child(_front_label)

	_corner_top = _make_corner_label("TopCornerRank", Vector3(-0.21, 0.041, -0.36), 0.0)
	_corner_bottom = _make_corner_label("BottomCornerRank", Vector3(0.21, 0.041, 0.36), PI)

	_back_mark = Label3D.new()
	_back_mark.name = "BackDiamond"
	_back_mark.text = "◇"
	_back_mark.position = Vector3(0.0, -0.041, 0.0)
	_back_mark.rotation.x = PI * 0.5
	_back_mark.font_size = 60
	_back_mark.pixel_size = 0.003
	_back_mark.modulate = Color("e1bc6c")
	_back_mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_back_mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_back_mark)
	_update_rank_text()


func _make_corner_label(node_name: String, pos: Vector3, yaw: float) -> Label3D:
	var lbl := Label3D.new()
	lbl.name = node_name
	lbl.position = pos
	lbl.rotation = Vector3(-PI * 0.5, yaw, 0.0)
	lbl.font_size = 32
	lbl.pixel_size = 0.0024
	lbl.modulate = Color("27363a")
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.no_depth_test = false
	add_child(lbl)
	return lbl


func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _add_panel(node_name: String, mesh: Mesh, pos: Vector3, color: Color, parent: Node3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	instance.material_override = material
	parent.add_child(instance)
	return instance


func _update_rank_text() -> void:
	if _front_label == null:
		return
	var short_name: String = FACE_SYMBOLS[rank]
	_front_label.text = short_name
	_front_label.font_size = 46 if rank == 0 else 64
	var accent: Color = RANK_ACCENTS[rank]
	_front_label.modulate = accent.darkened(0.45)
	for corner in [_corner_top, _corner_bottom]:
		if corner != null:
			corner.text = short_name
			corner.font_size = 20 if rank == 0 else 28
			corner.modulate = accent.darkened(0.25)
	for pip in [_pip_top, _pip_bottom]:
		if pip != null and pip.material_override is StandardMaterial3D:
			(pip.material_override as StandardMaterial3D).albedo_color = accent


func _apply_face_state() -> void:
	rotation.x = 0.0 if face_up else PI
