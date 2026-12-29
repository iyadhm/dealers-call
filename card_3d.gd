extends Node3D

## Textured card prop built from the Kenney Playing Cards Pack (CC0).
##
## The rules use rank-only cards: 0=10, 1=Joker, 2=Queen, 3=King, 4=Ace, with
## four copies of each rank. Each copy gets a "suit variant" (0..3) so the four
## copies of a rank show the four suits (Joker alternates black/red art). The
## artwork is 42x60 pixel art mapped 1:1 onto a 0.70 x 1.0 card face, with
## nearest filtering and unshaded faces. Cards sit on visual layer 2 so the
## native-resolution card pass in main.gd draws them on top of the low-resolution
## pixel room: the room keeps its chunky pixel look while ranks stay readable.
## The card's card thickness stays chunky, and reveal() flips it with the same
## rotation behaviour as before so dealing and showdown animations are unchanged.

const SUITS: Array[String] = ["spades", "hearts", "diamonds", "clubs"]
## File-name suffix per rank index (Joker is handled separately).
const RANK_CODES: Array[String] = ["10", "", "Q", "K", "A"]
const CARD_WIDTH := 0.70
const CARD_HEIGHT := 1.0
const CARD_THICKNESS := 0.06
const ART_DIR := "res://assets/cards/"
## Visual layer 2: rendered by the native-resolution card pass in main.gd.
const CARD_LAYER := 2

static var _texture_cache: Dictionary = {}

@export_range(0, 4) var rank := 4
@export var face_up := true
## 0..3 selects the suit (or Joker colour) used for this physical card copy.
@export var suit_variant := 0
## Visual layer mask: 2 = native-resolution card pass, 1 = pixel room pass
## (the deck topper in deck_3d.gd stays in the pixel room).
@export var render_layer := CARD_LAYER

var _revealing := false
var _flip_tween: Tween = null
var _front_material: StandardMaterial3D
var _back_material: StandardMaterial3D


func _ready() -> void:
	_build_card()
	_apply_face_state()


func setup(card_rank: int, show_face: bool, variant: int = 0) -> void:
	_kill_flip_tween()
	_revealing = false
	rank = clampi(card_rank, 0, 4)
	face_up = show_face
	suit_variant = posmod(variant, 4)
	if is_node_ready():
		_update_face_texture()
		_apply_face_state()


func set_variant(variant: int) -> void:
	suit_variant = posmod(variant, 4)
	if is_node_ready():
		_update_face_texture()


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
	_update_face_texture()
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


static func face_texture_name(for_rank: int, variant: int) -> String:
	if for_rank == 1:
		return "card_joker_red" if posmod(variant, 2) == 1 else "card_joker_black"
	return "card_%s_%s" % [SUITS[posmod(variant, 4)], RANK_CODES[clampi(for_rank, 0, 4)]]


static func _load_texture(texture_name: String) -> Texture2D:
	if not _texture_cache.has(texture_name):
		_texture_cache[texture_name] = load(ART_DIR + texture_name + ".png")
	return _texture_cache[texture_name]


func _build_card() -> void:
	# Dark slate core gives the card a chunky pixel outline from the side.
	var core_mesh := BoxMesh.new()
	core_mesh.size = Vector3(CARD_WIDTH, CARD_THICKNESS, CARD_HEIGHT)
	_add_panel("CardCore", core_mesh, Vector3.ZERO, Color("39434f"), self)

	_front_material = _make_face_material()
	_back_material = _make_face_material()
	_back_material.albedo_texture = _load_texture("card_back")

	var face_half := CARD_THICKNESS * 0.5 + 0.0015
	var front_plane := PlaneMesh.new()
	front_plane.size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	front_plane.subdivide_width = 0
	front_plane.subdivide_depth = 0
	var front := _add_panel("CardFace", front_plane, Vector3(0.0, face_half, 0.0), Color.WHITE, self)
	front.material_override = _front_material
	front.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var back_plane := PlaneMesh.new()
	back_plane.size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	back_plane.subdivide_width = 0
	back_plane.subdivide_depth = 0
	var back := _add_panel("CardBack", back_plane, Vector3(0.0, -face_half, 0.0), Color.WHITE, self)
	back.rotation.x = PI
	back.material_override = _back_material
	back.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_update_face_texture()


func _make_face_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.albedo_color = Color.WHITE
	material.disable_receive_shadows = true
	return material


func _add_panel(node_name: String, mesh: Mesh, pos: Vector3, color: Color, parent: Node3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	# Unshaded: the card pass has its own world with no lights attached.
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	instance.layers = render_layer
	instance.material_override = material
	parent.add_child(instance)
	return instance


func _update_face_texture() -> void:
	if _front_material == null:
		return
	_front_material.albedo_texture = _load_texture(face_texture_name(rank, suit_variant))


func _apply_face_state() -> void:
	rotation.x = 0.0 if face_up else PI
