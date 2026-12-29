extends Node3D
## Table deck prop: a resting stack with a face-down card on top plus a short
## riffle-shuffle animation played when a deal begins. Purely cosmetic.

const CardScene := preload("res://Card3D.tscn")
const HALF_OFFSET := 0.090
const RIFFLE_PASSES := 3.0

var _idle: Node3D
var _rig: Node3D
var _half_a: Node3D
var _half_b: Node3D
var _shuffling: bool = false
var _shuffle_duration: float = 0.0
var _shuffle_elapsed: float = 0.0


func _ready() -> void:
	_build()


func _build() -> void:
	var paper := Color("d6c8a6")
	var felt_dark := Color("1f3f49")
	var teal := Color("234650")
	var brass := Color("cfaa61")

	_idle = Node3D.new()
	_idle.name = "IdleDeck"
	add_child(_idle)
	_add_box(_idle, "PaperBase", Vector3(0.362, 0.018, 0.508), Vector3(0.0, 0.009, 0.0), paper)
	_add_box(_idle, "StackCore", Vector3(0.356, 0.052, 0.502), Vector3(0.0, 0.044, 0.0), felt_dark)
	_add_box(_idle, "PaperTop", Vector3(0.362, 0.014, 0.508), Vector3(0.0, 0.077, 0.0), paper)
	var top_card: Node3D = CardScene.instantiate()
	top_card.name = "DeckTopCard"
	# The deck sits in the pixel room pass, so its top card stays on layer 1.
	top_card.set("render_layer", 1)
	top_card.position = Vector3(0.0, 0.100, 0.0)
	top_card.scale = Vector3.ONE * 0.5
	_idle.add_child(top_card)
	top_card.setup(0, false)

	_rig = Node3D.new()
	_rig.name = "ShuffleRig"
	_rig.visible = false
	add_child(_rig)
	_half_a = _build_half("HalfA", -HALF_OFFSET, paper, teal, brass)
	_half_b = _build_half("HalfB", HALF_OFFSET, paper, teal, brass)


func _build_half(node_name: String, x_offset: float, paper: Color, teal: Color, brass: Color) -> Node3D:
	var half := Node3D.new()
	half.name = node_name
	half.position = Vector3(x_offset, 0.0, 0.0)
	_rig.add_child(half)
	_add_box(half, "PaperBase", Vector3(0.178, 0.018, 0.508), Vector3(0.0, 0.009, 0.0), paper)
	_add_box(half, "StackCore", Vector3(0.172, 0.052, 0.502), Vector3(0.0, 0.044, 0.0), teal)
	_add_box(half, "PaperTop", Vector3(0.178, 0.014, 0.508), Vector3(0.0, 0.077, 0.0), paper)
	var diamond := _add_box(half, "TopDiamond", Vector3(0.06, 0.008, 0.06), Vector3(0.0, 0.091, 0.0), brass)
	diamond.rotation.y = PI * 0.25
	return half


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	instance.material_override = material
	parent.add_child(instance)
	return instance


func play_shuffle(duration: float) -> void:
	if duration <= 0.0 or _rig == null:
		skip_shuffle()
		return
	_shuffling = true
	_shuffle_duration = duration
	_shuffle_elapsed = 0.0
	_idle.visible = false
	_rig.visible = true
	_apply_shuffle(0.0)


func skip_shuffle() -> void:
	_shuffling = false
	_shuffle_elapsed = 0.0
	if _idle != null:
		_idle.visible = true
	if _rig != null:
		_rig.visible = false
	_reset_halves()


func is_shuffling() -> bool:
	return _shuffling


func _process(delta: float) -> void:
	if not _shuffling:
		return
	_shuffle_elapsed += delta
	var progress: float = clampf(_shuffle_elapsed / _shuffle_duration, 0.0, 1.0)
	if progress >= 1.0:
		skip_shuffle()
		return
	_apply_shuffle(progress)


func _apply_shuffle(progress: float) -> void:
	var phase: float = progress * RIFFLE_PASSES
	var cycle: float = phase - floor(phase)
	var lift: float = sin(PI * cycle)
	var lift_a: float = sin(PI * clampf(cycle * 2.0, 0.0, 1.0))
	var lift_b: float = sin(PI * clampf(cycle * 2.0 - 1.0, 0.0, 1.0))
	_half_a.position = Vector3(-HALF_OFFSET - 0.062 * lift, 0.040 * lift_a, 0.0)
	_half_b.position = Vector3(HALF_OFFSET + 0.062 * lift, 0.040 * lift_b, 0.0)
	_half_a.rotation.z = 0.17 * lift
	_half_b.rotation.z = -0.17 * lift


func _reset_halves() -> void:
	if _half_a == null or _half_b == null:
		return
	_half_a.position = Vector3(-HALF_OFFSET, 0.0, 0.0)
	_half_b.position = Vector3(HALF_OFFSET, 0.0, 0.0)
	_half_a.rotation.z = 0.0
	_half_b.rotation.z = 0.0
