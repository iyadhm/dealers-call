extends "res://room.gd"
## Campus Terrace map: an outdoor university courtyard in daylight. Green
## artificial turf, black round cafe tables and slat chairs, a black container
## "BAR" kiosk, a big beige concrete gate portal, palms and a white-and-grey
## fence wall, with the campus sign, a red food truck and distant buildings.
## Background students stand, walk and sit around the yard as quiet props.
##
## It extends room.gd, so it shares the table/card geometry (same table height
## and card areas), the seat markers, the eight character builders, chip stacks
## and all the gameplay hooks. Only the place around the table is new.

const TURF := Color("4d9382")
const TURF_LIGHT := Color("58a08e")
const TURF_DARK := Color("438675")
const METAL := Color("23262a")
const METAL_LIGHT := Color("30353b")
const CONCRETE := Color("ddd5c3")
const CONCRETE_DARK := Color("bdb4a0")
const FENCE_BAR := Color("8b959c")
const PALM_TRUNK := Color("8a6a4a")
const PALM_LEAF := Color("3f8a4e")
const PALM_LEAF_DARK := Color("2f6f40")
const CLOUD := Color("ffffff")

var _cloud_root: Node3D = null


func _ready() -> void:
	_build_sky_and_sun()
	_build_ground()
	_build_table()
	_build_perimeter()
	_build_kiosk()
	_build_gate_portal()
	_build_trees()
	_build_campus_backdrop()
	_build_cafe_furniture()
	_build_signs_and_truck()
	_build_crowd()
	_build_seats()
	set_player_count(4)
	_merge_static_boxes()


# ---------------------------------------------------------------------------
# Daytime sky, sun and clouds
# ---------------------------------------------------------------------------

func _build_sky_and_sun() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("3f86d6")
	sky_mat.sky_horizon_color = Color("cfe6f5")
	sky_mat.sky_curve = 0.12
	sky_mat.ground_bottom_color = Color("6f9c8c")
	sky_mat.ground_horizon_color = Color("d9ecf5")
	sky_mat.sun_angle_max = 18.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.05
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = false

	var world_env := WorldEnvironment.new()
	world_env.name = "TerraceSky"
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "TerraceSun"
	sun.rotation_degrees = Vector3(-52.0, -38.0, 0.0)
	sun.light_color = Color("fff3dc")
	sun.light_energy = 1.15
	sun.shadow_enabled = false
	add_child(sun)

	# Chunky pixel clouds drifting high over the campus.
	_cloud_root = Node3D.new()
	_cloud_root.name = "Clouds"
	add_child(_cloud_root)
	var clouds: Array = [
		[Vector3(-16.0, 27.0, -46.0), 1.2],
		[Vector3(-4.0, 31.0, -50.0), 1.5],
		[Vector3(10.0, 28.0, -47.0), 1.1],
		[Vector3(24.0, 33.0, -44.0), 1.4],
		[Vector3(-28.0, 30.0, -38.0), 1.0],
		[Vector3(2.0, 36.0, -60.0), 1.9],
		[Vector3(32.0, 26.0, -30.0), 1.0],
		[Vector3(-34.0, 24.0, -22.0), 0.9],
	]
	for i in range(clouds.size()):
		var base: Vector3 = clouds[i][0]
		var s: float = float(clouds[i][1])
		var cloud := Node3D.new()
		cloud.name = "Cloud_%d" % i
		cloud.position = base
		_cloud_root.add_child(cloud)
		_add_box(cloud, "PuffA", Vector3(7.0, 1.4, 3.6) * s, Vector3(-1.6, 0.0, 0.0) * s, CLOUD, 0.55)
		_add_box(cloud, "PuffB", Vector3(5.0, 1.9, 3.2) * s, Vector3(0.8, 0.5, 0.2) * s, CLOUD, 0.55)
		_add_box(cloud, "PuffC", Vector3(4.2, 1.2, 3.0) * s, Vector3(3.2, -0.1, -0.1) * s, CLOUD, 0.55)
		_add_box(cloud, "PuffD", Vector3(3.0, 1.0, 2.6) * s, Vector3(-3.8, -0.3, 0.2) * s, Color("f4f8fb"), 0.45)


# ---------------------------------------------------------------------------
# Turf
# ---------------------------------------------------------------------------

func _build_ground() -> void:
	_add_box(self, "Turf", Vector3(80.0, 0.20, 80.0), Vector3(0.0, -0.10, 0.0), TURF)
	# Chunky lighter/darker turf patches so the green does not look flat.
	var state: int = 20261
	var colors: Array[Color] = [TURF_LIGHT, TURF_DARK, Color("52998a"), TURF_LIGHT, TURF_DARK]
	for i in range(54):
		state = (state * 1103515245 + 12345) & 0x7fffffff
		var fx: float = float((state >> 8) % 3000) / 100.0 - 15.0
		state = (state * 1103515245 + 12345) & 0x7fffffff
		var fz: float = float((state >> 8) % 2300) / 100.0 - 13.0
		state = (state * 1103515245 + 12345) & 0x7fffffff
		var w: float = 0.7 + float((state >> 10) % 160) / 100.0
		var d: float = 0.5 + float((state >> 4) % 110) / 100.0
		_add_box(self, "TurfPatch_%d" % i, Vector3(w, 0.01, d), Vector3(fx, 0.004, fz), colors[i % colors.size()])
	# Paved beige walkway beyond the north fence.
	_add_box(self, "OuterPavement", Vector3(90.0, 0.18, 12.0), Vector3(0.0, -0.05, -20.0), Color("cfc3ae"))
	_add_box(self, "OuterPavementLine", Vector3(90.0, 0.02, 0.22), Vector3(0.0, 0.05, -14.6), Color("b9ad97"))
	_add_box(self, "OuterPavementLineB", Vector3(90.0, 0.02, 0.22), Vector3(0.0, 0.05, -17.2), Color("b9ad97"))


# ---------------------------------------------------------------------------
# The gameplay table: big round black cafe table at the room's table height
# ---------------------------------------------------------------------------

func _build_table() -> void:
	# Pedestal column and cross feet.
	var column_mesh := CylinderMesh.new()
	column_mesh.top_radius = 0.13
	column_mesh.bottom_radius = 0.17
	column_mesh.height = 1.12
	column_mesh.radial_segments = 10
	_add_mesh(self, "CafeTableColumn", column_mesh, Vector3(0.0, 0.62, 0.0), Color("1b1e21"))
	var foot_mesh := CylinderMesh.new()
	foot_mesh.top_radius = 0.46
	foot_mesh.bottom_radius = 0.52
	foot_mesh.height = 0.07
	foot_mesh.radial_segments = 10
	_add_mesh(self, "CafeTableFoot", foot_mesh, Vector3(0.0, 0.035, 0.0), Color("1b1e21"))
	for i in range(4):
		var angle: float = float(i) * PI * 0.5 + PI * 0.25
		var foot := _add_box_r(
			self,
			"CafeTableLeg_%d" % i,
			Vector3(1.15, 0.05, 0.10),
			Vector3(cos(angle) * 0.46, 0.05, sin(angle) * 0.46),
			Color("1b1e21"),
			Vector3(0.0, -rad_to_deg(angle), 0.0)
		)
		foot.name = "CafeTableLeg_%d" % i

	# Slatted round top: thick rim, slat rings in two greys, dark center.
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = 2.70
	rim_mesh.bottom_radius = 2.68
	rim_mesh.height = 0.10
	rim_mesh.radial_segments = 16
	_add_mesh(self, "CafeTableRim", rim_mesh, Vector3(0.0, 1.205, 0.0), Color("17191c"))
	var rings: Array = [
		[2.62, 1.262, METAL_LIGHT],
		[2.12, 1.268, METAL],
		[1.60, 1.264, Color("3a4047")],
		[1.08, 1.268, METAL],
		[0.56, 1.266, Color("3a4047")],
	]
	for i in range(rings.size()):
		var ring_mesh := CylinderMesh.new()
		ring_mesh.top_radius = float(rings[i][0])
		ring_mesh.bottom_radius = float(rings[i][0])
		ring_mesh.height = 0.014
		ring_mesh.radial_segments = 16
		_add_mesh(self, "CafeTableSlats_%d" % i, ring_mesh, Vector3(0.0, float(rings[i][1]) - 0.007, 0.0), rings[i][2])

	# Flush center inlay keeps the middle clear for showdown cards.
	var inlay := CylinderMesh.new()
	inlay.top_radius = 0.50
	inlay.bottom_radius = 0.50
	inlay.height = 0.004
	inlay.radial_segments = 12
	_add_mesh(self, "CafeTableInlay", inlay, Vector3(0.0, 1.276, 0.0), Color("202327"))

	var card_area_root := Node3D.new()
	card_area_root.name = "CardAreas"
	add_child(card_area_root)
	for index in range(5):
		var marker := Marker3D.new()
		marker.name = "CardArea_%d" % index
		card_area_root.add_child(marker)
		card_areas.append(marker)


# ---------------------------------------------------------------------------
# Cafe chairs for the card table seats (black metal slat chairs)
# ---------------------------------------------------------------------------

## Builds one black slat cafe chair facing local -Z (back at +Z).
func _build_cafe_chair(parent: Node3D, with_cushion: bool = false) -> Node3D:
	var chair := Node3D.new()
	chair.name = "CafeChair"
	parent.add_child(chair)
	var leg := Color("1e2125")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box_r(chair, "Leg", Vector3(0.05, 0.46, 0.05), Vector3(0.25 * sx, 0.23, 0.21 * sz), leg, Vector3(-5.0 * sz, 0.0, 4.0 * sx))
		# Back posts and arm rests.
		_add_box_r(chair, "BackPost", Vector3(0.05, 0.56, 0.05), Vector3(0.27 * sx, 0.74, 0.25), leg, Vector3(8.0, 0.0, 0.0))
		_add_box(chair, "ArmRest", Vector3(0.055, 0.05, 0.48), Vector3(0.30 * sx, 0.66, 0.02), METAL_LIGHT)
		_add_box_r(chair, "ArmPost", Vector3(0.05, 0.22, 0.05), Vector3(0.30 * sx, 0.55, -0.19), leg, Vector3(-14.0, 0.0, 0.0))
	# Seat pan and slats.
	_add_box(chair, "SeatPan", Vector3(0.58, 0.045, 0.50), Vector3(0.0, 0.45, 0.0), METAL)
	for i in range(3):
		_add_box(chair, "SeatSlat_%d" % i, Vector3(0.56, 0.02, 0.09), Vector3(0.0, 0.48, -0.17 + float(i) * 0.17), Color("2d3238"))
	# Horizontal back slats (fan slightly with the back tilt).
	for i in range(5):
		var sy: float = 0.52 + float(i) * 0.105
		var sz: float = 0.20 + float(i) * 0.016
		_add_box_r(chair, "BackSlat_%d" % i, Vector3(0.56, 0.055, 0.035), Vector3(0.0, sy, sz), Color("2b3036") if i % 2 == 0 else METAL, Vector3(8.0, 0.0, 0.0))
	_add_box_r(chair, "BackTop", Vector3(0.60, 0.06, 0.05), Vector3(0.0, 1.005, 0.285), METAL_LIGHT, Vector3(10.0, 0.0, 0.0))
	if with_cushion:
		_add_box(chair, "Cushion", Vector3(0.46, 0.05, 0.40), Vector3(0.0, 0.505, -0.02), Color("b2453a"))
	return chair


func _add_player_chair(seat: Marker3D) -> void:
	var holder := Node3D.new()
	holder.name = "PlayerChair"
	holder.position = Vector3(0.0, 0.0, 0.46)
	seat.add_child(holder)
	_build_cafe_chair(holder, true)


func _add_bot_chair(seat: Marker3D, seat_index: int) -> void:
	var holder := Node3D.new()
	holder.name = "BotChair_%d" % seat_index
	holder.position = Vector3(0.0, 0.0, 0.44)
	seat.add_child(holder)
	_build_cafe_chair(holder, false)
	while _bot_chair_holders.size() <= seat_index:
		_bot_chair_holders.append(null)
	_bot_chair_holders[seat_index] = holder


## Cafe chairs keep one size, so the inherited character-based chair scaling is
## undone after the parent swaps characters.
func set_bot_characters(ids: Array) -> void:
	super.set_bot_characters(ids)
	for index in range(_bot_chair_holders.size()):
		if _bot_chair_holders[index] != null:
			_bot_chair_holders[index].scale = Vector3.ONE


# ---------------------------------------------------------------------------
# Perimeter: low concrete wall + grey metal fence, white double gate
# ---------------------------------------------------------------------------

func _build_perimeter() -> void:
	# North (behind the kiosk), west, east and south walls with fence bars.
	_fence_run(Vector3(0.0, 0.0, -14.0), 32.0, true, 5.6, 3.2)
	_fence_run(Vector3(-16.0, 0.0, -2.5), 23.0, false, -99.0, 0.0)
	_fence_run(Vector3(16.0, 0.0, -2.5), 23.0, false, -99.0, 0.0)
	_fence_run(Vector3(0.0, 0.0, 9.0), 32.0, true, -99.0, 0.0)
	_build_gate(Vector3(5.6, 0.0, -14.0))


func _fence_run(center: Vector3, length: float, along_x: bool, gate_center: float, gate_width: float) -> void:
	var root := Node3D.new()
	root.name = "Fence_%s_%d" % ["X" if along_x else "Z", int(center.x + center.z + 40.0)]
	root.position = center
	add_child(root)
	var dir: Vector3 = Vector3(1.0, 0.0, 0.0) if along_x else Vector3(0.0, 0.0, 1.0)
	var half: float = length * 0.5
	# Concrete base wall in two segments when a gate gap exists.
	var gate_a: float = gate_center - gate_width * 0.5
	var gate_b: float = gate_center + gate_width * 0.5
	if gate_center < -50.0:
		_segment_wall(root, Vector3.ZERO, dir, 0.0, length, true)
	else:
		_segment_wall(root, Vector3.ZERO, dir, -half, gate_a, true)
		_segment_wall(root, Vector3.ZERO, dir, gate_b, half, true)
	# Pillars every ~4 m.
	var pillar_count: int = int(round(length / 4.0))
	for i in range(pillar_count + 1):
		var along: float = -half + float(i) * (length / float(pillar_count))
		var world_along: float = along if along_x else along
		if gate_center > -50.0 and world_along > gate_a - 0.35 and world_along < gate_b + 0.35:
			continue
		var p := dir * along + Vector3(0.0, 0.95, 0.0)
		_add_box(root, "Pillar_%d" % i, Vector3(0.46, 1.90, 0.46), p, CONCRETE)
		_add_box(root, "PillarCap_%d" % i, Vector3(0.56, 0.10, 0.56), p + Vector3(0.0, 0.99, 0.0), CONCRETE_DARK)


func _segment_wall(root: Node3D, _origin: Vector3, dir: Vector3, from: float, to: float, with_bars: bool) -> void:
	var seg_len: float = to - from
	if seg_len <= 0.05:
		return
	var mid: float = (from + to) * 0.5
	var across: Vector3 = Vector3(dir.z, 0.0, dir.x)
	# Low concrete wall.
	_add_box(root, "WallBase_%d" % int(mid * 10.0 + 500.0), Vector3(maxf(seg_len, 0.1), 1.05, 0.26) if dir.x != 0.0 else Vector3(0.26, 1.05, maxf(seg_len, 0.1)), dir * mid + Vector3(0.0, 0.525, 0.0), Color("d6cfbf"))
	_add_box(root, "WallCap_%d" % int(mid * 10.0 + 500.0), Vector3(maxf(seg_len, 0.1) + 0.04, 0.10, 0.34) if dir.x != 0.0 else Vector3(0.34, 0.10, maxf(seg_len, 0.1) + 0.04), dir * mid + Vector3(0.0, 1.08, 0.0), CONCRETE)
	if not with_bars:
		return
	# Grey fence: bottom rail, top rail and vertical bars.
	for rail_y in [1.22, 2.86]:
		var rail_size := Vector3(seg_len, 0.08, 0.08) if dir.x != 0.0 else Vector3(0.08, 0.08, seg_len)
		_add_box(root, "FenceRail", rail_size, dir * mid + Vector3(0.0, rail_y, 0.0), FENCE_BAR)
	var bars: int = maxi(1, int(seg_len / 0.36))
	for b in range(bars):
		var along: float = from + (float(b) + 0.5) * (seg_len / float(bars))
		var bar_h: float = 1.66
		var bar_size := Vector3(0.055, bar_h, 0.055)
		var bar_pos: Vector3 = dir * along + Vector3(0.0, 1.22 + bar_h * 0.5, 0.0)
		_add_box(root, "FenceBar", bar_size, bar_pos, Color("7f8a92") if b % 3 == 0 else FENCE_BAR)
		# Small spear tip every few bars.
		if b % 4 == 1:
			_add_box_r(root, "FenceTip", Vector3(0.09, 0.09, 0.09), bar_pos + Vector3(0.0, bar_h * 0.5 + 0.02, 0.0), Color("6c7780"), Vector3(0.0, 0.0, 45.0))
	# Low hedge climbing at the foot of the bars now and then.
	if with_bars and seg_len > 2.0:
		var hedge_count: int = int(seg_len / 2.6)
		for h in range(hedge_count):
			var at: float = from + (float(h) + 0.35) * (seg_len / float(maxi(1, hedge_count)))
			if h % 3 != 1:
				continue
			var bush_pos: Vector3 = dir * at + Vector3(0.0, 1.30, 0.22 * (1.0 if dir.x == 0.0 else 0.0))
			_add_box(root, "FenceHedge", Vector3(0.9, 0.7, 0.30) if dir.x != 0.0 else Vector3(0.30, 0.7, 0.9), bush_pos, Color("4c8a4e"))


func _build_gate(at: Vector3) -> void:
	var gate := Node3D.new()
	gate.name = "WhiteDoubleGate"
	gate.position = at
	add_child(gate)
	# Gate posts.
	_add_box(gate, "GatePostL", Vector3(0.40, 2.0, 0.40), Vector3(-1.62, 1.0, 0.0), CONCRETE)
	_add_box(gate, "GatePostR", Vector3(0.40, 2.0, 0.40), Vector3(1.62, 1.0, 0.0), CONCRETE)
	_add_box(gate, "GatePostCapL", Vector3(0.52, 0.10, 0.52), Vector3(-1.62, 2.05, 0.0), CONCRETE_DARK)
	_add_box(gate, "GatePostCapR", Vector3(0.52, 0.10, 0.52), Vector3(1.62, 2.05, 0.0), CONCRETE_DARK)
	# Gold ring emblem with a dark center on the left gate post.
	var emblem := Node3D.new()
	emblem.name = "GateEmblem"
	emblem.position = Vector3(-1.62, 1.55, 0.24)
	gate.add_child(emblem)
	var ring := CylinderMesh.new()
	ring.top_radius = 0.24
	ring.bottom_radius = 0.24
	ring.height = 0.05
	ring.radial_segments = 12
	var ring_inst := _add_mesh(emblem, "Ring", ring, Vector3.ZERO, Color("e0a93a"))
	ring_inst.rotation.x = PI * 0.5
	var disc := CylinderMesh.new()
	disc.top_radius = 0.17
	disc.bottom_radius = 0.17
	disc.height = 0.06
	disc.radial_segments = 12
	var disc_inst := _add_mesh(emblem, "Disc", disc, Vector3(0.0, 0.0, 0.01), Color("2a2d31"))
	disc_inst.rotation.x = PI * 0.5
	_add_box(emblem, "GlyphA", Vector3(0.07, 0.16, 0.03), Vector3(-0.04, 0.0, 0.045), Color("e0a93a"))
	_add_box(emblem, "GlyphB", Vector3(0.07, 0.10, 0.03), Vector3(0.045, -0.03, 0.045), Color("e0a93a"))
	# Two white gate leaves swung open toward the yard.
	for side in [-1.0, 1.0]:
		var leaf := Node3D.new()
		leaf.name = "GateLeaf_%s" % ("L" if side < 0.0 else "R")
		leaf.position = Vector3(1.46 * side, 0.0, 0.05)
		leaf.rotation.y = deg_to_rad(-68.0 * side)
		gate.add_child(leaf)
		var leaf_w: float = 2.7
		var dir_x: float = -1.0 * sign(side)
		for rail_y in [0.12, 1.05, 2.05]:
			_add_box(leaf, "LeafRail", Vector3(leaf_w, 0.09, 0.07), Vector3(dir_x * leaf_w * 0.5, rail_y, 0.0), Color("eef1f2"))
		for post in [0.05, leaf_w - 0.05]:
			_add_box(leaf, "LeafPost", Vector3(0.10, 2.02, 0.09), Vector3(dir_x * post, 1.06, 0.0), Color("eef1f2"))
		for b in range(8):
			var bx: float = dir_x * (0.32 + float(b) * 0.30)
			_add_box(leaf, "LeafBar", Vector3(0.05, 0.94, 0.05), Vector3(bx, 1.55, 0.0), Color("dfe4e6"))


# ---------------------------------------------------------------------------
# Black container "BAR" kiosk
# ---------------------------------------------------------------------------

func _build_kiosk() -> void:
	var kiosk := Node3D.new()
	kiosk.name = "BarContainerKiosk"
	kiosk.position = Vector3(-5.8, 0.0, -11.4)
	add_child(kiosk)
	var body := Color("22252a")
	var body_dark := Color("181a1e")
	var rib := Color("2c3036")
	# Container body on small feet.
	_add_box(kiosk, "ContainerBody", Vector3(6.4, 2.55, 2.5), Vector3(0.0, 1.40, 0.0), body)
	_add_box(kiosk, "ContainerRoof", Vector3(6.56, 0.12, 2.64), Vector3(0.0, 2.72, 0.0), body_dark)
	_add_box(kiosk, "ContainerBase", Vector3(6.5, 0.12, 2.6), Vector3(0.0, 0.09, 0.0), body_dark)
	for side in [-1.0, 1.0]:
		_add_box(kiosk, "ContainerCorner_%s" % ("L" if side < 0.0 else "R"), Vector3(0.14, 2.55, 2.56), Vector3(3.2 * side, 1.40, 0.0), Color("15171a"))
	# Corrugated vertical ribs on the front face.
	for i in range(20):
		var rx: float = -3.05 + float(i) * 0.32
		if rx > -0.05 and rx < 2.65:
			continue
		_add_box(kiosk, "Rib_%d" % i, Vector3(0.08, 2.45, 0.06), Vector3(rx, 1.40, 1.27), rib)
	# Serving hatch with warm interior and a counter shelf.
	_add_box(kiosk, "HatchBack", Vector3(2.55, 1.15, 0.06), Vector3(1.28, 1.58, 1.24), Color("3a2e22"), 0.28)
	_add_box(kiosk, "HatchTop", Vector3(2.65, 0.10, 0.10), Vector3(1.28, 2.19, 1.28), body_dark)
	_add_box(kiosk, "HatchLeft", Vector3(0.10, 1.20, 0.10), Vector3(-0.02, 1.58, 1.28), body_dark)
	_add_box(kiosk, "HatchRight", Vector3(0.10, 1.20, 0.10), Vector3(2.58, 1.58, 1.28), body_dark)
	_add_box(kiosk, "CounterShelf", Vector3(2.75, 0.09, 0.42), Vector3(1.28, 1.03, 1.42), Color("3b3f45"))
	_add_box(kiosk, "CounterFront", Vector3(2.55, 0.30, 0.06), Vector3(1.28, 0.86, 1.28), Color("2b2f35"))
	# Things on the counter: coffee machine and cups.
	_add_box(kiosk, "EspressoMachine", Vector3(0.48, 0.36, 0.30), Vector3(0.42, 1.26, 1.36), Color("8d949b"))
	_add_box(kiosk, "EspressoTop", Vector3(0.52, 0.07, 0.34), Vector3(0.42, 1.47, 1.36), Color("b8bfc5"))
	_add_box(kiosk, "CupA", Vector3(0.11, 0.14, 0.11), Vector3(1.95, 1.15, 1.40), Color("f0e6d2"))
	_add_box(kiosk, "CupB", Vector3(0.11, 0.14, 0.11), Vector3(2.14, 1.15, 1.34), Color("d96d54"))
	_add_box(kiosk, "CupStack", Vector3(0.16, 0.34, 0.16), Vector3(2.38, 1.25, 1.36), Color("f0e6d2"))
	# Hanging pendant lamps over the counter.
	for lamp_x in [0.55, 1.95]:
		_add_box(kiosk, "LampCable", Vector3(0.03, 0.42, 0.03), Vector3(lamp_x, 2.38, 1.22), body_dark)
		var shade := CylinderMesh.new()
		shade.top_radius = 0.07
		shade.bottom_radius = 0.20
		shade.height = 0.18
		shade.radial_segments = 8
		_add_mesh(kiosk, "LampShade", shade, Vector3(lamp_x, 2.10, 1.22), Color("e0b25c"), 0.35)
	var warm := OmniLight3D.new()
	warm.name = "KioskWarmLight"
	warm.position = Vector3(1.25, 1.9, 1.75)
	warm.light_color = Color("ffc27a")
	warm.light_energy = 1.3
	warm.omni_range = 4.2
	add_child(warm)
	warm.position += kiosk.position
	# Round black logo sign with gold ring and a little cup glyph, left of the hatch.
	var logo := Node3D.new()
	logo.name = "BarLogo"
	logo.position = Vector3(-1.45, 1.95, 1.29)
	kiosk.add_child(logo)
	var ring := CylinderMesh.new()
	ring.top_radius = 0.46
	ring.bottom_radius = 0.46
	ring.height = 0.06
	ring.radial_segments = 14
	_add_mesh(logo, "LogoGoldRing", ring, Vector3.ZERO, Color("e0b25c")).rotation.x = PI * 0.5
	var inner := CylinderMesh.new()
	inner.top_radius = 0.37
	inner.bottom_radius = 0.37
	inner.height = 0.07
	inner.radial_segments = 14
	_add_mesh(logo, "LogoInner", inner, Vector3(0.0, 0.0, 0.012), Color("101214")).rotation.x = PI * 0.5
	_add_box(logo, "GlyphCup", Vector3(0.16, 0.10, 0.03), Vector3(0.0, 0.07, 0.055), Color("e0b25c"))
	_add_box(logo, "GlyphSteamA", Vector3(0.03, 0.07, 0.03), Vector3(-0.04, 0.16, 0.055), Color("e0b25c"))
	_add_box(logo, "GlyphSteamB", Vector3(0.03, 0.05, 0.03), Vector3(0.04, 0.15, 0.055), Color("e0b25c"))
	var bar_text := Label3D.new()
	bar_text.name = "BarWord"
	bar_text.text = "BAR"
	bar_text.font_size = 48
	bar_text.pixel_size = 0.0045
	bar_text.modulate = Color("e0b25c")
	bar_text.position = Vector3(0.0, -0.17, 0.06)
	logo.add_child(bar_text)
	# Menu board right of the hatch with little chalk lines.
	_add_box(kiosk, "MenuBoard", Vector3(0.52, 1.20, 0.05), Vector3(2.95, 1.55, 1.28), Color("14161a"))
	_add_box(kiosk, "MenuBoardTrim", Vector3(0.58, 0.06, 0.06), Vector3(2.95, 2.18, 1.29), Color("8a6a3e"))
	for row in range(6):
		_add_box(kiosk, "MenuLine_%d" % row, Vector3(0.36 - 0.04 * float(row % 2), 0.045, 0.03), Vector3(2.95, 2.02 - float(row) * 0.16, 1.31), Color("e9dfc8") if row % 3 != 2 else Color("e0b25c"))
	# Two staff members behind the counter (quiet props).
	_build_prop_person(kiosk, Vector3(0.55, 0.0, 0.55), 0.0, {"top": Color("3a3d42"), "bottom": Color("26282c"), "skin": Color("c9976f"), "hair": Color("1f1a18")}, 0.45)
	_build_prop_person(kiosk, Vector3(1.90, 0.0, 0.60), 0.0, {"top": Color("5b6b7a"), "bottom": Color("2a2d33"), "skin": Color("dcb08c"), "hair": Color("3a2a1c")}, -0.35)
	# Small potted shrub beside the kiosk.
	_add_box(kiosk, "Pot", Vector3(0.42, 0.42, 0.42), Vector3(-3.55, 0.21, 0.85), Color("3d3f44"))
	_add_box(kiosk, "PotShrub", Vector3(0.62, 0.62, 0.62), Vector3(-3.55, 0.78, 0.85), Color("4c8a4e"))
	_add_box(kiosk, "PotShrubTop", Vector3(0.40, 0.36, 0.40), Vector3(-3.50, 1.22, 0.85), Color("5a9c5a"))


# ---------------------------------------------------------------------------
# Big beige concrete gate portal beyond the north fence
# ---------------------------------------------------------------------------

func _build_gate_portal() -> void:
	var portal := Node3D.new()
	portal.name = "CampusGatePortal"
	portal.position = Vector3(5.6, 0.0, -17.6)
	add_child(portal)
	var beige := Color("e4dbc7")
	var beige_dark := Color("cdc3ac")
	# Left tall pier with a narrow dark window slot.
	_add_box(portal, "PierLeft", Vector3(1.05, 5.9, 1.5), Vector3(-4.1, 2.95, 0.0), beige)
	_add_box(portal, "PierLeftShade", Vector3(0.18, 5.9, 1.52), Vector3(-4.66, 2.95, 0.0), beige_dark)
	_add_box(portal, "PierWindow", Vector3(0.26, 1.25, 0.08), Vector3(-4.0, 3.85, 0.76), Color("2d3f55"))
	_add_box(portal, "PierWindowSill", Vector3(0.36, 0.08, 0.10), Vector3(-4.0, 3.20, 0.78), beige_dark)
	# Top beam spanning right, set slightly deeper than the piers.
	_add_box(portal, "Beam", Vector3(7.4, 1.05, 1.25), Vector3(-0.25, 5.52, 0.05), beige)
	_add_box(portal, "BeamCap", Vector3(7.7, 0.16, 1.42), Vector3(-0.15, 6.12, 0.05), Color("efe7d6"))
	_add_box(portal, "BeamShade", Vector3(7.4, 0.18, 1.27), Vector3(-0.25, 4.94, 0.05), beige_dark)
	# Right support pier.
	_add_box(portal, "PierRight", Vector3(0.95, 5.0, 1.3), Vector3(3.15, 2.5, 0.05), beige)
	_add_box(portal, "PierRightShade", Vector3(0.16, 5.0, 1.32), Vector3(3.64, 2.5, 0.05), beige_dark)
	# Small beacon block on top of the beam (as in the reference gateway).
	_add_box(portal, "Beacon", Vector3(0.70, 0.34, 0.70), Vector3(-4.0, 6.36, 0.05), beige_dark)


# ---------------------------------------------------------------------------
# Palms, round trees and hedges outside the fence
# ---------------------------------------------------------------------------

func _build_trees() -> void:
	var root := Node3D.new()
	root.name = "Trees"
	add_child(root)
	var palms: Array = [
		[Vector3(-13.5, 0.0, -18.0), 6.4, 0.9],
		[Vector3(-8.4, 0.0, -17.2), 7.2, 1.0],
		[Vector3(-0.6, 0.0, -18.6), 6.0, 0.85],
		[Vector3(12.4, 0.0, -20.2), 7.8, 1.0],
		[Vector3(17.0, 0.0, -17.4), 6.6, 0.9],
		[Vector3(20.5, 0.0, -11.0), 7.4, 1.0],
		[Vector3(19.6, 0.0, -3.0), 6.8, 0.95],
		[Vector3(-19.4, 0.0, -10.5), 7.0, 0.95],
		[Vector3(-19.8, 0.0, -2.4), 6.2, 0.9],
		[Vector3(11.0, 0.0, -27.0), 8.6, 1.1],
		[Vector3(-3.0, 0.0, -25.0), 8.2, 1.05],
		[Vector3(19.5, 0.0, 4.5), 7.0, 0.95],
	]
	for i in range(palms.size()):
		_build_palm(root, palms[i][0], float(palms[i][1]), float(palms[i][2]), i)
	# Round bushy trees and hedges behind the west and north fence.
	var bushes: Array = [
		[Vector3(-18.5, 0.0, -15.0), 3.4], [Vector3(-15.4, 0.0, -16.4), 2.8],
		[Vector3(-10.8, 0.0, -15.6), 2.5], [Vector3(-5.6, 0.0, -15.4), 2.9],
		[Vector3(-1.8, 0.0, -15.8), 2.4], [Vector3(1.6, 0.0, -15.6), 2.6],
		[Vector3(14.4, 0.0, -16.2), 3.0], [Vector3(18.6, 0.0, -15.4), 3.2],
		[Vector3(-18.2, 0.0, -7.5), 3.1], [Vector3(-18.4, 0.0, -3.0), 2.6],
		[Vector3(-18.0, 0.0, 2.2), 3.2], [Vector3(18.2, 0.0, -8.0), 3.0],
		[Vector3(18.4, 0.0, 0.8), 2.8], [Vector3(17.8, 0.0, 6.2), 3.0],
		[Vector3(-6.0, 0.0, 12.0), 3.4], [Vector3(4.0, 0.0, 12.2), 3.0],
	]
	for i in range(bushes.size()):
		var bp: Vector3 = bushes[i][0]
		var bs: float = float(bushes[i][1])
		_add_box(root, "Bush_%d" % i, Vector3(bs, bs * 0.72, bs * 0.9), bp + Vector3(0.0, bs * 0.36, 0.0), Color("3f7f4a") if i % 2 == 0 else Color("4b8f52"))
		_add_box(root, "BushTop_%d" % i, Vector3(bs * 0.62, bs * 0.42, bs * 0.58), bp + Vector3(bs * 0.14, bs * 0.86, 0.0), Color("5a9c5a") if i % 2 == 0 else Color("66aa62"))
	# A slim light pole and an old power pylon silhouette far right.
	_add_box(root, "LightPoleA", Vector3(0.14, 7.5, 0.14), Vector3(-1.8, 3.75, -20.5), Color("b9bfc4"))
	_add_box(root, "LightPoleArmA", Vector3(0.9, 0.10, 0.14), Vector3(-1.35, 7.45, -20.5), Color("b9bfc4"))
	_add_box(root, "LightPoleLampA", Vector3(0.34, 0.10, 0.22), Vector3(-0.95, 7.38, -20.5), Color("f2e6c8"), 0.4)
	_add_box(root, "LightPoleB", Vector3(0.14, 7.0, 0.14), Vector3(16.4, 3.5, -21.5), Color("b9bfc4"))
	_add_box(root, "LightPoleArmB", Vector3(0.9, 0.10, 0.14), Vector3(16.0, 6.95, -21.5), Color("b9bfc4"))
	var pylon_color := Color("8d949a")
	_add_box(root, "PylonA", Vector3(0.22, 12.0, 0.22), Vector3(23.5, 6.0, -33.0), pylon_color)
	_add_box(root, "PylonB", Vector3(0.22, 12.0, 0.22), Vector3(25.2, 6.0, -33.0), pylon_color)
	_add_box_r(root, "PylonCrossA", Vector3(3.6, 0.16, 0.16), Vector3(24.35, 11.0, -33.0), pylon_color, Vector3(0.0, 0.0, 0.0))
	_add_box_r(root, "PylonCrossB", Vector3(3.0, 0.14, 0.14), Vector3(24.35, 9.2, -33.0), pylon_color, Vector3(0.0, 0.0, 0.0))
	_add_box(root, "PylonArm", Vector3(4.6, 0.16, 0.16), Vector3(24.35, 12.0, -33.0), pylon_color)
	# Power lines (thin long boxes).
	for wire_y in [11.7, 10.2]:
		_add_box_r(root, "Wire_%d" % int(wire_y), Vector3(26.0, 0.05, 0.05), Vector3(11.5, wire_y - 0.8, -33.0), Color("6f767c"), Vector3(0.0, 0.0, 6.5))


func _build_palm(root: Node3D, pos: Vector3, height: float, scale_factor: float, index: int) -> void:
	var palm := Node3D.new()
	palm.name = "Palm_%d" % index
	palm.position = pos
	root.add_child(palm)
	var segments: int = 7
	for s in range(segments):
		var t: float = float(s) / float(segments - 1)
		var seg_h: float = height / float(segments)
		var w: float = (0.50 - 0.16 * t) * scale_factor
		var lean_x: float = 0.22 * t * t * scale_factor * (1.0 if index % 2 == 0 else -0.7)
		_add_box(palm, "Trunk_%d" % s, Vector3(w, seg_h + 0.04, w), Vector3(lean_x, seg_h * (float(s) + 0.5), 0.0), PALM_TRUNK if s % 2 == 0 else Color("7a5c40"))
		_add_box(palm, "TrunkRing_%d" % s, Vector3(w + 0.10, 0.08, w + 0.10), Vector3(lean_x, seg_h * (float(s) + 1.0), 0.0), Color("6b4f36"))
	# Crown of chunky fronds.
	var top_x: float = 0.22 * scale_factor * (1.0 if index % 2 == 0 else -0.7)
	var crown := Node3D.new()
	crown.name = "Crown"
	crown.position = Vector3(top_x, height + 0.05, 0.0)
	palm.add_child(crown)
	var frond_count: int = 8
	for f in range(frond_count):
		var angle: float = float(f) * TAU / float(frond_count) + float(index) * 0.3
		var holder := Node3D.new()
		holder.name = "Frond_%d" % f
		holder.rotation.y = angle
		crown.add_child(holder)
		var tilt: float = 18.0 + float(f % 3) * 11.0
		_add_box_r(holder, "FrondLeaf", Vector3(0.34, 0.06, 2.2 * scale_factor), Vector3(0.0, 0.22, 1.05 * scale_factor), PALM_LEAF if f % 2 == 0 else PALM_LEAF_DARK, Vector3(tilt, 0.0, 0.0))
		_add_box_r(holder, "FrondTip", Vector3(0.22, 0.05, 0.9 * scale_factor), Vector3(0.0, 0.22 - 1.05 * scale_factor * sin(deg_to_rad(tilt)), 2.05 * scale_factor * cos(deg_to_rad(tilt)) + 0.15), PALM_LEAF_DARK if f % 2 == 0 else PALM_LEAF, Vector3(tilt + 26.0, 0.0, 0.0))
	_add_box(crown, "CrownHeart", Vector3(0.44, 0.34, 0.44), Vector3(0.0, 0.0, 0.0), Color("6f5a34"))


# ---------------------------------------------------------------------------
# Distant campus buildings behind the trees
# ---------------------------------------------------------------------------

func _build_campus_backdrop() -> void:
	var root := Node3D.new()
	root.name = "CampusBackdrop"
	add_child(root)
	# Beige classroom block with window bands.
	_add_box(root, "BuildingA", Vector3(13.0, 10.0, 6.0), Vector3(-15.0, 5.0, -40.0), Color("d9cdb6"))
	_add_box(root, "BuildingARoof", Vector3(13.6, 0.5, 6.6), Vector3(-15.0, 10.25, -40.0), Color("b9ad97"))
	for floor_i in range(3):
		_add_box(root, "BuildingABand_%d" % floor_i, Vector3(12.2, 0.9, 0.2), Vector3(-15.0, 2.4 + float(floor_i) * 2.9, -36.9), Color("5c7086"))
		for win in range(6):
			_add_box(root, "BuildingAWindow_%d_%d" % [floor_i, win], Vector3(1.0, 0.9, 0.24), Vector3(-19.5 + float(win) * 1.8, 2.4 + float(floor_i) * 2.9, -36.82), Color("9fc1d9") if (floor_i + win) % 3 != 0 else Color("6f93b0"))
	# Second lower block further left.
	_add_box(root, "BuildingB", Vector3(9.0, 7.0, 6.0), Vector3(-27.0, 3.5, -36.0), Color("cfc3ae"))
	for floor_i in range(2):
		for win in range(4):
			_add_box(root, "BuildingBWindow_%d_%d" % [floor_i, win], Vector3(1.1, 1.0, 0.2), Vector3(-30.0 + float(win) * 2.0, 2.0 + float(floor_i) * 3.0, -32.9), Color("7f9db5"))
	# Tall glass tower far right (as in the skyline of the photos).
	_add_box(root, "Tower", Vector3(7.0, 24.0, 7.0), Vector3(27.0, 12.0, -46.0), Color("9db4c8"))
	_add_box(root, "TowerShade", Vector3(1.4, 24.0, 7.04), Vector3(24.4, 12.0, -46.0), Color("7f9bb3"))
	for band in range(9):
		_add_box(root, "TowerBand_%d" % band, Vector3(7.06, 0.34, 7.06), Vector3(27.0, 1.6 + float(band) * 2.5, -46.0), Color("c9dbe8"))
	_add_box(root, "TowerTop", Vector3(7.4, 0.5, 7.4), Vector3(27.0, 24.25, -46.0), Color("6e8ba3"))
	# Another beige block behind the gateway.
	_add_box(root, "BuildingC", Vector3(10.0, 8.0, 6.0), Vector3(16.0, 4.0, -42.0), Color("e0d6c0"))
	for win in range(5):
		_add_box(root, "BuildingCWindow_%d" % win, Vector3(1.1, 1.1, 0.2), Vector3(12.4 + float(win) * 1.8, 4.8, -38.9), Color("8fa9bf"))


# ---------------------------------------------------------------------------
# Background cafe tables, umbrellas, bins
# ---------------------------------------------------------------------------

func _build_cafe_furniture() -> void:
	var root := Node3D.new()
	root.name = "CafeFurniture"
	add_child(root)
	# [position, chair count, yaw, chair gap angle]
	var tables: Array = [
		[Vector3(-8.6, 0.0, -6.6), 3, 15.0, 0.0],
		[Vector3(-11.0, 0.0, -3.6), 3, 40.0, 0.0],
		[Vector3(-7.6, 0.0, -7.6), 2, 70.0, 120.0],
		[Vector3(7.4, 0.0, -6.8), 3, 5.0, 0.0],
		[Vector3(9.8, 0.0, -3.8), 4, 30.0, 0.0],
		[Vector3(12.6, 0.0, -7.4), 3, 55.0, 0.0],
		[Vector3(13.2, 0.0, -0.8), 3, 10.0, 0.0],
		[Vector3(8.4, 0.0, 2.8), 3, 25.0, 0.0],
		[Vector3(12.2, 0.0, 5.2), 3, 60.0, 0.0],
		[Vector3(-12.0, 0.0, 3.4), 3, 18.0, 0.0],
		[Vector3(4.2, 0.0, 8.0), 3, 45.0, 0.0],
		[Vector3(-5.0, 0.0, 8.4), 2, 80.0, 130.0],
	]
	for i in range(tables.size()):
		var info: Array = tables[i]
		var tpos: Vector3 = info[0]
		var tcount: int = int(info[1])
		var yaw: float = float(info[2])
		_build_bg_table(root, tpos, 0.82, 0.96, tcount, yaw, "BgTable_%d" % i)
	# Cream patio umbrellas over three far tables.
	for umbrella in [[Vector3(-11.0, 0.0, -3.6), 2.45], [Vector3(-8.6, 0.0, -6.6), 2.35], [Vector3(12.2, 0.0, 5.2), 2.4], [Vector3(9.8, 0.0, -3.8), 2.3]]:
		_build_umbrella(root, umbrella[0], float(umbrella[1]))
	# Black trash bins near the fence.
	for bin_pos in [Vector3(1.1, 0.0, -12.9), Vector3(-11.8, 0.0, -13.0), Vector3(14.8, 0.0, 3.6), Vector3(-9.6, 0.0, 6.6)]:
		var bin_body := CylinderMesh.new()
		bin_body.top_radius = 0.34
		bin_body.bottom_radius = 0.30
		bin_body.height = 0.86
		bin_body.radial_segments = 10
		_add_mesh(root, "TrashBin", bin_body, bin_pos + Vector3(0.0, 0.43, 0.0), Color("1d1f22"))
		var bin_lid := CylinderMesh.new()
		bin_lid.top_radius = 0.37
		bin_lid.bottom_radius = 0.37
		bin_lid.height = 0.08
		bin_lid.radial_segments = 10
		_add_mesh(root, "TrashBinLid", bin_lid, bin_pos + Vector3(0.0, 0.90, 0.0), Color("2c3036"))


## Round black slat table with a ring of cafe chairs.
func _build_bg_table(root: Node3D, pos: Vector3, radius: float, height: float, chair_count: int, yaw_deg: float, table_name: String) -> void:
	var table := Node3D.new()
	table.name = table_name
	table.position = pos
	root.add_child(table)
	var top_mesh := CylinderMesh.new()
	top_mesh.top_radius = radius
	top_mesh.bottom_radius = radius
	top_mesh.height = 0.07
	top_mesh.radial_segments = 12
	_add_mesh(table, "Top", top_mesh, Vector3(0.0, height, 0.0), Color("2b3036"))
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = radius + 0.05
	rim_mesh.bottom_radius = radius + 0.03
	rim_mesh.height = 0.05
	rim_mesh.radial_segments = 12
	_add_mesh(table, "Rim", rim_mesh, Vector3(0.0, height - 0.05, 0.0), Color("1b1e21"))
	var slat_mesh := CylinderMesh.new()
	slat_mesh.top_radius = radius * 0.62
	slat_mesh.bottom_radius = radius * 0.62
	slat_mesh.height = 0.02
	slat_mesh.radial_segments = 12
	_add_mesh(table, "SlatRing", slat_mesh, Vector3(0.0, height + 0.038, 0.0), Color("3a4047"))
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.055
	pole_mesh.bottom_radius = 0.065
	pole_mesh.height = height - 0.05
	pole_mesh.radial_segments = 8
	_add_mesh(table, "Pole", pole_mesh, Vector3(0.0, (height - 0.05) * 0.5, 0.0), Color("1b1e21"))
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 0.36
	base_mesh.bottom_radius = 0.40
	base_mesh.height = 0.05
	base_mesh.radial_segments = 10
	_add_mesh(table, "Base", base_mesh, Vector3(0.0, 0.025, 0.0), Color("1b1e21"))
	var gap: float = 360.0 / float(maxi(1, chair_count))
	for c in range(chair_count):
		var angle_deg: float = yaw_deg + float(c) * gap
		var angle: float = deg_to_rad(angle_deg)
		var chair := Node3D.new()
		chair.name = "Chair_%d" % c
		chair.position = Vector3(cos(angle), 0.0, sin(angle)) * (radius + 0.50)
		chair.position.y = pos.y
		chair.rotation.y = PI * 0.5 - angle
		table.add_child(chair)
		_build_cafe_chair(chair, false)


func _build_umbrella(root: Node3D, pos: Vector3, height: float) -> void:
	var umb := Node3D.new()
	umb.name = "PatioUmbrella"
	umb.position = pos
	root.add_child(umb)
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.045
	pole_mesh.bottom_radius = 0.055
	pole_mesh.height = height
	pole_mesh.radial_segments = 6
	_add_mesh(umb, "Pole", pole_mesh, Vector3(0.0, height * 0.5, 0.0), Color("8a8f94"))
	var canopy := CylinderMesh.new()
	canopy.top_radius = 0.16
	canopy.bottom_radius = 1.75
	canopy.height = 0.42
	canopy.radial_segments = 8
	_add_mesh(umb, "Canopy", canopy, Vector3(0.0, height + 0.08, 0.0), Color("e9e2d0"))
	var canopy_band := CylinderMesh.new()
	canopy_band.top_radius = 0.55
	canopy_band.bottom_radius = 1.76
	canopy_band.height = 0.16
	canopy_band.radial_segments = 8
	_add_mesh(umb, "CanopyBand", canopy_band, Vector3(0.0, height - 0.08, 0.0), Color("d8cfb8"))


# ---------------------------------------------------------------------------
# Red food truck and the white campus sign
# ---------------------------------------------------------------------------

func _build_signs_and_truck() -> void:
	# White campus sign panel with a red swoosh and "GIU" lettering.
	var sign_root := Node3D.new()
	sign_root.name = "CampusSign"
	sign_root.position = Vector3(11.4, 0.0, -13.4)
	sign_root.rotation.y = deg_to_rad(-14.0)
	add_child(sign_root)
	_add_box(sign_root, "Plinth", Vector3(4.0, 0.34, 0.6), Vector3(0.0, 0.17, 0.32), Color("d2c9b6"))
	_add_box(sign_root, "Panel", Vector3(3.6, 2.25, 0.28), Vector3(0.0, 1.46, 0.0), Color("f2f1ee"))
	_add_box_r(sign_root, "SwooshA", Vector3(0.42, 2.15, 0.06), Vector3(-0.95, 1.50, 0.16), Color("c22f2f"), Vector3(0.0, 0.0, 24.0))
	_add_box_r(sign_root, "SwooshB", Vector3(0.20, 2.15, 0.06), Vector3(-0.62, 1.50, 0.16), Color("e8b23a"), Vector3(0.0, 0.0, 24.0))
	_add_box_r(sign_root, "SwooshC", Vector3(0.30, 2.15, 0.06), Vector3(1.42, 1.48, 0.16), Color("c22f2f"), Vector3(0.0, 0.0, 24.0))
	var giu := Label3D.new()
	giu.name = "GiuWord"
	giu.text = "GIU"
	giu.font_size = 96
	giu.pixel_size = 0.0062
	giu.modulate = Color("a82424")
	giu.position = Vector3(0.18, 1.55, 0.17)
	sign_root.add_child(giu)
	_add_box(sign_root, "TinyLineA", Vector3(0.9, 0.07, 0.04), Vector3(0.18, 0.86, 0.16), Color("6a6f75"))
	_add_box(sign_root, "TinyLineB", Vector3(0.7, 0.06, 0.04), Vector3(0.05, 0.72, 0.16), Color("8a8f95"))

	# Red food truck parked beyond the gate (right side).
	var truck := Node3D.new()
	truck.name = "RedFoodTruck"
	truck.position = Vector3(14.6, 0.0, -18.8)
	truck.rotation.y = deg_to_rad(8.0)
	add_child(truck)
	var red := Color("b23430")
	_add_box(truck, "Box", Vector3(4.6, 2.15, 2.0), Vector3(0.0, 1.62, 0.0), red)
	_add_box(truck, "Roof", Vector3(4.7, 0.14, 2.1), Vector3(0.0, 2.76, 0.0), Color("e6e1d6"))
	_add_box(truck, "Cab", Vector3(1.5, 1.55, 1.9), Vector3(-3.0, 1.22, 0.0), Color("d8d2c6"))
	_add_box(truck, "CabWindow", Vector3(0.08, 0.62, 1.5), Vector3(-3.77, 1.62, 0.0), Color("3c556b"))
	_add_box(truck, "ServingHatch", Vector3(2.6, 0.92, 0.08), Vector3(0.2, 1.92, 1.02), Color("2c2f34"))
	_add_box(truck, "Awning", Vector3(2.9, 0.10, 0.95), Vector3(0.2, 2.44, 1.40), Color("e9e2d0"))
	_add_box(truck, "Counter", Vector3(2.7, 0.09, 0.34), Vector3(0.2, 1.40, 1.12), Color("d8d2c6"))
	_add_box(truck, "Stripe", Vector3(4.62, 0.26, 2.02), Vector3(0.0, 1.10, 0.0), Color("e9e2d0"))
	_add_box(truck, "MenuBoard", Vector3(0.7, 0.9, 0.06), Vector3(-1.85, 1.95, 1.03), Color("1c1e22"))
	for wheel_x in [-2.6, 1.4]:
		var wheel := CylinderMesh.new()
		wheel.top_radius = 0.40
		wheel.bottom_radius = 0.40
		wheel.height = 0.26
		wheel.radial_segments = 10
		_add_mesh(truck, "Wheel", wheel, Vector3(wheel_x, 0.40, 1.0), Color("15171a")).rotation.x = PI * 0.5
		_add_mesh(truck, "WheelB", wheel, Vector3(wheel_x, 0.40, -1.0), Color("15171a")).rotation.x = PI * 0.5
	_build_prop_person(truck, Vector3(0.3, 0.0, 0.55), 180.0, {"top": Color("e6e1d6"), "bottom": Color("2a2d33"), "skin": Color("c9976f"), "hair": Color("1f1a18")}, 0.42)


# ---------------------------------------------------------------------------
# Background students as props (standing, talking, walking, sitting)
# ---------------------------------------------------------------------------

## Simple low-poly person for background life. The figure stands with its
## feet at parent y=0 and is not interactive (a prop only).
func _build_prop_person(parent: Node3D, pos: Vector3, yaw_deg: float, colors: Dictionary, scale_factor: float = 1.0) -> Node3D:
	var person := Node3D.new()
	person.name = "Student"
	person.position = pos
	person.rotation.y = deg_to_rad(yaw_deg)
	person.scale = Vector3.ONE * scale_factor
	parent.add_child(person)
	var top: Color = colors.get("top", Color("4a5560"))
	var bottom: Color = colors.get("bottom", Color("2a2d33"))
	var skin: Color = colors.get("skin", Color("c9976f"))
	var hair: Color = colors.get("hair", Color("1f1a18"))
	for side in [-1.0, 1.0]:
		_add_box(person, "Leg", Vector3(0.19, 0.80, 0.20), Vector3(0.12 * side, 0.42, 0.0), bottom)
		_add_box(person, "Shoe", Vector3(0.21, 0.10, 0.30), Vector3(0.12 * side, 0.05, -0.04), Color("e8e6e0") if colors.get("white_shoes", false) else Color("1a1a1c"))
		_add_box_r(person, "Arm", Vector3(0.15, 0.58, 0.17), Vector3(0.33 * side, 1.02, -0.02), top, Vector3(10.0, 0.0, 6.0 * side))
		_add_box(person, "Hand", Vector3(0.12, 0.12, 0.12), Vector3(0.35 * side, 0.70, -0.07), skin)
	_add_box(person, "Torso", Vector3(0.56, 0.68, 0.32), Vector3(0.0, 1.10, 0.0), top)
	_add_box(person, "Hips", Vector3(0.48, 0.20, 0.30), Vector3(0.0, 0.74, 0.0), bottom)
	_add_box(person, "Neck", Vector3(0.14, 0.10, 0.14), Vector3(0.0, 1.48, 0.0), skin)
	_add_box(person, "Head", Vector3(0.36, 0.38, 0.34), Vector3(0.0, 1.72, 0.0), skin)
	_add_box(person, "Hair", Vector3(0.40, 0.16, 0.38), Vector3(0.0, 1.94, 0.02), hair)
	_add_box(person, "HairBack", Vector3(0.38, 0.22, 0.12), Vector3(0.0, 1.78, 0.15), hair)
	if colors.get("hood", false):
		_add_box(person, "Hood", Vector3(0.44, 0.22, 0.22), Vector3(0.0, 1.50, 0.20), top.darkened(0.12))
	return person


func _build_seated_student(parent: Node3D, pos: Vector3, yaw_deg: float, colors: Dictionary) -> void:
	var person := Node3D.new()
	person.name = "SeatedStudent"
	person.position = pos
	person.rotation.y = deg_to_rad(yaw_deg)
	parent.add_child(person)
	var top: Color = colors.get("top", Color("4a5560"))
	var bottom: Color = colors.get("bottom", Color("2a2d33"))
	var skin: Color = colors.get("skin", Color("c9976f"))
	var hair: Color = colors.get("hair", Color("1f1a18"))
	for side in [-1.0, 1.0]:
		_add_box(person, "Thigh", Vector3(0.19, 0.20, 0.52), Vector3(0.12 * side, 0.52, -0.22), bottom)
		_add_box(person, "Shin", Vector3(0.17, 0.44, 0.18), Vector3(0.12 * side, 0.24, -0.46), bottom)
		_add_box(person, "Shoe", Vector3(0.19, 0.10, 0.28), Vector3(0.12 * side, 0.05, -0.50), Color("e8e6e0"))
		_add_box_r(person, "Arm", Vector3(0.15, 0.50, 0.16), Vector3(0.32 * side, 0.86, -0.06), top, Vector3(28.0, 0.0, 6.0 * side))
	_add_box(person, "Torso", Vector3(0.54, 0.62, 0.30), Vector3(0.0, 0.92, 0.05), top)
	_add_box(person, "Head", Vector3(0.34, 0.36, 0.32), Vector3(0.0, 1.48, 0.02), skin)
	_add_box(person, "Hair", Vector3(0.38, 0.15, 0.36), Vector3(0.0, 1.69, 0.03), hair)


func _build_crowd() -> void:
	var crowd := Node3D.new()
	crowd.name = "CampusCrowd"
	add_child(crowd)
	# Queue and group by the kiosk counter (facing the hatch).
	_build_prop_person(crowd, Vector3(-4.6, 0.0, -9.75), 0.0, {"top": Color("8e9aa6"), "bottom": Color("2a2d33"), "skin": Color("c9976f"), "hair": Color("1f1a18")})
	_build_prop_person(crowd, Vector3(-5.5, 0.0, -9.55), 180.0, {"top": Color("38414c"), "bottom": Color("1f2226"), "skin": Color("d8ab86"), "hair": Color("2a2018")})
	# Friends talking inside the gate, one in a blue hoodie like the photos.
	_build_prop_person(crowd, Vector3(0.5, 0.0, -12.4), 152.0, {"top": Color("26292e"), "bottom": Color("1f2125"), "skin": Color("c9976f"), "hair": Color("18181a")})
	_build_prop_person(crowd, Vector3(1.55, 0.0, -12.7), 205.0, {"top": Color("e9e6dd"), "bottom": Color("23262b"), "skin": Color("d8ab86"), "hair": Color("1f1a18")})
	_build_prop_person(crowd, Vector3(3.0, 0.0, -12.1), -28.0, {"top": Color("6d86a8"), "bottom": Color("2a2e36"), "skin": Color("c9976f"), "hair": Color("231c18")})
	# Walking pair crossing the yard behind the main table.
	_build_prop_person(crowd, Vector3(-2.2, 0.0, -8.4), 74.0, {"top": Color("2f3338"), "bottom": Color("26282c"), "skin": Color("b9825e"), "hair": Color("15151a")})
	_build_prop_person(crowd, Vector3(-3.0, 0.0, -9.0), 78.0, {"top": Color("3d4a58"), "bottom": Color("1f2226"), "skin": Color("c9976f"), "hair": Color("1f1a18"), "white_shoes": true})
	# Friends chatting on the right side near the fence.
	_build_prop_person(crowd, Vector3(10.6, 0.0, -10.4), -40.0, {"top": Color("cfd5da"), "bottom": Color("2a2d33"), "skin": Color("d8ab86"), "hair": Color("2a2018"), "hood": true})
	_build_prop_person(crowd, Vector3(11.5, 0.0, -11.0), 140.0, {"top": Color("2a4a6a"), "bottom": Color("1f2125"), "skin": Color("c9976f"), "hair": Color("18181a"), "hood": true})
	_build_prop_person(crowd, Vector3(12.2, 0.0, -10.1), -120.0, {"top": Color("6a8f5a"), "bottom": Color("2a2d33"), "skin": Color("c9976f"), "hair": Color("1f1a18")})
	# Two students standing by the west fence.
	_build_prop_person(crowd, Vector3(-13.8, 0.0, -4.4), 60.0, {"top": Color("2c3540"), "bottom": Color("23262b"), "skin": Color("d8ab86"), "hair": Color("1f1a18")})
	_build_prop_person(crowd, Vector3(-13.6, 0.0, -5.5), 130.0, {"top": Color("b8bfc7"), "bottom": Color("2a2e36"), "skin": Color("c9976f"), "hair": Color("231c18")})
	# A student walking with a backpack toward the gate.
	_build_prop_person(crowd, Vector3(4.8, 0.0, -8.6), 8.0, {"top": Color("4a5560"), "bottom": Color("26282c"), "skin": Color("c9976f"), "hair": Color("1f1a18")})
	# Seated students at some background tables (with a friend each).
	var seated: Array = [
		[Vector3(-8.6, 0.0, -6.6), 0.0, {"top": Color("3f6f9a"), "bottom": Color("2a2d33"), "skin": Color("c9976f"), "hair": Color("1f1a18")}],
		[Vector3(-8.6, 0.0, -6.6), 180.0, {"top": Color("55603f"), "bottom": Color("3a3f45"), "skin": Color("d8ab86"), "hair": Color("2a2018")}],
		[Vector3(7.4, 0.0, -6.8), 5.0, {"top": Color("33383e"), "bottom": Color("1f2226"), "skin": Color("c9976f"), "hair": Color("18181a")}],
		[Vector3(9.8, 0.0, -3.8), 30.0, {"top": Color("9aa4ad"), "bottom": Color("2a2d33"), "skin": Color("d8ab86"), "hair": Color("1f1a18")}],
		[Vector3(9.8, 0.0, -3.8), 210.0, {"top": Color("5a4a6a"), "bottom": Color("23262b"), "skin": Color("c9976f"), "hair": Color("2a2018")}],
		[Vector3(-11.0, 0.0, -3.6), 40.0, {"top": Color("c7cdd2"), "bottom": Color("2a2e36"), "skin": Color("c9976f"), "hair": Color("231c18")}],
		[Vector3(12.6, 0.0, -7.4), 55.0, {"top": Color("2e4a3a"), "bottom": Color("26282c"), "skin": Color("d8ab86"), "hair": Color("1f1a18")}],
		[Vector3(13.2, 0.0, -0.8), 10.0, {"top": Color("b9825e"), "bottom": Color("2a2d33"), "skin": Color("c9976f"), "hair": Color("18181a")}],
	]
	for entry in seated:
		var tpos: Vector3 = entry[0]
		var angle_deg: float = float(entry[1])
		var angle: float = deg_to_rad(angle_deg)
		var radius: float = 0.82 + 0.50
		var chair_world: Vector3 = tpos + Vector3(cos(angle), 0.0, sin(angle)) * radius
		# Chairs face the table (local -Z toward center), and so does the sitter.
		var chair_yaw: float = rad_to_deg(PI * 0.5 - angle)
		_build_seated_student(crowd, chair_world, chair_yaw, entry[2])
