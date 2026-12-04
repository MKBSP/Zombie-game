extends Node3D
## The city dressing: cars, street furniture, trash, plants and small scenes,
## placed by rules from the match seed when a match starts. Same seed, same
## layout on every machine, so the layout itself is never sent. Spec:
## docs/superpowers/specs/2026-12-04-map-dressing-design.md.
##
## Match start: _ready picks the seed (a new one every single-player match;
## online the server's) and seeds the calm / wrecked zones (zones.gd) before
## the street lights roll their states. Two physics frames later (lamps placed)
## it generates, and the commander waits for `generated` before baking the
## navmesh, so solid items are carved out of it.
##
## generate(): each pass decides with its own rng, raycasts only the static map
## and keeps overlap in its own grid (a body added this frame isn't in the
## physics space yet); then _spawn builds every node. Numbers: Balance.DRESSING.
## Checked headless by test/test_dressing.gd.

const Zones := preload("res://scripts/3d/zones.gd")
const Spots := preload("res://scripts/3d/dressing_spots.gd")
const Lights := preload("res://scripts/3d/street_lights.gd")
const Prop3D := preload("res://scripts/3d/prop_3d.gd")
const Pushable := preload("res://scripts/3d/pushable_3d.gd")
const Npc := preload("res://scripts/3d/npc_3d.gd")
const LootScatter := preload("res://scripts/3d/loot_scatter.gd")
const Plants := preload("res://scripts/3d/plants.gd")
const B := preload("res://scripts/balance.gd")

const OCC := 0.25  # occupancy grid cell (m)
const BARRICADE := "res://scenes/dressing/barricade.tscn"
const PILEUP := "res://scenes/dressing/pileup.tscn"
const BURNT_CAR := "res://scenes/dressing/burnt_car.tscn"
const CAMP := "res://scenes/dressing/camp.tscn"
const BIN_TRASH := "res://scenes/dressing/bin_trash.tscn"
const DUMPSTER_TRASH := "res://scenes/dressing/dumpster_trash.tscn"
## Loose trash, made in code (stand-ins): mesh, colour, hit surface.
const TRASH := {
	can = {color = Color(0.62, 0.1, 0.08), surface = "metal"},
	bottle = {color = Color(0.16, 0.36, 0.18), surface = "glass"},
	paper = {color = Color(0.78, 0.76, 0.68), surface = "ground"},
	cardboard = {color = Color(0.45, 0.32, 0.18), surface = "wood"},
}
const SOLID := 1   # an item (or a lamp / spawn keep-clear)
const LANE := 2    # a vehicle's free lane: nothing may be placed on it

## id -> models, how it behaves (solid Prop3D / static = Prop3D you walk
## through / shared or decorative Pushable3D / bendable plant), hit surface,
## and gameplay kind (also a group).
const ITEMS := {
	car = {paths = ["res://assets/props/vehicles/car_sedan.glb", "res://assets/props/vehicles/car_sedan_b.glb",
			"res://assets/props/vehicles/car_hatchback.glb", "res://assets/props/vehicles/car_taxi.glb",
			"res://assets/props/vehicles/suv.glb", "res://assets/props/vehicles/pickup_truck.glb"],
			body = "solid", surface = "metal", kind = "car"},
	big_vehicle = {paths = ["res://assets/props/vehicles/bus.glb", "res://assets/props/vehicles/delivery_truck.glb"],
			body = "solid", surface = "metal", kind = "car"},
	police = {paths = ["res://assets/props/vehicles/car_police.glb"], body = "solid", surface = "metal", kind = "car"},
	dumpster = {paths = ["res://assets/props/street/dumpster.glb"], body = "solid", surface = "metal", kind = "dumpster"},
	barrier = {paths = ["res://assets/props/street/construction_barrier.glb", "res://assets/props/street/traffic_barrier.glb",
			"res://assets/props/street/traffic_barrier_b.glb", "res://assets/props/street/plastic_barrier.glb"],
			body = "solid", surface = "metal", kind = "barrier"},
	container = {paths = ["res://assets/props/street/container_green.glb"], body = "solid", surface = "metal", kind = "container"},
	cone = {paths = ["res://assets/props/street/traffic_cone.glb"], body = "solid", surface = "ground", kind = "cone"},
	pallet = {paths = ["res://assets/props/street/pallet.glb"], body = "solid", surface = "wood", kind = "pallet"},
	block = {paths = ["res://assets/props/street/cinder_block.glb"], body = "solid", surface = "wall", kind = "block"},
	tyres = {paths = ["res://assets/props/street/wheels_stack.glb"], body = "solid", surface = "ground", kind = "tyres"},
	couch = {paths = ["res://assets/props/street/damaged_couch.glb"], body = "solid", surface = "ground", kind = "couch"},
	barrel = {paths = ["res://assets/props/street/barrel.glb"], body = "solid", surface = "metal", kind = "barrel"},
	hydrant = {paths = ["res://assets/props/street/fire_hydrant.glb"], body = "solid", surface = "metal", kind = "hydrant"},
	dead_tree = {paths = ["res://assets/props/nature/dead_tree.glb", "res://assets/props/nature/dead_tree_b.glb"],
			body = "static", surface = "wood", kind = "tree"},  # no collider: its bounds are the whole canopy
	bin = {paths = ["res://assets/props/street/trash_can.glb"], body = "shared", surface = "metal", kind = "bin"},
	bag = {paths = ["res://assets/props/street/trash_bag.glb", "res://assets/props/street/trash_bags.glb"],
			body = "shared", surface = "ground", kind = "bag"},
	cart = {paths = ["res://assets/props/street/shopping_cart.glb"], body = "shared", surface = "metal", kind = "cart"},
	plant = {paths = ["res://assets/props/nature/grass.glb", "res://assets/props/nature/grass_wispy.glb",
			"res://assets/props/nature/tall_grass.glb", "res://assets/props/nature/fern.glb",
			"res://assets/props/nature/plant_big.glb", "res://assets/props/nature/bush.glb"],
			body = "plant", surface = "ground", kind = "plant"},
	trash = {paths = ["trash:can", "trash:bottle", "trash:paper", "trash:cardboard"],
			body = "decor", surface = "ground", kind = "trash"},
}

signal generated

@export var city: NodePath = ^"../City"
@export var lights: NodePath = ^"../StreetLights"
## Kept clear of anything (the shooter's start); the commander's horde spawn is
## added by itself. Fixed points only: live positions would differ per machine.
@export var avoid: Array[Vector3] = []

var done := false
var last_ms := 0
var tuning: Dictionary = B.DRESSING.duplicate(true)
## One entry per placed item, in placement order: {id, path, xform, state},
## plus `lane` (parked vehicles) or `scene` (template file) when it has one.
## state: Prop3D.State for solid items; 1 = tipped over for a pushable.
var layout: Array[Dictionary] = []
## Every scene template placed: {path, xform}.
var scenes: Array[Dictionary] = []

var _seed := 0
var _space: PhysicsDirectSpaceState3D
var _tris := PackedVector3Array()   # road triangles, world space
var _uvs := PackedVector2Array()
var _main := {}                     # first-vertex index of each main-street (roads_secondary) triangle
var _rect := Rect2()                # the roads' extent (XZ)
var _grid := {}                     # distance to the nearest street surface (Spots.street_grid)
var _occ := {}                      # Vector2i (OCC cells) -> SOLID or LANE

static var _sizes := {}             # model path -> mesh bounds in model space
static var _templates := {}         # scene template path -> its settings and slots
static var _trash_meshes := {}


func _ready() -> void:
	_read_map()
	var gs := get_node_or_null("/root/GameState")
	if gs and not gs.multiplayer_active:
		gs.world_seed = tuning.force_seed if tuning.force_seed != 0 else randi()
	var seed_: int = gs.world_seed if gs else tuning.force_seed
	Zones.setup(seed_, _rect, tuning.wrecked_share)
	await get_tree().physics_frame  # the street lights place their lamps on the first one
	await get_tree().physics_frame
	generate(seed_)


func generate(seed_: int) -> void:
	var t0 := Time.get_ticks_msec()
	done = false
	for c in get_children():
		remove_child(c)
		c.free()
	layout.clear()
	scenes.clear()
	_occ.clear()
	_seed = seed_
	Zones.setup(seed_, _rect, tuning.wrecked_share)  # the seed decides the zones too (lamps: rebuild after)
	_space = get_world_3d().direct_space_state
	var lamps: Array[Vector3] = []
	var ln := get_node_or_null(lights)
	if ln:
		for l in ln.get_children():
			if l is Node3D:
				lamps.append(l.global_position)
	for l in lamps:
		_claim_circle(l, tuning.lamp_clear_m)
	if ln:
		for l in ln.get_children():
			_claim_poles(l)
	for p in _avoid_points():
		_claim_circle(p, tuning.spawn_clear_m)
	# shooters (layer 1) out of every ray while deciding: online, each machine
	# has its players somewhere else, and nothing should land on someone's head
	var hidden := []
	for b in get_tree().get_nodes_in_group("shooter"):
		if b is CollisionObject3D:
			hidden.append([b, b.collision_layer])
			b.collision_layer = 0
	_scenes(_rng("scenes"))
	_cars(_rng("cars"))
	_kerb(_rng("kerb"))
	_wall_front(_rng("wall_front"))
	_back_wall(_rng("back_wall"))
	_yard(_rng("yard"))
	_weeds(_rng("weeds"))
	for h in hidden:
		h[0].collision_layer = h[1]
	var plants := Plants.new()
	plants.name = "Plants"
	add_child(plants)
	for e in layout:
		if ITEMS[e.id].body == "plant":
			plants.add(load(e.path), global_transform.affine_inverse() * e.xform)
		else:
			_spawn(e)
	plants.build()
	done = true
	last_ms = Time.get_ticks_msec() - t0
	generated.emit()


# --- passes --------------------------------------------------------------------

## Dead cars in the parking slots: straight at the kerb when calm; when
## wrecked, sometimes angled toward the middle, burnt or burning. Beside every
## vehicle a lane_m strip stays free of anything solid, so every road keeps a
## lane (a bus fits only where the slot across from it is empty).
func _cars(rng: RandomNumberGenerator) -> void:
	var T := tuning
	for s in Spots.parking(_tris, _uvs, T.park_spacing_m, T.park_inset_m):
		var wrecked := Zones.is_wrecked(s.pos)
		if rng.randf() >= T.park_chance["wrecked" if wrecked else "calm"]:
			continue
		var id := "big_vehicle" if _main.has(s.tri) and rng.randf() < T.big_vehicle_chance else "car"
		var path := _pick(id, rng)
		var box := _size(path)
		var ang := 0.0
		if wrecked and rng.randf() < T.angled_chance:
			ang = deg_to_rad(rng.randf_range(10.0, 35.0)) * (1.0 if rng.randf() < 0.5 else -1.0)
		var flip := PI if rng.randf() < 0.5 else 0.0
		var state := _wreck_state(rng, wrecked)
		var ext := _across(box, ang)
		var kerb: Vector3 = s.pos + s.out * T.park_inset_m
		var yaw := atan2(s.along.x, s.along.z) + ang + flip
		var x := Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)
		var mid := x.basis * Vector3(box.get_center().x, 0, box.get_center().z)  # model origin vs its middle
		x.origin = kerb - s.out * (ext + 0.15) - mid
		if _in_junction(x, box, 0.3):
			continue  # its slot is clear, but its nose would stick into a crossing road
		var lane := {pos = kerb - s.out * (2.0 * ext + 0.15), into = -s.out, along = s.along,
				half_len = box.size.z / 2.0 * cos(ang) + box.size.x / 2.0 * absf(sin(ang)), width = T.lane_m}
		_try(id, path, x.origin, yaw, state, 0.3, lane)


## Kerb furniture 0.6 m behind the kerb: carts on the main street, bins with
## trash around them (bin_trash.tscn), hydrants, the odd couch where it's wrecked.
func _kerb(rng: RandomNumberGenerator) -> void:
	var T := tuning
	for s in _kerb_spots():
		var wrecked := Zones.is_wrecked(s.pos)
		var face := atan2(-s.out.x, -s.out.z)  # facing the road
		var id := ""
		if s.main and rng.randf() < T.cart_chance:
			id = "cart"
		elif rng.randf() < T.bin_chance:
			id = "bin"
		elif rng.randf() < T.hydrant_chance:
			id = "hydrant"
		elif wrecked and rng.randf() < T.couch_chance:
			id = "couch"
		if id == "":
			continue
		if id == "bin":  # a bin comes with trash around it (tipped over where it's wrecked)
			place_scene(BIN_TRASH, Transform3D(Basis(Vector3.UP, atan2(s.out.x, s.out.z)), s.pos), rng)
		else:
			_try(id, _pick(id, rng), s.pos, face + rng.randf_range(-0.3, 0.3), 0, 0.1)


## Piles of 1-3 trash bags against the building behind a kerb spot.
func _wall_front(rng: RandomNumberGenerator) -> void:
	for s in _kerb_spots():
		if rng.randf() >= tuning.wall_bag_chance:
			continue
		var w := Npc.wall_spot(_space, s.pos + s.out * 1.5, 4.0)
		if w == Vector3.INF:
			continue
		var along := Vector3(-s.out.z, 0.0, s.out.x)
		var n := rng.randi_range(1, 3)
		for i in n:
			var p := w + along * (i - (n - 1) / 2.0) * 0.65 + Vector3(rng.randf_range(-0.1, 0.1), 0, rng.randf_range(-0.1, 0.1))
			_try("bag", _pick("bag", rng), p, rng.randf() * TAU, 0, 0.0)


## The road stories, before the cars so they get their spots: barricades
## across roads, pile-ups at junctions, burnt cars at the kerb. At most
## Balance.DRESSING.scenes of each; the templates' weights keep them to the
## wrecked areas.
func _scenes(rng: RandomNumberGenerator) -> void:
	var N: Dictionary = tuning.scenes
	var centre := Spots.centre_spots(_tris, _uvs, 12.0)
	var n := 0
	for s in _shuffled(centre, rng):
		if n >= N.barricade:
			break
		if _scene_at(BARRICADE, Transform3D(Basis(Vector3.UP, atan2(-s.along.x, -s.along.z)), s.pos), rng):
			n += 1
	n = 0
	for p: Vector3 in _shuffled(Array(Spots.junctions(_tris, 2.0)), rng):
		if n >= N.pileup:
			break
		var along := Vector3.FORWARD
		var best := INF
		for c in centre:  # line the template up with a road through the junction
			if c.pos.distance_to(p) < best:
				best = c.pos.distance_to(p)
				along = c.along
		if _scene_at(PILEUP, Transform3D(Basis(Vector3.UP, atan2(-along.x, -along.z)), p), rng):
			n += 1
	n = 0
	for s in _shuffled(Spots.parking(_tris, _uvs, tuning.park_spacing_m, tuning.park_inset_m), rng):
		if n >= N.burnt_car:
			break
		if _scene_at(BURNT_CAR, Transform3D(Basis(Vector3.UP, atan2(-s.out.z, s.out.x)), s.pos), rng):
			n += 1


## Try a template at x: its calm / wrecked odds, free ground around it, not at
## the map's cut edge.
func _scene_at(path: String, x: Transform3D, rng: RandomNumberGenerator) -> bool:
	var t := _template(path)
	if rng.randf() >= (t.wrecked_weight if Zones.is_wrecked(x.origin) else t.calm_weight):
		return false
	if not _rect.grow(-tuning.edge_margin_m - t.radius).has_point(Vector2(x.origin.x, x.origin.z)):
		return false
	for i in range(floori((x.origin.x - t.radius) / OCC), ceili((x.origin.x + t.radius) / OCC)):
		for j in range(floori((x.origin.z - t.radius) / OCC), ceili((x.origin.z + t.radius) / OCC)):
			if _occ.has(Vector2i(i, j)) and Vector2((i + 0.5) * OCC, (j + 0.5) * OCC).distance_to(Vector2(x.origin.x, x.origin.z)) <= t.radius:
				return false
	return place_scene(path, x, rng)


## Roll a scene template's slots in child order at x (each item still goes
## through the same ground / outdoors / room checks). Its keep_clear stays free
## of anything solid. An anchor slot that isn't placed ends the scene. True if
## anything was placed.
func place_scene(path: String, x: Transform3D, rng: RandomNumberGenerator) -> bool:
	var t := _template(path)
	if t.keep_clear.has_area():
		var r: Rect2 = t.keep_clear
		var kc := _cells(x, AABB(Vector3(r.position.x, 0, r.position.y), Vector3(r.size.x, 1, r.size.y)), 0.0)
		if kc.any(func(c: Vector2i) -> bool: return _occ.get(c, LANE) == SOLID):
			return false
		for c in kc:
			_occ[c] = LANE
	var any := false
	for sl: Dictionary in t.slots:
		var at: Transform3D = x * sl.xform
		var r := _roll_slot(sl, at, rng)
		var ok := not r.is_empty() and _try(r.id, r.path, at.origin, r.yaw, r.state, 0.05)
		if ok:
			layout[-1].scene = path.get_file()
		any = any or ok
		if not ok and sl.anchor:
			break
	if any:
		scenes.append({path = path, xform = x})
	return any


## A scene template built on its own, as if wrecked, with no map checks:
## the museum's zoo and stage.
func preview_scene(path: String, seed_: int) -> Node3D:
	var root := Node3D.new()
	root.name = path.get_file().get_basename()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	for sl: Dictionary in _template(path).slots:
		var r := _roll_slot(sl, sl.xform, rng, true)
		if r.is_empty():
			if sl.anchor:
				break
			continue
		root.add_child(make_node({id = r.id, path = r.path, xform = Transform3D(Basis(Vector3.UP, r.yaw), sl.xform.origin), state = r.state}))
	return root


## One slot's roll at its place `at`: {id, path, yaw, state}, or {} when it
## stays empty (its odds, or wrecked-only where it's calm).
func _roll_slot(sl: Dictionary, at: Transform3D, rng: RandomNumberGenerator, force_wrecked := false) -> Dictionary:
	var used: bool = rng.randf() < sl.chance
	var id: String = sl.pick[rng.randi() % sl.pick.size()]
	var jitter := deg_to_rad(rng.randf_range(-sl.jitter, sl.jitter))
	var wrecked := force_wrecked or Zones.is_wrecked(at.origin)
	if not used or (sl.wrecked_only and not wrecked):
		return {}
	var item := _pick(id, rng)
	var state := 0
	if ITEMS[id].body == "solid":
		if sl.force_state == Prop3D.State.BURNING:
			state = Prop3D.State.BURNING if wrecked else Prop3D.State.BURNT
		elif sl.force_state >= 0:
			state = sl.force_state
		elif sl.may_burn:
			state = _wreck_state(rng, wrecked)
	elif id == "bin":
		state = 1 if wrecked and rng.randf() < tuning.tipped_chance else 0
	elif item in ["trash:can", "trash:bottle"]:
		state = 1  # lying on its side
	var yaw := at.basis.get_euler().y + jitter
	if id == "barrier" and _size(item).size.z > _size(item).size.x:
		yaw += PI / 2.0  # barrier models differ: lay its long side across the slot's x
	return {id = id, path = item, yaw = yaw, state = state}


## Alleys: the yards behind the buildings (yard_min_street_m+ from any street
## surface). Against their back walls: a dumpster with bags and trash around
## it, pallets, or a barrel. *ponytail:* whether a street can actually reach
## the yard isn't checked, so a sealed courtyard may get some too (only the
## commander sees it); drop spots unreachable after the bake if that matters.
func _back_wall(rng: RandomNumberGenerator) -> void:
	var T := tuning
	var accept := func(p: Vector2) -> Vector2:
		var q := Vector3(p.x, 0.0, p.y)
		if Spots.dist_to_street(_grid, q) < T.yard_min_street_m:
			return Vector2.INF
		var g := _ground(q)
		if g == Vector3.INF or not _outdoors(g):
			return Vector2.INF
		var w := Npc.wall_spot(_space, g, T.yard_cell_m / 2.0)
		if w == Vector3.INF or Spots.dist_to_street(_grid, w) < T.yard_min_street_m - 1.0:
			return Vector2.INF
		return Vector2(w.x, w.z)
	for p in _yard_points(rng, accept):
		if rng.randf() >= T.back_wall_chance:
			continue
		var at := Vector3(p.x, 0.0, p.y)
		var n := _wall_normal(at)
		var r := rng.randf()
		if r < 0.55:
			place_scene(DUMPSTER_TRASH, Transform3D(Basis(Vector3.UP, atan2(-n.x, -n.z)), at), rng)
		elif r < 0.8:
			var along := Vector3(-n.z, 0.0, n.x)
			for i in rng.randi_range(1, 2):
				_try("pallet", _pick("pallet", rng), at + n * 0.3 + along * (i * 1.3), atan2(n.x, n.z) + rng.randf_range(-0.2, 0.2), 0, 0.05)
		else:
			_try("barrel", _pick("barrel", rng), at + n * 0.15, rng.randf() * TAU, _wreck_state(rng, Zones.is_wrecked(at)), 0.05)


## Open yard ground away from the walls: overgrown when calm (dead trees,
## bushes, tyres); camps and a container where it's wrecked.
func _yard(rng: RandomNumberGenerator) -> void:
	var T := tuning
	var accept := func(p: Vector2) -> Vector2:
		var q := Vector3(p.x, 0.0, p.y)
		if Spots.dist_to_street(_grid, q) < T.yard_min_street_m:
			return Vector2.INF
		var g := _ground(q)
		if g == Vector3.INF or not _outdoors(g) or Npc.next_to_building(_space, g):
			return Vector2.INF
		return Vector2(g.x, g.z)
	var camps := 0
	for p in _yard_points(rng, accept):
		var at := Vector3(p.x, 0.0, p.y)
		var yaw := rng.randf() * TAU
		if Zones.is_wrecked(at):
			var r := rng.randf()
			if r < 0.35 and camps < T.scenes.camp:
				if _scene_at(CAMP, Transform3D(Basis(Vector3.UP, yaw), at), rng):
					camps += 1
			elif r < 0.5:
				_try("container", _pick("container", rng), at, yaw, Prop3D.State.BURNT if rng.randf() < 0.3 else 0, 0.3)
			elif r < 0.7:
				_try("tyres", _pick("tyres", rng), at, yaw, 0, 0.1)
		else:
			for i in rng.randi_range(3, 6):  # overgrown: a clump of tall grass
				var off := Vector3(rng.randf_range(-2.5, 2.5), 0.0, rng.randf_range(-2.5, 2.5))
				_weed(ITEMS.plant.paths[2 if rng.randf() < 0.6 else 1], at + off, rng)
			var r := rng.randf()
			if r < 0.3:
				_try("dead_tree", _pick("dead_tree", rng), at, yaw, 0, 0.0)
			elif r < 0.7:
				_try("plant", ITEMS.plant.paths[5], at, yaw, 0, 0.0)  # bush
			elif r < 0.8:
				_try("tyres", _pick("tyres", rng), at, yaw, 0, 0.1)


## Spread points over the map, one per yard_cell_m cell at most (jittered grid).
func _yard_points(rng: RandomNumberGenerator, accept: Callable) -> PackedVector2Array:
	var area := _rect.grow(-tuning.edge_margin_m)
	var count := maxi(1, int(area.get_area() / (tuning.yard_cell_m * tuning.yard_cell_m)))
	return LootScatter.scatter(area, count, rng.randi(), 4.0, accept)


## The outward normal of the building wall nearest p (flat), or +Z.
func _wall_normal(p: Vector3) -> Vector3:
	var best := Vector3.BACK
	var best_d := INF
	for hit: Dictionary in Npc._wall_hits(_space, p, 1.5):
		var d: float = (hit.position - p - Vector3.UP).length()
		if d < best_d:
			best_d = d
			best = Vector3(hit.normal.x, 0.0, hit.normal.z).normalized()
	return best


## Weeds: in the gutters and at the back of the pavement along every kerb,
## and at the foot of the buildings. Lots where it's calm (overgrown), few
## where it's wrecked. They block nothing and only skip solid items' spots.
func _weeds(rng: RandomNumberGenerator) -> void:
	var per_m: Dictionary = tuning.weeds_per_m
	var small: Array = ITEMS.plant.paths.slice(0, 3)  # grass, wispy grass, tall grass
	for t in range(0, _tris.size() - 2, 3):
		for off in [0.2, -0.2]:  # pavement edge, gutter
			for s in Lights.kerb_spots(_tris.slice(t, t + 3), _uvs.slice(t, t + 3), 1.0, off):
				if rng.randf() >= per_m["wrecked" if Zones.is_wrecked(s.pos) else "calm"]:
					continue
				if (off > 0.0 and Lights.on_road(s.pos, _tris)) or (off < 0.0 and Spots.overlap_count(s.pos, _tris) > 1):
					continue  # where a side road opens / inside a junction
				_weed(small[rng.randi() % small.size()], s.pos, rng)
	for s in _kerb_spots(3.0):
		if rng.randf() >= per_m["wrecked" if Zones.is_wrecked(s.pos) else "calm"] * 3.0:
			continue
		var w := Npc.wall_spot(_space, s.pos + s.out * 1.5, 4.0)
		if w != Vector3.INF:
			_weed(small[rng.randi() % small.size()], w + s.out * 0.25, rng)


func _weed(path: String, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var yaw := rng.randf() * TAU
	if not _rect.grow(-tuning.edge_margin_m).has_point(Vector2(pos.x, pos.z)):
		return
	var g := _ground(pos)
	if g == Vector3.INF or not _outdoors(g) or _occ.get(Vector2i(floori(g.x / OCC), floori(g.z / OCC)), 0) == SOLID:
		return
	layout.append({id = "plant", path = path, xform = Transform3D(Basis(Vector3.UP, yaw), g), state = 0})


# --- placing -------------------------------------------------------------------

## Place `id` at `pos` (moved onto the ground) if it's outdoors and free:
## claims its footprint and records it in the layout. False if rejected.
## `lane` (vehicles): a strip {pos, into, along, half_len, width} beside it
## that must hold nothing solid; it's kept free of anything placed later.
func _try(id: String, path: String, pos: Vector3, yaw: float, state: int, pad: float, lane := {}) -> bool:
	if not _rect.grow(-tuning.edge_margin_m).has_point(Vector2(pos.x, pos.z)):
		return false  # the crop cuts road strips at the map edge: their shapes are wrong there
	var g := _ground(pos)
	if g == Vector3.INF or not _outdoors(g):
		return false
	var x := Transform3D(Basis(Vector3.UP, yaw), g)
	var box := _footprint(id, path, state)
	for cx in [box.position.x, box.end.x]:
		for cz in [box.position.z, box.end.z]:
			if not _outdoors(x * Vector3(cx, 0.0, cz)):
				return false  # a corner would be inside a building
	var cells := _cells(x, box, pad)
	if cells.any(func(c: Vector2i) -> bool: return _occ.has(c)):
		return false
	var lane_cells: Array[Vector2i] = []
	if not lane.is_empty():
		var lx := Transform3D(Basis(lane.along, Vector3.UP, lane.into), lane.pos)
		lane_cells = _cells(lx, AABB(Vector3(-lane.half_len, 0, 0), Vector3(2.0 * lane.half_len, 1, lane.width)), 0.0)
		if lane_cells.any(func(c: Vector2i) -> bool: return _occ.get(c, LANE) == SOLID):
			return false
	for c in cells:
		_occ[c] = SOLID
	for c in lane_cells:
		if not _occ.has(c):
			_occ[c] = LANE
	var e := {id = id, path = path, xform = x, state = state}
	if not lane.is_empty():
		e.lane = lane
	layout.append(e)
	return true


func _spawn(e: Dictionary) -> void:
	var n := make_node(e)
	n.transform = global_transform.affine_inverse() * n.transform
	add_child(n)


## The node for a layout entry (not added anywhere), standing at e.xform.
func make_node(e: Dictionary) -> Node3D:
	var it: Dictionary = ITEMS[e.id]
	var n: Node3D
	if it.body in ["solid", "static", "plant"]:
		var p := Prop3D.new()
		p.model = load(e.path)
		p.state = e.state
		p.surface = it.surface
		p.kind = it.kind
		p.solid = it.body == "solid"
		if e.id == "dead_tree":  # no box (it would be the whole canopy): a trunk to bump into
			var trunk := StaticBody3D.new()
			trunk.set_meta("surface", "wood")
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = 0.25
			cyl.height = 3.0
			cs.shape = cyl
			cs.position.y = 1.5
			trunk.add_child(cs)
			p.add_child(trunk)
		n = p
	else:
		var q := Pushable.new()
		if e.path.begins_with("trash:"):
			q.mesh = _trash_mesh(e.path.trim_prefix("trash:"))
			q.surface = TRASH[e.path.trim_prefix("trash:")].surface
		else:
			q.model = load(e.path)
			q.surface = it.surface
		q.kind = it.kind
		q.shared = it.body == "shared"
		q.mass_kg = tuning.mass.get(it.kind, 1.0)
		n = q
	n.transform = e.xform
	if it.body in ["shared", "decor"] and e.state == 1:  # tipped over: lying on its side, lifted onto the ground
		var box := _size(e.path)
		n.transform = n.transform * Transform3D(Basis.IDENTITY, Vector3(0, box.size.z / 2.0, 0)) * Transform3D(Basis(Vector3.RIGHT, PI / 2.0))
	return n


## The ground under p (static map, mask 1), or INF off the map. Starts 2 m up,
## under any roof, lamp arm or tree.
func _ground(p: Vector3) -> Vector3:
	var hit := _space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, 2.0, p.z), Vector3(p.x, -3.0, p.z), 1))
	return Vector3.INF if hit.is_empty() else hit.position


## Under open sky: no building (or map border) overhead. Lamp arms don't count.
func _outdoors(p: Vector3) -> bool:
	var hit := _space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 60.0, p + Vector3.UP, 1))
	if hit.is_empty():
		return true
	var owner_name := String(hit.collider.get_parent().name)
	return not (owner_name.begins_with("Building") or owner_name.begins_with("Border"))


## What an item covers on the ground (model space): its mesh bounds; pushables
## are centred on their origin; a tipped bin covers a square its height wide.
func _footprint(id: String, path: String, state: int) -> AABB:
	var box := _size(path)
	if ITEMS[id].body in ["shared", "decor"]:
		box.position = -box.size / 2.0
		if state == 1:
			var h := box.size.y
			box = AABB(Vector3(-h / 2.0, 0, -h / 2.0), Vector3(h, h, h))
	return box


## OCC cells whose centre lies inside the box's XZ rectangle (grown by pad)
## placed at x.
func _cells(x: Transform3D, box: AABB, pad: float) -> Array[Vector2i]:
	var lo := Vector2(box.position.x - pad, box.position.z - pad)
	var hi := Vector2(box.end.x + pad, box.end.z + pad)
	var corners := [Vector3(lo.x, 0, lo.y), Vector3(hi.x, 0, lo.y), Vector3(lo.x, 0, hi.y), Vector3(hi.x, 0, hi.y)].map(
			func(c: Vector3) -> Vector3: return x * c)
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for c: Vector3 in corners:
		mn = mn.min(Vector2(c.x, c.z))
		mx = mx.max(Vector2(c.x, c.z))
	var inv := x.affine_inverse()
	var out: Array[Vector2i] = []
	for i in range(floori(mn.x / OCC), ceili(mx.x / OCC)):
		for j in range(floori(mn.y / OCC), ceili(mx.y / OCC)):
			var l := inv * Vector3((i + 0.5) * OCC, x.origin.y, (j + 0.5) * OCC)
			if l.x >= lo.x and l.x <= hi.x and l.z >= lo.y and l.z <= hi.y:
				out.append(Vector2i(i, j))
	return out


## True if any corner of the box at x (grown by pad) lies where two roads
## overlap: a vehicle poking into a junction.
func _in_junction(x: Transform3D, box: AABB, pad: float) -> bool:
	for cx in [box.position.x - pad, box.end.x + pad]:
		for cz in [box.position.z - pad, box.end.z + pad]:
			if Spots.overlap_count(x * Vector3(cx, 0, cz), _tris) >= 2:
				return true
	return false


## The ground under a lamp's pole pieces (a fallen pole lies 5-7 m across the
## pavement or road): every point of each cylinder lower than 4 m.
func _claim_poles(lamp: Node) -> void:
	for cs: CollisionShape3D in lamp.find_children("*", "CollisionShape3D", true, false):
		if cs.shape is CylinderShape3D:
			var h: float = cs.shape.height
			for i in int(h / OCC) + 1:
				var p := cs.global_transform * Vector3(0, -h / 2.0 + i * OCC, 0)
				if p.y < 4.0:
					_claim_circle(p, cs.shape.radius + 0.3)


func _claim_circle(p: Vector3, r: float) -> void:
	for i in range(floori((p.x - r) / OCC), ceili((p.x + r) / OCC)):
		for j in range(floori((p.z - r) / OCC), ceili((p.z + r) / OCC)):
			if Vector2((i + 0.5) * OCC, (j + 0.5) * OCC).distance_to(Vector2(p.x, p.z)) <= r:
				_occ[Vector2i(i, j)] = SOLID


# --- helpers -------------------------------------------------------------------

func _read_map() -> void:
	var c := get_node_or_null(city)
	var mi := c.get_node_or_null("Roads") as MeshInstance3D if c else null
	if mi == null:
		push_warning("dressing: no Roads mesh under %s" % city)
		return
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		var mat := mi.mesh.surface_get_material(s)
		var main := mat != null and mat.resource_name == "roads_secondary"
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for k in range(0, idx.size() - 2, 3):
			if main:
				_main[_tris.size()] = true
			for j in 3:
				_tris.append(mi.global_transform * v[idx[k + j]])
				_uvs.append(uv[idx[k + j]])
	var aabb := mi.global_transform * mi.get_aabb()
	_rect = Rect2(aabb.position.x, aabb.position.z, aabb.size.x, aabb.size.z)
	_strip_collision(c)
	var strips := _tris.duplicate()
	var fw := c.get_node_or_null("Footways") as MeshInstance3D
	if fw:
		for s in fw.mesh.get_surface_count():
			var arr := fw.mesh.surface_get_arrays(s)
			for i: int in arr[Mesh.ARRAY_INDEX]:
				strips.append(fw.global_transform * arr[Mesh.ARRAY_VERTEX][i])
	_grid = Spots.street_grid(strips, _rect.grow(20.0), 1.0)


## The drawn roads and pavements float 2-4 cm over the ground collider; give
## them a thin trimesh collider (once per map) so items, pushables and people
## stand on what you see. Layer 1: part of the navmesh too.
func _strip_collision(c: Node3D) -> void:
	if c.get_node_or_null("StripCollision"):
		return
	var inv := c.global_transform.affine_inverse()
	var faces := PackedVector3Array()
	for n in ["Roads", "Footways", "Cycleways", "PedestrianAreas"]:
		var mi := c.get_node_or_null(n) as MeshInstance3D
		if mi == null:
			continue
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for i: int in arr[Mesh.ARRAY_INDEX]:
				faces.append(inv * mi.global_transform * v[i])
	var body := StaticBody3D.new()
	body.name = "StripCollision"
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	cs.shape = shape
	body.add_child(cs)
	c.add_child(body)


## Spots 0.6 m behind every kerb (the lamps' line), every kerb_spacing_m, not
## where a side road opens: {pos, out (away from the road), main}.
func _kerb_spots(spacing := -1.0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in range(0, _tris.size() - 2, 3):
		for s in Lights.kerb_spots(_tris.slice(t, t + 3), _uvs.slice(t, t + 3), spacing if spacing > 0.0 else tuning.kerb_spacing_m, 0.6):
			if not Lights.on_road(s.pos, _tris):
				out.append({pos = s.pos, out = s.out, main = _main.has(t)})
	return out


func _avoid_points() -> Array[Vector3]:
	var pts: Array[Vector3] = avoid.duplicate()
	var cmd := get_tree().get_first_node_in_group("commander")
	if cmd and cmd.get("spawn_point") != null:
		pts.append(cmd.spawn_point)
	return pts


func _rng(pass_name: String) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([_seed, pass_name])
	return r


func _pick(id: String, rng: RandomNumberGenerator) -> String:
	var paths: Array = ITEMS[id].paths
	return paths[rng.randi() % paths.size()]


## INTACT when calm; when wrecked, burning / burnt / left as is.
func _wreck_state(rng: RandomNumberGenerator, wrecked: bool) -> int:
	var r := rng.randf()
	if not wrecked:
		return Prop3D.State.INTACT
	if r < tuning.burning_chance:
		return Prop3D.State.BURNING
	if r < tuning.burning_chance + tuning.burnt_chance:
		return Prop3D.State.BURNT
	return Prop3D.State.INTACT


## Half of how far a vehicle reaches across the road, turned `ang` off straight.
func _across(box: AABB, ang: float) -> float:
	return box.size.z / 2.0 * absf(sin(ang)) + box.size.x / 2.0 * cos(ang)


## A scene template's settings and slots (cached).
func _template(path: String) -> Dictionary:
	if not _templates.has(path):
		var root: Node3D = load(path).instantiate()
		var slots := []
		for c in root.get_children():
			if c.get("pick") != null:
				slots.append({pick = c.pick, chance = c.chance, jitter = c.yaw_jitter_deg, wrecked_only = c.wrecked_only,
						may_burn = c.may_burn, force_state = c.force_state, anchor = c.anchor, xform = c.transform})
		_templates[path] = {where = root.where, calm_weight = root.calm_weight, wrecked_weight = root.wrecked_weight,
				radius = root.radius, keep_clear = root.keep_clear, slots = slots}
		root.free()
	return _templates[path]


## A seeded shuffle (Array.shuffle uses the global rng).
func _shuffled(a: Array, rng: RandomNumberGenerator) -> Array:
	var out := a.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


## Loose trash meshes, made once: a can, a bottle, a sheet of paper, a box.
static func _trash_mesh(v: String) -> Mesh:
	if not _trash_meshes.has(v):
		var m: PrimitiveMesh
		match v:
			"can":
				m = CylinderMesh.new()
				m.top_radius = 0.033
				m.bottom_radius = 0.033
				m.height = 0.12
			"bottle":
				m = CylinderMesh.new()
				m.top_radius = 0.012
				m.bottom_radius = 0.035
				m.height = 0.25
			"paper":
				m = BoxMesh.new()
				m.size = Vector3(0.3, 0.004, 0.22)
			_:
				m = BoxMesh.new()
				m.size = Vector3(0.4, 0.3, 0.3)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = TRASH[v].color
		mat.roughness = 0.85
		m.material = mat
		_trash_meshes[v] = m
	return _trash_meshes[v]


## A model's mesh bounds in its own space (cached: same every match).
func _size(path: String) -> AABB:
	if path.begins_with("trash:"):
		return _trash_mesh(path.trim_prefix("trash:")).get_aabb()
	if not _sizes.has(path):
		var holder := Node3D.new()
		add_child(holder)
		var inst: Node3D = load(path).instantiate()
		holder.add_child(inst)
		_sizes[path] = Prop3D.bounds_of(holder, inst)
		remove_child(holder)
		holder.free()
	return _sizes[path]
