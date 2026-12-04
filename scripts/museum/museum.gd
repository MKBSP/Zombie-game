extends Node3D
## Test museum (scenes/museum/museum.tscn), opened from the main menu's TEST
## MUSEUM. One open-air hall, built in code so new assets need no scene edits:
##   zoo (north)    every character, zombie variant, weapon, loot item, street-light
##                  state and assets/props model, with signs. Rows are filled by
##                  listing the asset folders, so a dropped-in .glb just shows up.
##   lab (centre)   L opens the lighting panel: sun / moon / ambient / fog, three
##                  presets, carryable lights (G grabs and drops), facade sliders.
##   facades (south) every city facade variant on the real city shader.
##   survivors (east) three survivors and three crates in the open.
##   stations (west) training dummies, a surface wall, a zombie pen the
##                  commander controls; yellow posts (E) reset them.
##   gym (south-west) firing range, doorways, stairs, slopes, a timed 50 m track.
##   stage (south-east) P opens a picker: any zoo exhibit, alone on a turntable.
##                  Zoo and stage share one list (_catalogue / _make).
## The shared rig (scenes/game/rig.tscn) gives the shooter, commander, HUDs and
## the ESC menu, whose "Go to" list calls areas() / go().
## Plan: docs/superpowers/plans/2026-11-25-3d-game.md, phases 2 and 3.

const Prop3D := preload("res://scripts/3d/prop_3d.gd")
const Fire3D := preload("res://scripts/3d/fire_3d.gd")
const Flicker := preload("res://scripts/test/flicker_light.gd")
const StreetLight := preload("res://scripts/3d/street_light.gd")
const ZombieBody := preload("res://scripts/3d/zombie_body.gd")
const Npc := preload("res://scripts/3d/npc_3d.gd")
const Crate := preload("res://scripts/3d/loot_crate.gd")
const Pickup3D := preload("res://scripts/3d/pickup_3d.gd")
const Z := preload("res://scripts/3d/zombie_3d.gd")
const Dressing := preload("res://scripts/3d/dressing.gd")
const Zones := preload("res://scripts/3d/zones.gd")
const StreetLights := preload("res://scripts/3d/street_lights.gd")
const Plants := preload("res://scripts/3d/plants.gd")
const BUILDING := preload("res://shader/city_building.gdshader")
const GRID := preload("res://shader/grid_floor.gdshader")

const GRAB_LAYER := 256  # physics layer 9: only the G ray looks at it
const ROW_W := 80.0      # zoo rows wrap past this width
const AREAS := {
	"LIGHTING LAB": [Vector3(0, 0, 8), 0.0],
	"ZOO": [Vector3(0, 0, -6), 0.0],
	"FACADE WALL": [Vector3(0, 0, 18), PI],
	"SURVIVORS + CRATES": [Vector3(46, 0, 0), -PI / 2],
	"DUMMIES + SURFACES": [Vector3(-55, 0, -10), PI / 2],
	"ZOMBIE PEN": [Vector3(-75.5, 1.25, -50), PI / 2],  # on the viewing platform
	"GYM": [Vector3(-54, 0, 42), PI / 2],
	"STAGE": [Vector3(80, 0, 68), 0.0],  # 8 m south of STAGE, facing it
	"DRESSING": [Vector3(0, 0, 172), 0.0],  # on the sample street, facing its crossing
}
## The sample street block (assets/city/sample_block.glb, a crop of the city
## around its central crossing at (6, -12)) sits past the hall's south edge,
## its crossing here. K tunes and rerolls its dressing.
const DRESS_AT := Vector3(0, 0, 162)
const STAGE := Vector3(80, 0, 60)
## Zoo rows with a fixed z; the rest (props) follow on from z = -40.
const ZOO_Z := {"CHARACTERS": -10.0, "WEAPONS": -16.0, "STREET LIGHTS": -30.0}
const ZOMBIES := ["standard", "fast", "fat", "master"]  # zombie_3d Variant order
## Stage spotlights: [label, offset from the stage centre]. All aim at the
## exhibit's middle, and the ring grows with the exhibit (_place_spots). The last
## two move (_process): ORBIT circles the stage, SWEEP swings like a searchlight.
const SPOTS := [["front", Vector3(0, 2.2, 5)], ["front left", Vector3(-3.5, 3.5, 3.5)],
	["left", Vector3(-5, 2.2, 0)], ["back left", Vector3(-3.5, 4, -3.5)], ["back", Vector3(0, 3, -5)],
	["back right", Vector3(3.5, 4, -3.5)], ["right", Vector3(5, 2.2, 0)], ["front right", Vector3(3.5, 3.5, 3.5)],
	["top", Vector3(0, 7, 0.3)], ["floor, pointing up", Vector3(0, 0.15, 2.5)],
	["orbit", Vector3(0, 3, 5)], ["searchlight sweep", Vector3(0, 9, -7)]]
const ORBIT := 10
const SWEEP := 11
const SURFACES := [["ground", Color(0.45, 0.42, 0.38)], ["wall", Color(0.6, 0.58, 0.55)], ["metal", Color(0.35, 0.4, 0.45)],
	["glass", Color(0.6, 0.75, 0.8)], ["wood", Color(0.5, 0.34, 0.2)], ["flesh", Color(0.55, 0.3, 0.3)]]


## A post you use with E (viewmodel.gd: anything with use() / use_label()).
class Post extends StaticBody3D:
	var text := ""
	var action: Callable

	func use() -> void:
		action.call()

	func use_label() -> String:
		return text
## Weapon models fitted to a real length (m), as pickup_3d / npc_3d do.
const WEAPON_LEN := {pistol = 0.22, uzi = 0.4, shotgun = 0.95, rifle = 1.1, bat = 0.85, fp_arms = 0.7}
## Hit FX per street prop (default metal); vehicles are all metal.
const SURFACE := {cinder_block = "wall", pallet = "wood", damaged_couch = "wood",
	construction_barrier = "wood", traffic_barrier = "wood", traffic_barrier_b = "wood",
	trash_bag = "ground", trash_bags = "ground", plastic_barrier = "ground", traffic_cone = "ground"}
## Shown again burnt and burning.
const BURNS := ["vehicles", "street/dumpster", "street/container_green", "street/barrel", "street/trash_can"]
## 24-patch colour chart, standard sRGB values, row by row.
const CHART := ["735244", "c29682", "627a9d", "576c43", "8580b1", "67bdaa",
	"d67e2c", "505ba6", "c15a63", "5e3c6c", "9dbc40", "e0a32e",
	"383d96", "469449", "af363c", "e7c71f", "bb5695", "0885a1",
	"f3f3f2", "c8c8c8", "a0a0a0", "7a7a79", "555555", "343434"]

var _city: Node3D
var _env: Environment
var _sun: DirectionalLight3D
var _player: Node3D
var _hud: Node
var _loot: Node3D
var _spin: Array = []
var _facade_mats: Array = []
var _panel: CanvasLayer
var _sliders := {}
var _carry: Node3D = null
var _dummies: Node3D
var _pen: Array = []
var _concrete: StandardMaterial3D
var _track_t := -1.0
var _track_from := ""
var _track_sign: Label3D
var _cat: Array          # [group, label, kind, arg] per exhibit, see _catalogue()
var _picker: CanvasLayer
var _turntable: Node3D
var _stage_sign: Label3D
var _stage_spin := true
var _spots: Array = []   # SpotLight3D per SPOTS entry
var _spot_k := 1.0       # ring scale for the shown exhibit
var _spot_mid := 1.0     # height the spots aim at
var _dress: Node3D       # dressing.gd on the sample street
var _dress_lights: Node3D
var _dress_panel: CanvasLayer
var _dress_info: Label
var _dress_rng := RandomNumberGenerator.new()
var _dress_seed := 0


# ------------------------------------------------------------------ setup

func _enter_tree() -> void:
	# Before the rig's commander bakes the navmesh from City in its _ready.
	var cmd := get_node("Rig/Commander")
	cmd.spawn_horde = false
	cmd.spawn_npcs = false
	cmd.spawn_crates = false
	_city = get_node("City")
	_build_floor()
	_build_facades()
	_wall("Building_cover_a", Vector3(72, 0, -12), Vector3(0.4, 3.0, 24.0))
	_wall("Building_cover_b", Vector3(60, 0, -14), Vector3(12.0, 3.0, 0.4))
	_build_stations()
	_build_gym()
	_build_dressing()


func _ready() -> void:
	_env = $WorldEnvironment.environment
	_player = get_node("Rig/TestPlayer")
	_hud = get_node("Rig/TuningHUD")
	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	_sun.shadow_enabled = true
	_sun.visible = false
	add_child(_sun)
	_loot = Node3D.new()
	_loot.name = "Loot"
	add_child(_loot)
	_cat = _catalogue()
	_build_zoo()
	_lookdev_stand(Vector3(-5, 0, 3))
	_build_panel()
	_build_stage()
	_build_dressing_panel()
	go("LIGHTING LAB")
	(func() -> void: _moon().light_energy = _sliders.moon.value).call_deferred()
	_after_navmesh()


func _after_navmesh() -> void:
	var map := get_world_3d().navigation_map
	for f in 600:  # the bake is threaded; query only once the map has synced
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and NavigationServer3D.map_get_closest_point(map, Vector3(50, 0, 0)) != Vector3.ZERO:
			break
		await get_tree().physics_frame
	for i in 3:
		var npc = Npc.new()
		npc.model = i
		npc.position = Vector3(54, 0, -5 + i * 5)
		add_child(npc)
	_reset_loot()
	_reset_dummies()
	_reset_pen()


## Crates by the survivors, plus the zoo's loot row (closed crate, opened crate,
## one of every pickup). The lab's RESET LOOT puts them all back.
func _reset_loot() -> void:
	for c in _loot.get_children():
		c.queue_free()
	for i in 3:
		var c = Crate.new()
		c.rng.seed = 11 + i
		c.guarantee_weapon = i == 0
		c.position = Vector3(64, 0, -5 + i * 5)
		_loot.add_child(c)
	var z := -22.0
	_sign("LOOT", Vector3(-13.5, 0, z), 1.4, HORIZONTAL_ALIGNMENT_RIGHT, _loot)
	var shut = Crate.new()
	shut.position = Vector3(-11, 0, z)
	_loot.add_child(shut)
	_sign("crate", Vector3(-11, 0, z + 0.8), 0.6, HORIZONTAL_ALIGNMENT_CENTER, _loot)
	var opened = Crate.new()
	opened.rng.seed = 3
	opened.position = Vector3(-7, 0, z)
	_loot.add_child(opened)
	opened.open()
	_sign("crate, opened", Vector3(-7, 0, z + 0.8), 0.6, HORIZONTAL_ALIGNMENT_CENTER, _loot)
	var x := -2.0
	for k in Pickup3D.Kind.size():
		Pickup3D.drop(_loot, Vector3(x, 0.05, z), k)
		_sign(Pickup3D.Kind.keys()[k].to_lower(), Vector3(x, 0, z + 0.8), 0.6, HORIZONTAL_ALIGNMENT_CENTER, _loot)
		x += 3.0


# ------------------------------------------------------------- the hall

func _build_floor() -> void:
	var body := StaticBody3D.new()
	body.name = "Floor"
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(220, 1, 260)  # z -160..100: the zoo's rows run past -96
	shape.position.y = -0.5
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(220, 260)
	mi.mesh = pm
	var mat := ShaderMaterial.new()
	mat.shader = GRID
	mi.material_override = mat
	body.add_child(mi)
	body.position = Vector3(0, 0, -30)
	_city.add_child(body)
	for x in range(-50, 51, 5):  # metre rulers along the two axes through spawn
		_floor_mark(str(x), Vector3(x, 0.01, 12))
	for z in range(-70, 91, 5):
		_floor_mark(str(z), Vector3(-48, 0.01, z))


func _floor_mark(t: String, at: Vector3) -> void:
	var l := Label3D.new()
	l.text = t
	l.font_size = 48
	l.pixel_size = 0.006
	l.rotation_degrees.x = -90
	l.modulate = Color(0.1, 0.1, 0.1)
	l.outline_size = 0
	l.position = at
	_city.add_child(l)


## A plain grey wall: cover for the survivors, and a "Building" for zombie sight.
func _wall(n: String, at: Vector3, size: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at + Vector3(0, size.y / 2, 0)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	mi.add_child(body)
	_city.add_child(mi)


## One row per wall type (city_building.gdshader `side`), each with brick and
## stucco at 7, 13 and 19 m. Same vertex data the Blender city build bakes:
## UV = metres (along, up), UV2 = (length, height), COLOR.rg = seeds.
func _build_facades() -> void:
	var rows := [[3, "SHOP STREET"], [2, "RESIDENTIAL STREET"], [1, "ALLEY"], [0, "BACK / YARD"], [4, "PARTY WALL (ghost signs)"]]
	var n := 0
	for r in rows.size():
		var side: int = rows[r][0]
		var mat := ShaderMaterial.new()
		mat.shader = BUILDING
		mat.set_shader_parameter("side", side)
		_facade_mats.append(mat)
		var z := 26.0 + r * 16.0
		_sign(rows[r][1], Vector3(-38, 0, z - 1.5), 1.4, HORIZONTAL_ALIGNMENT_RIGHT)
		var x := -36.0
		for brick in [true, false]:
			for h in [7.0, 13.0, 19.0]:
				n += 1
				var seed := fposmod(sin(n * 12.9898) * 43758.5453, 1.0)
				_facade(n, Vector3(x, 0, z), 10.0, h, seed, 0.3 if brick else 0.9, mat)
				_sign("%s %d m" % ["brick" if brick else "stucco", int(h)], Vector3(x + 5, 0, z - 1.0))
				x += 12.0
	var roof := ShaderMaterial.new()
	roof.shader = BUILDING
	roof.set_shader_parameter("is_roof", true)
	_facade_mats.append(roof)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(10, 10)
	mi.mesh = pm
	mi.material_override = roof
	mi.position = Vector3(40, 0.03, 26)
	_city.add_child(mi)
	_sign("ROOF", Vector3(40, 0, 20))


func _facade(n: int, at: Vector3, length: float, height: float, seed: float, seed2: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(0, 0), Vector2(length, 0), Vector2(length, height), Vector2(0, height)]
	for i in [0, 2, 1, 0, 3, 2]:
		var c: Vector2 = corners[i]
		st.set_normal(Vector3(0, 0, -1))  # faces the lab (north)
		st.set_uv(c)
		st.set_uv2(Vector2(length, height))
		st.set_color(Color(seed, seed2, 0.5, 1.0))
		st.add_vertex(Vector3(c.x, c.y, 0))
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = "Building_facade_%d" % n
	mi.mesh = mesh
	mi.position = at
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(length, height, 0.3)
	shape.position = Vector3(length / 2, height / 2, 0.15)
	body.add_child(shape)
	mi.add_child(body)
	_city.add_child(mi)


# ------------------------------------------------- stations (phase 3)

func _build_stations() -> void:
	_concrete = StandardMaterial3D.new()
	_concrete.albedo_color = Color(0.55, 0.54, 0.52)
	_concrete.roughness = 0.95
	# training dummies: no AI, shoot parts off (zombie_3d `dummy`)
	_sign("BODY PARTS", Vector3(-66, 0, -27), 1.4)
	_sign("shoot an arm or leg off. no legs = it crawls", Vector3(-62, 0, -13), 0.4)
	_post("reset the dummies", Vector3(-57, 0, -14), _reset_dummies)
	_dummies = Node3D.new()
	_dummies.name = "Dummies"
	# the surface wall: one panel per ImpactFx surface
	_sign("SURFACES", Vector3(-66, 0, -6), 1.4)
	for i in SURFACES.size():
		var z := -3.0 + i * 2.6
		var b := _box("Surface_" + SURFACES[i][0], Vector3(-66, 1.2, z), Vector3(0.3, 2.4, 2.2), SURFACES[i][1])
		b.set_meta("surface", SURFACES[i][0])
		_sign(SURFACES[i][0], Vector3(-64.6, 0, z))
	# zombie pen: low, thick walls you see over but they can't cross or reach
	# across; a tall block (a "Building", so it blocks their sight) to hide behind
	var pen := [Vector3(-90, 0, -61), Vector3(-90, 0, -39), Vector3(-101, 0, -50), Vector3(-79, 0, -50)]
	var sizes := [Vector3(24, 1.4, 2), Vector3(24, 1.4, 2), Vector3(2, 1.4, 20), Vector3(2, 1.4, 20)]
	for i in 4:
		_box("PenWall", pen[i] + Vector3(0, 0.7, 0), sizes[i], _concrete.albedo_color)
	_wall("Building_pen_hide", Vector3(-74, 0, -42), Vector3(3, 4, 3))
	# a platform to watch from (eye over the wall), up a 15 degree ramp from the north
	_box("PenStand", Vector3(-75.5, 0.6, -50), Vector3(3, 1.2, 4), _concrete.albedo_color)
	var a := deg_to_rad(15.0)
	var ramp := 1.2 / sin(a)
	_box("PenRamp", Vector3(-75.5, ramp / 2 * sin(a), -52 - ramp * cos(a) + ramp / 2 * cos(a)), Vector3(2, 0.2, ramp), _concrete.albedo_color, -a)
	_sign("ZOMBIE PEN", Vector3(-72, 0, -60), 1.4)
	_sign("watch from the platform. they chase what they see;\nhide behind the block and they search, then give up.\nCOMMANDER (ESC menu): these three are yours, you see what they see",
		Vector3(-71, 0, -57), 0.4)
	_post("reset the pen", Vector3(-72.5, 0, -54), _reset_pen)
	_sign("SURVIVORS: walk into one to recruit. E hands over a heavy gun. they shoot what you shoot", Vector3(50, 0, -9), 0.4)


func _reset_dummies() -> void:
	if _dummies.get_parent() == null:
		add_child(_dummies)
	for c in _dummies.get_children():
		c.queue_free()
	var v := [Z.Variant.STANDARD, Z.Variant.FAT, Z.Variant.MASTER]
	for i in 3:
		var z = Z.new()
		z.variant = v[i]
		z.dummy = true
		z.position = Vector3(-66, 0, -24 + i * 4)
		z.rotation.y = -PI / 2  # faces the walkway (+X)
		_dummies.add_child(z)


func _reset_pen() -> void:
	for z in _pen:
		if is_instance_valid(z):
			z.queue_free()
	_pen.clear()
	var cmd := get_node("Rig/Commander")
	var v := [Z.Variant.STANDARD, Z.Variant.FAST, Z.Variant.FAT]
	for i in 3:
		var z = Z.new()
		z.variant = v[i]
		z.position = Vector3(-94 + i * 4, 0, -50)
		cmd.add_zombie(z)  # the commander's horde: orderable, and its eyes
		_pen.append(z)


func _post(text: String, at: Vector3, action: Callable) -> void:
	var p := Post.new()
	p.text = text
	p.action = action
	p.collision_layer = 64  # viewmodel.INTERACT_LAYER: only the E ray sees it
	p.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.5, 1.3, 0.5)
	shape.position.y = 0.65
	p.add_child(shape)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.25, 1.2, 0.25)
	mi.mesh = bm
	mi.position.y = 0.6
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.75, 0.1)
	m.emission_enabled = true
	m.emission = Color(0.95, 0.75, 0.1)
	m.emission_energy_multiplier = 0.4  # findable at night
	mi.material_override = m
	p.add_child(mi)
	p.position = at
	_city.add_child(p)


## A solid box (StaticBody3D, layer 1) with a plain colour, under City.
func _box(n: String, center: Vector3, size: Vector3, color: Color, rot_x := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = n
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	mi.material_override = m
	body.add_child(mi)
	body.position = center
	body.rotation.x = rot_x
	_city.add_child(body)
	return body


# ------------------------------------------------------------ gym (phase 3)

func _build_gym() -> void:
	var grey := Color(0.62, 0.61, 0.58)
	# firing range: shoot west from the line at x = -55
	_sign("FIRING RANGE", Vector3(-56, 0, 36), 1.4)
	_box("RangeLine", Vector3(-55, 0.01, 42), Vector3(0.15, 0.02, 8), Color(0.9, 0.8, 0.1))
	for d: int in [5, 10, 20, 40]:
		for k in 3:  # three boards per distance, a body width apart
			var b := _box("Board", Vector3(-55 - d, 0.9, 39.5 + k * 2.5), Vector3(0.1, 1.8, 0.5), Color(0.8, 0.45, 0.15))
			b.set_meta("surface", "wood")
		_sign("%d m" % d, Vector3(-55 - d, 0, 46.5))
	# doorways in one wall, 2.1 m high, with a lintel to 3 m
	_sign("DOORWAYS", Vector3(-58, 0, 52), 1.4)
	var x := -100.0
	for w: float in [0.8, 0.9, 1.2, 2.0]:
		_box("DoorWall", Vector3(x + 1.5, 1.5, 54), Vector3(3, 3, 0.3), grey)
		x += 3.0
		_box("Lintel", Vector3(x + w / 2, 2.55, 54), Vector3(w, 0.9, 0.3), grey)
		_sign("%.1f m" % w, Vector3(x + w / 2, 0, 53))
		x += w
	_box("DoorWall", Vector3(x + 1.5, 1.5, 54), Vector3(3, 3, 0.3), grey)
	# stairs: six steps each, 0.35 m treads, rising south (+Z)
	_sign("STAIRS", Vector3(-58, 0, 60), 1.4)
	x = -98.0
	for h: float in [0.15, 0.2, 0.25, 0.3, 0.4]:
		for i in 6:
			var top := h * (i + 1)
			_box("Step", Vector3(x, top / 2, 60 + 0.35 * i + 0.175), Vector3(1.5, top, 0.35), grey)
		_sign("%.2f m steps" % h, Vector3(x, 0, 59))
		x += 4.0
	# slopes: 6 m ramps rising south
	_sign("SLOPES", Vector3(-58, 0, 70), 1.4)
	x = -98.0
	for deg: float in [10, 20, 30, 40, 50]:
		var a := deg_to_rad(deg)
		_box("Ramp", Vector3(x, 3.0 * sin(a), 70 + 3.0 * cos(a)), Vector3(2, 0.2, 6), grey, -a)
		_sign("%d deg" % int(deg), Vector3(x, 0, 69))
		x += 4.0
	# 50 m track, marked every 5 m, timed between the two end lines
	_sign("50 M TRACK", Vector3(-58, 0, 84), 1.4)
	for i in 11:
		var lx := -100.0 + i * 5.0
		_box("TrackMark", Vector3(lx, 0.01, 88), Vector3(0.12, 0.02, 3), Color.WHITE if i % 10 else Color(0.9, 0.8, 0.1))
		_sign("%d m" % (i * 5), Vector3(lx, 0, 90.2))
	_track_sign = Label3D.new()
	_track_sign.text = "RUN FROM ONE YELLOW LINE TO THE OTHER"
	_track_sign.font = UIStyle.font(UIStyle.FONT_MONO)
	_track_sign.font_size = 64
	_track_sign.pixel_size = 0.008
	_track_sign.outline_size = 12
	_track_sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_track_sign.position = Vector3(-75, 2.5, 88)
	_city.add_child(_track_sign)
	for end in [["W", -100.0], ["E", -50.0]]:
		var a := Area3D.new()
		a.collision_layer = 0
		a.collision_mask = 1  # the shooter's body
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = Vector3(0.3, 3, 3)
		a.add_child(shape)
		a.position = Vector3(end[1], 1.5, 88)
		a.body_entered.connect(_on_track_line.bind(end[0]))
		_city.add_child(a)


## Crossing one end line starts the clock; crossing the other stops it.
func _on_track_line(body: Node3D, end: String) -> void:
	if not body.is_in_group("shooter"):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if _track_t < 0.0 or _track_from == end:
		_track_t = now
		_track_from = end
		_track_sign.text = "GO"
		return
	var dt := now - _track_t
	_track_sign.text = "50 M IN %.2f S  =  %.1f M/S" % [dt, 50.0 / dt]
	_track_t = -1.0


# ------------------------------------------------------------------ zoo

## Every exhibit as [group, label, kind, arg]; _make(kind, arg) builds one. The
## zoo lays them out in rows, the stage (P) shows one at a time. Asset folders
## are listed, so a dropped-in .glb shows up in both.
## The sample street: the crop's own ground, buildings and roads under City (so
## the commander's navmesh covers it), its own street lights, and a Dressing
## named "Dressing" so the commander waits for it before baking.
func _build_dressing() -> void:
	var sample: Node3D = load("res://assets/city/sample_block.glb").instantiate()
	sample.name = "SampleBlock"
	sample.position = DRESS_AT - Vector3(6, 0, -12)
	_city.add_child(sample)
	_dress_lights = StreetLights.new()
	_dress_lights.name = "SampleLights"
	_dress_lights.roads = ^"../City/SampleBlock/Roads"
	add_child(_dress_lights)
	_dress = Dressing.new()
	_dress.name = "Dressing"
	_dress.city = ^"../City/SampleBlock"
	_dress.lights = ^"../SampleLights"
	add_child(_dress)
	_dress_rng.seed = 7
	_dress.generated.connect(_dress_label)


## K: REROLL, the zone switch, and how full the street is (Balance.DRESSING
## numbers, changed on this street's copy only).
func _build_dressing_panel() -> void:
	var v := VBoxContainer.new()
	_dress_panel = _modal(v, 320.0)
	_head(v, "DRESSING   [K] CLOSE")
	var reroll := Button.new()
	reroll.text = "REROLL"
	reroll.pressed.connect(_reroll)
	v.add_child(reroll)
	var zones := HBoxContainer.new()
	v.add_child(zones)
	for z in [["CALM", 0.0], ["MIXED", -1.0], ["WRECKED", 1.0]]:
		var b := Button.new()
		b.text = z[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_set_zone.bind(z[1]))
		zones.add_child(b)
	_dress_info = Label.new()
	_dress_info.theme_type_variation = "MicroLabel"
	v.add_child(_dress_info)
	_head(v, "HOW FULL")
	var T: Dictionary = _dress.tuning
	for row in [["dress_park_calm", "Parked cars (calm)", T.park_chance, "calm", 1.0],
			["dress_park_wreck", "Parked cars (wrecked)", T.park_chance, "wrecked", 1.0],
			["dress_bins", "Bins", T, "bin_chance", 1.0],
			["dress_bags", "Bags against walls", T, "wall_bag_chance", 1.0],
			["dress_back", "Alley spots used", T, "back_wall_chance", 1.0],
			["dress_weeds_calm", "Weeds per m (calm)", T.weeds_per_m, "calm", 2.0],
			["dress_weeds_wreck", "Weeds per m (wrecked)", T.weeds_per_m, "wrecked", 2.0],
			["dress_barricades", "Barricades (max)", T.scenes, "barricade", 8.0],
			["dress_burnt", "Burnt cars (max)", T.scenes, "burnt_car", 10.0],
			["dress_camps", "Camps (max)", T.scenes, "camp", 6.0]]:
		var d: Dictionary = row[2]
		var key: String = row[3]
		_slider(v, row[0], row[1], 0.0, row[4], float(d[key]), func(x: float) -> void:
			d[key] = x
			if _dress.done:
				_reroll(true))


## A new layout (new seed), or the same seed again after a change.
func _reroll(same := false) -> void:
	if not same:
		_dress_seed = _dress_rng.randi()
	elif _dress_seed == 0:
		_dress_seed = _dress._seed  # no REROLL yet: keep the street's first layout
	_dress.generate(_dress_seed)
	_dress_lights.rebuild()  # lamp states follow the new zones on the next physics frame
	get_node("Rig/Commander").rebake_nav()


## CALM 0 / MIXED -1 / WRECKED 1: the whole street reads that damage.
func _set_zone(v: float) -> void:
	Zones.override = v
	_reroll(true)


func _dress_label() -> void:
	if _dress_info:
		_dress_info.text = "seed %d · %d items · %d ms" % [_dress._seed,
				_dress.layout.size(), _dress.last_ms]


func _exit_tree() -> void:
	Zones.override = -1.0  # the switch must not leak into the next match


func _catalogue() -> Array:
	var out := [["CHARACTERS", "adventurer", "person", ["res://assets/characters/adventurer.glb", "CharacterArmature|", 1.0]]]
	for m in Npc.MODELS:
		out.append(["CHARACTERS", m[0].get_file().get_basename(), "person", m])
	for v in ZOMBIES.size():
		out.append(["CHARACTERS", "zombie, " + ZOMBIES[v], "zombie", v])
	for f: String in _glbs("res://assets/weapons"):
		out.append(["WEAPONS", f.get_file().get_basename(), "weapon", f])
	for s in StreetLight.State.size():
		if s != StreetLight.State.AUTO:
			out.append(["STREET LIGHTS", StreetLight.State.keys()[s].to_lower(), "light", s])
	# props: every model under assets/props/<category>, then the burnables again
	for cat in ["street", "vehicles", "nature"]:
		for f: String in _glbs("res://assets/props/" + cat):
			out.append([cat.to_upper(), f.get_file().get_basename(), "prop", [f, Prop3D.State.INTACT]])
	for st in [Prop3D.State.BURNT, Prop3D.State.BURNING]:
		for cat in ["vehicles", "street"]:
			for f: String in _glbs("res://assets/props/" + cat):
				if BURNS.any(func(b): return f.contains("/props/" + b)):
					out.append(["BURNT" if st == Prop3D.State.BURNT else "BURNING", f.get_file().get_basename(), "prop", [f, st]])
	# the city dressing (dressing.gd): what you can shove, weeds that bend, the scenes
	for id in ["bag", "bin", "cart"]:
		for f: String in Dressing.ITEMS[id].paths:
			out.append(["PUSHABLES", f.get_file().get_basename(), "pushable", [id, f]])
	for v in Dressing.TRASH:
		out.append(["PUSHABLES", "trash, " + v, "pushable", ["trash", "trash:" + v]])
	for f: String in Dressing.ITEMS.plant.paths:
		out.append(["PLANTS", f.get_file().get_basename(), "plants", f])
	for f in [Dressing.BARRICADE, Dressing.PILEUP, Dressing.BURNT_CAR, Dressing.CAMP, Dressing.BIN_TRASH, Dressing.DUMPSTER_TRASH]:
		out.append(["SCENES", f.get_file().get_basename(), "scene", f])
	out.append(["LOOT", "crate", "crate", null])  # the zoo's loot row is _reset_loot's
	for k in Pickup3D.Kind.size():
		out.append(["LOOT", Pickup3D.Kind.keys()[k].to_lower(), "pickup", k])
	return out


## One exhibit: [node, zoo row width (-1 = measure)]. Set-up that needs the
## tree (zombie skin, fitting a weapon to its pedestal) runs on ready.
func _make(kind: String, arg) -> Array:
	match kind:
		"person":  # idling on a turntable
			var model: Node3D = load(arg[0]).instantiate()
			model.scale = Vector3.ONE * arg[2]
			for ap: AnimationPlayer in model.find_children("*", "AnimationPlayer", true, false):
				if ap.has_animation(arg[1] + "Idle"):
					ap.play(arg[1] + "Idle")
			return [_spinner(model), 2.0]
		"zombie":
			var zb = ZombieBody.new()
			zb.ready.connect(_skin_zombie.bind(zb, arg))
			return [_spinner(zb), 2.0]
		"weapon":  # on a pedestal
			var holder := Node3D.new()
			_pedestal(holder)
			var model: Node3D = load(arg).instantiate()
			holder.add_child(model)
			model.ready.connect(_fit.bind(model, WEAPON_LEN.get(arg.get_file().get_basename(), 0.8), Vector3(0, 1.0, 0)))
			return [holder, 1.6]
		"light":  # arm pointing along the row
			var lamp = StreetLight.new()
			lamp.state = arg
			lamp.rotation.y = PI / 2
			return [lamp, 6.0]
		"prop":
			return [_prop(arg[0], arg[1]), -1.0]
		"crate":
			return [Crate.new(), 2.0]
		"pushable":  # shove it, shoot it
			return [_dress.make_node({id = arg[0], path = arg[1], xform = Transform3D(), state = 0}), 2.0]
		"plants":  # a patch of five, bends when walked through or shot near
			var pl = Plants.new()
			for off in [Vector3(-0.6, 0, -0.6), Vector3(0.6, 0, -0.5), Vector3.ZERO, Vector3(-0.5, 0, 0.6), Vector3(0.6, 0, 0.6)]:
				pl.add(load(arg), Transform3D(Basis(Vector3.UP, off.x * 3.0 + off.z), off))
			pl.ready.connect(pl.build)
			return [pl, 4.0]
		"scene":  # a dressing scene template, rolled as if wrecked
			return [_dress.preview_scene(arg, 1), -1.0]
		"pickup":
			var p = Pickup3D.new()
			p.kind = arg
			p.position.y = 0.05
			return [p, 2.0]
	return []


func _skin_zombie(zb: Node3D, variant: int) -> void:
	zb.setup(zb, variant)
	zb.set_hittable(false)


func _build_zoo() -> void:
	var groups := {}  # group -> [node, width, label], in catalogue order
	for e in _cat:
		if e[0] != "LOOT":
			groups.get_or_add(e[0], []).append(_make(e[2], e[3]) + [e[1]])
	var z := -40.0
	for g: String in groups:
		if ZOO_Z.has(g):
			_row(g, ZOO_Z[g], groups[g])
		else:
			z = _row(g, z, groups[g]) - 10.0


## One assets/props model in the given state.
func _prop(path: String, st: int) -> Node3D:
	var p = Prop3D.new()
	var base := path.get_file().get_basename()
	var vehicle := path.contains("/vehicles/")
	p.surface = "metal" if vehicle else SURFACE.get(base, "metal")
	p.solid = not path.contains("/nature/")
	p.state = st
	p.model = load(path)
	if vehicle:
		p.rotation.y = PI / 2  # side on
	return p


## Lays out [node, width (-1 = measure), label] in lines of at most ROW_W
## metres, each line centred on x = 0 (rows run north, toward -Z). Returns the
## z of the last line used.
func _row(title: String, z: float, items: Array) -> float:
	var z0 := z
	var sized := []  # [node, width, depth, label]
	for it in items:
		var node: Node3D = it[0]
		_city.add_child(node)
		var w: float = it[1]
		var d := 2.0
		if w < 0.0:  # a Prop3D: its bounds, turned with it
			var box := _bounds(node)
			w = box.size.x
			d = box.size.z
		sized.append([node, w, d, it[2]])
	var lines := [[]]
	var lw := 0.0
	for it in sized:
		if lw + it[1] > ROW_W and not lines[-1].is_empty():
			lines.append([])
			lw = 0.0
		lines[-1].append(it)
		lw += it[1] + 1.5
	var left := ROW_W / 2
	for line in lines:
		var width := -1.5
		var depth := 0.0
		for it in line:
			width += it[1] + 1.5
			depth = maxf(depth, it[2])
		var x := -width / 2
		left = minf(left, x)
		for it in line:
			it[0].position += Vector3(x + it[1] / 2, 0, z)
			_sign(it[3], Vector3(x + it[1] / 2, 0, z + it[2] / 2 + 0.8))
			x += it[1] + 1.5
		if line != lines[-1]:
			z -= depth + 4.0
		else:
			z -= depth
	_sign(title, Vector3(left - 1.5, 0, z0), 1.4, HORIZONTAL_ALIGNMENT_RIGHT)
	return z


func _bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for m: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = (n.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		b = Transform3D(n.basis, Vector3.ZERO) * b
		box = b if first else box.merge(b)
		first = false
	return box


func _spinner(model: Node3D) -> Node3D:
	var holder := Node3D.new()
	holder.add_child(model)
	_spin.append(holder)
	return holder


func _pedestal(holder: Node3D) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.2, 1.0, 0.6)
	mi.mesh = bm
	mi.position.y = 0.5
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = bm.size
	body.add_child(shape)
	mi.add_child(body)
	holder.add_child(mi)


## Scale `model` so its longest side is `length` m and stand it at `at`.
func _fit(model: Node3D, length: float, at: Vector3) -> void:
	var box := _bounds(model)
	var longest := maxf(box.size.x, maxf(box.size.y, box.size.z))
	if longest <= 0.0:
		return
	if box.size.z > box.size.x:
		model.rotation.y += PI / 2  # side on to the viewer, not end on
	model.scale *= length / longest
	box = _bounds(model)
	model.position = at - Vector3(box.get_center().x, box.position.y, box.get_center().z)


func _glbs(dir: String) -> Array:
	var out := []
	for f in ResourceLoader.list_directory(dir):
		if f.ends_with(".glb"):
			out.append(dir.path_join(f))
	return out


func _sign(t: String, at: Vector3, size := 0.6, align := HORIZONTAL_ALIGNMENT_CENTER, parent: Node = null) -> Label3D:
	var l := Label3D.new()
	l.text = t.to_upper()
	l.font = UIStyle.font(UIStyle.FONT_MONO)
	l.font_size = 64
	l.pixel_size = size / 160.0
	l.outline_size = 12
	l.horizontal_alignment = align
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y  # readable from any side
	l.position = at + Vector3(0, 0.3 if size < 1.0 else 0.8, 0)
	(parent if parent else _city).add_child(l)
	return l


# ---------------------------------------------------------------- stage

## A bare turntable south-east of the hall; P opens the picker (the same
## catalogue the zoo is built from).
func _build_stage() -> void:
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 3.0
	cm.bottom_radius = 3.0
	cm.height = 0.02
	disc.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.18, 0.18, 0.2)
	m.roughness = 0.8
	disc.material_override = m
	disc.position = STAGE + Vector3(0, 0.01, 0)
	_city.add_child(disc)
	_turntable = Node3D.new()
	_turntable.name = "Turntable"
	_turntable.position = STAGE
	add_child(_turntable)
	_stage_sign = _sign("press P to pick an asset", STAGE + Vector3(0, 0, 3.6))
	var lamp := StandardMaterial3D.new()
	lamp.emission_enabled = true
	lamp.emission = Color(1, 0.95, 0.85)
	lamp.emission_energy_multiplier = 3.0
	for s in SPOTS:
		var l := SpotLight3D.new()
		l.visible = false
		l.shadow_enabled = true
		l.spot_angle = 22.0
		var head := MeshInstance3D.new()  # the lamp, so you see where it is
		var bm := BoxMesh.new()
		bm.size = Vector3(0.18, 0.18, 0.3)
		head.mesh = bm
		head.material_override = lamp
		head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		l.add_child(head)
		add_child(l)
		_spots.append(l)
	_spots[ORBIT].light_color = Color(1, 0.8, 0.55)
	_spots[SWEEP].light_color = Color(0.8, 0.88, 1)
	_spots[SWEEP].spot_angle = 10.0
	_place_spots()

	var v := VBoxContainer.new()
	_picker = _modal(v, 460.0)
	_head(v, "STAGE   [P] CLOSE")
	var spin := Button.new()
	spin.text = "SPIN: ON"
	spin.pressed.connect(func() -> void:
		_stage_spin = not _stage_spin
		spin.text = "SPIN: " + ("ON" if _stage_spin else "OFF"))
	v.add_child(spin)
	_head(v, "SPOTLIGHTS")
	var grid := _grid(v)
	var toggles := []
	for i in SPOTS.size():
		if i == ORBIT:
			_head(v, "MOVING LIGHTS")
			grid = _grid(v)
		var b := Button.new()
		b.text = SPOTS[i][0]
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggled.connect(_spots[i].set_visible)
		grid.add_child(b)
		toggles.append(b)
	var off := Button.new()
	off.text = "ALL LIGHTS OFF"
	off.pressed.connect(func() -> void:
		for t: Button in toggles:
			t.button_pressed = false)
	v.add_child(off)
	_slider(v, "spot", "Spot strength", 0.0, 40.0, 8.0, func(x: float) -> void:
		for s: SpotLight3D in _spots:
			s.light_energy = x)
	var picked := ButtonGroup.new()  # the shown exhibit stays highlighted
	for i in _cat.size():
		var e: Array = _cat[i]
		if i == 0 or e[0] != _cat[i - 1][0]:
			_head(v, e[0])
			grid = _grid(v)
		var b := Button.new()
		b.text = e[1]
		b.tooltip_text = e[1]
		b.clip_text = true
		b.toggle_mode = true
		b.button_group = picked
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_show.bind(i))
		grid.add_child(b)


## Catalogue entry i alone on the turntable, centred; walks you over if you're
## elsewhere in the hall.
func _show(i: int) -> void:
	for c in _turntable.get_children():
		c.queue_free()
	var node: Node3D = _make(_cat[i][2], _cat[i][3])[0]
	_spin.erase(node)  # the turntable does the spinning (SPIN toggle)
	_turntable.add_child(node)
	for rb in node.find_children("*", "RigidBody3D", true, false) + ([node] if node is RigidBody3D else []):
		rb.freeze = true  # the turntable moves it, not physics
	var box := _bounds(node)
	node.position -= Vector3(box.get_center().x, 0, box.get_center().z)
	_stage_sign.text = _cat[i][1].to_upper()
	# the ring clears the exhibit as it spins (a bus would swallow a 5 m ring)
	var r := Vector2(box.size.x, box.size.z).length() / 2.0
	_spot_k = maxf(1.0, (r + 1.5) / 5.0)
	_spot_mid = node.position.y + box.get_center().y
	_place_spots()
	var d := _player.global_position.distance_to(STAGE)
	if d > 15.0 * _spot_k or d < r + 3.0:  # elsewhere in the hall, or too close to see it whole
		go("STAGE")
		_player.global_position = STAGE + Vector3(0, 0, 8.0 * _spot_k)


## Spots at their SPOTS offsets scaled by _spot_k, aimed at the exhibit.
func _place_spots() -> void:
	for i in _spots.size():
		var s: SpotLight3D = _spots[i]
		s.spot_range = 15.0 * _spot_k
		s.global_position = STAGE + SPOTS[i][1] * _spot_k
		_aim(s, Vector3.ZERO)


func _aim(s: SpotLight3D, offset: Vector3) -> void:
	s.look_at(STAGE + Vector3(0, _spot_mid, 0) + offset)


func _grid(v: Control) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	v.add_child(g)
	return g


# -------------------------------------------------------- lighting lab

func _lookdev_stand(at: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "LookdevStand"
	var post := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = 0.03
	cm.height = 1.3
	post.mesh = cm
	post.position.y = 0.65
	root.add_child(post)
	for i in 2:  # 18% grey (linear) and chrome
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.15
		sm.height = 0.3
		ball.mesh = sm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.46, 0.46, 0.46) if i == 0 else Color.WHITE
		m.metallic = 0.0 if i == 0 else 1.0
		m.roughness = 0.6 if i == 0 else 0.03
		ball.material_override = m
		ball.position = Vector3(-0.2 + i * 0.4, 1.45, 0)
		root.add_child(ball)
	for i in CHART.size():
		var patch := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.1, 0.1, 0.02)
		patch.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(CHART[i])
		m.roughness = 0.9
		patch.material_override = m
		patch.position = Vector3(-0.275 + (i % 6) * 0.11, 1.15 - (i / 6) * 0.11, 0.05)
		root.add_child(patch)
	root.position = at
	_grabbable(root, Vector3(0.8, 1.7, 0.4))
	add_child(root)
	return root


func _add_light(kind: String) -> void:
	var at := _ahead(3.0)
	var root
	match kind:
		"lamp":
			root = Node3D.new()
			var pole := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.03
			cm.bottom_radius = 0.04
			cm.height = 2.2
			pole.mesh = cm
			pole.position.y = 1.1
			root.add_child(pole)
			var bulb := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.08
			sm.height = 0.16
			bulb.mesh = sm
			var m := StandardMaterial3D.new()
			m.emission_enabled = true
			m.emission = Color(1, 0.8, 0.55)
			m.emission_energy_multiplier = 4.0
			bulb.material_override = m
			bulb.position.y = 2.25
			root.add_child(bulb)
			var light := OmniLight3D.new()
			light.set_script(Flicker)
			light.light_color = Color(1, 0.8, 0.55)
			light.light_energy = 3.0
			light.omni_range = 10.0
			light.shadow_enabled = true
			light.shimmer = 0.35
			light.dip_chance = 1.2
			light.position.y = 2.25
			root.add_child(light)
		"fire":
			root = Prop3D.new()
			root.state = Prop3D.State.BURNING
			root.model = load("res://assets/props/street/barrel.glb")
		"street":
			root = StreetLight.new()
			root.state = StreetLight.State.WORKING
			root.rotation.y = PI / 2
		"stand":
			_lookdev_stand(at)
			return
	root.position = at
	_grabbable(root, Vector3(0.8, 2.0, 0.8))
	add_child(root)


## An Area3D on GRAB_LAYER so G's ray can find it (bullets and bodies ignore it).
func _grabbable(root: Node3D, size: Vector3) -> void:
	var a := Area3D.new()
	a.collision_layer = GRAB_LAYER
	a.collision_mask = 0
	a.monitoring = false
	a.set_meta("grab_root", root)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	shape.position.y = size.y / 2
	a.add_child(shape)
	root.add_child(a)


func _ahead(dist: float) -> Vector3:
	var cam := get_viewport().get_camera_3d()
	var fwd := -cam.global_basis.z
	fwd.y = 0.0
	var p := cam.global_position + fwd.normalized() * dist
	return Vector3(p.x, 0.0, p.z)


func _grab() -> void:
	if _carry:
		_carry = null
		return
	var cam := get_viewport().get_camera_3d()
	var q := PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position - cam.global_basis.z * 8.0, GRAB_LAYER)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty() and hit.collider.has_meta("grab_root"):
		_carry = hit.collider.get_meta("grab_root")


func _process(delta: float) -> void:
	for s in _spin:
		s.rotation.y += 0.35 * delta
	if _stage_spin:
		_turntable.rotation.y += 0.35 * delta
	var t := Time.get_ticks_msec() / 1000.0
	if _spots[ORBIT].visible:  # once round every 8 s
		var a := t * TAU / 8.0
		_spots[ORBIT].global_position = STAGE + Vector3(sin(a) * 5.0, 3.0, cos(a) * 5.0) * _spot_k
		_aim(_spots[ORBIT], Vector3.ZERO)
	if _spots[SWEEP].visible:  # beam wanders across the floor and over the exhibit
		_aim(_spots[SWEEP], Vector3(sin(t * 0.9) * 4.0 * _spot_k, -_spot_mid, cos(t * 0.37) * 2.0 * _spot_k))
	if is_instance_valid(_carry):
		_carry.global_position = _ahead(2.5)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if get_node("Rig/Commander").active:
		return
	match (event as InputEventKey).keycode:
		KEY_G:
			_grab()
		KEY_L:
			_toggle(_panel)
		KEY_P:
			_toggle(_picker)
		KEY_K:
			_toggle(_dress_panel)


## Opens one panel (closing the others) or closes it.
func _toggle(open: CanvasLayer) -> void:
	open.visible = not open.visible
	for other in [_panel, _picker, _dress_panel]:
		if other != open:
			other.visible = false
	_free_mouse(open.visible)


## Sliders need the cursor: free it like the old ESC did; clicking the world
## (unhandled LMB) captures it again (test_player.gd).
func _free_mouse(on: bool) -> void:
	_player.set("_mouse_freed", on)
	if on:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## A hidden, scrolling side panel holding `v` (the L and P panels).
func _modal(v: VBoxContainer, width: float) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 8
	layer.visible = false
	add_child(layer)
	var box := PanelContainer.new()
	box.theme = get_window().theme
	box.theme_type_variation = "ModalPanel"
	box.position = Vector2(14, 14)
	box.custom_minimum_size = Vector2(width, 0)
	layer.add_child(box)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(width, 640)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	return layer


func _build_panel() -> void:
	var v := VBoxContainer.new()
	_panel = _modal(v, 300.0)

	_head(v, "LIGHT   [L] CLOSE")
	var presets := HBoxContainer.new()
	v.add_child(presets)
	for p in ["NIGHT", "TORCH", "DAY"]:
		var b := Button.new()
		b.text = p
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_preset.bind(p))
		presets.add_child(b)
	_slider(v, "sun", "Sun strength", 0.0, 3.0, 0.0, func(x: float) -> void:
		_sun.light_energy = x
		_sun.visible = x > 0.0)
	_slider(v, "sun_h", "Sun height (deg)", 2.0, 90.0, 45.0, func(x: float) -> void: _sun.rotation_degrees.x = -x)
	_slider(v, "sun_d", "Sun direction (deg)", 0.0, 360.0, 30.0, func(x: float) -> void: _sun.rotation_degrees.y = x)
	_slider(v, "moon", "Moon strength", 0.0, 1.0, 0.08, func(x: float) -> void:
		var m := _moon()
		if m:
			m.light_energy = x)
	_slider(v, "amb", "Ambient", 0.0, 1.5, _env.ambient_light_energy, func(x: float) -> void: _env.ambient_light_energy = x)
	_slider(v, "fog", "Haze (distance fog)", 0.0, 0.1, _env.fog_density, func(x: float) -> void:
		_env.fog_density = x
		_env.fog_enabled = x > 0.0)
	_slider(v, "mist", "Mist (volumetric)", 0.0, 0.1, _env.volumetric_fog_density, func(x: float) -> void:
		_env.volumetric_fog_density = x
		_env.volumetric_fog_enabled = x > 0.0)

	_head(v, "ADD A LIGHT   [G] GRAB / DROP")
	for k in [["lamp", "FLICKERING LAMP"], ["fire", "FIRE"], ["street", "STREET LIGHT"], ["stand", "GREY + CHROME BALL, CHART"]]:
		var b := Button.new()
		b.text = k[1]
		b.pressed.connect(_add_light.bind(k[0]))
		v.add_child(b)

	_head(v, "FACADES (city_building shader)")
	_slider(v, "lit", "Lit windows", 0.0, 1.0, 0.26, _facade_param.bind("lit_windows"))
	_slider(v, "wglow", "Window glow", 0.0, 10.0, 3.5, _facade_param.bind("window_glow"))
	_slider(v, "sglow", "Shop glow", 0.0, 6.0, 1.8, _facade_param.bind("shop_glow"))
	_slider(v, "signg", "Sign glow", 0.0, 6.0, 2.2, _facade_param.bind("sign_glow"))
	_slider(v, "shop", "Shop chance", 0.0, 1.0, 0.35, _facade_param.bind("shop_chance"))

	_head(v, "LOOT")
	var reset := Button.new()
	reset.text = "RESET CRATES + LOOT"
	reset.pressed.connect(_reset_loot)
	v.add_child(reset)


func _head(v: Control, t: String) -> void:
	var l := Label.new()
	l.text = t
	l.theme_type_variation = "MicroLabel"
	l.add_theme_color_override("font_color", UIStyle.INFECTION)
	v.add_child(MenuWidgets.spacer(6.0))
	v.add_child(l)


func _slider(v: Control, key: String, label: String, lo: float, hi: float, val: float, cb: Callable) -> void:
	var l := Label.new()
	l.theme_type_variation = "MicroLabel"
	v.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = (hi - lo) / 200.0
	s.value_changed.connect(func(x: float) -> void:
		l.text = "%s: %.3f" % [label, x]
		cb.call(x))
	v.add_child(s)
	_sliders[key] = s
	s.value = val
	l.text = "%s: %.3f" % [label, val]
	cb.call(val)


func _facade_param(x: float, param: String) -> void:
	for m in _facade_mats:
		m.set_shader_parameter(param, x)


func _moon() -> DirectionalLight3D:
	return get_node_or_null("Rig/Moon")


func _preset(p: String) -> void:
	var day := p == "DAY"
	_env.background_color = Color(0.45, 0.58, 0.75) if day else Color(0.008, 0.011, 0.02)
	_env.ambient_light_color = Color(0.62, 0.66, 0.75) if day else Color(0.09, 0.11, 0.17)
	_hud.set("adapt_gain", 1.0 if day else 2.0)  # no "eyes adjusting" in daylight
	_player.set("flashlight_enabled", not day)
	_sliders.sun.value = 1.3 if day else 0.0
	_sliders.moon.value = 0.08 if p == "NIGHT" else 0.0
	_sliders.amb.value = {NIGHT = 0.04, TORCH = 0.0, DAY = 0.5}[p]
	_sliders.fog.value = 0.0 if day else 0.022
	_sliders.mist.value = 0.0 if day else 0.05


# ------------------------------------------------------- ESC menu: Go to

func areas() -> Array:
	return AREAS.keys()


func go(area: String) -> void:
	var a: Array = AREAS[area]
	_player.global_position = a[0]
	_player.set("aim_yaw", a[1])
	_player.rotation.y = a[1]
