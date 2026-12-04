extends SceneTree

## Headless check for the city dressing generator (scripts/3d/dressing.gd) on
## the real small city: same seed same layout, items on the ground and out of
## the way of spawns and lamps, lanes left open, fire only where it's wrecked.
## Run:
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_dressing.gd

var D = load("res://scripts/3d/dressing.gd")
var Spots = load("res://scripts/3d/dressing_spots.gd")
var Zones = load("res://scripts/3d/zones.gd")
var _failures := 0
var dressing: Node3D
var lights: Node3D
var roads: MeshInstance3D


func _initialize() -> void:
	var game := Node3D.new()
	root.add_child(game)
	var city: Node3D = load("res://assets/city/westvillage_small.glb").instantiate()
	city.name = "City"
	game.add_child(city)
	dressing = D.new()
	dressing.name = "Dressing"
	dressing.avoid.assign([Vector3(8, 0, 12), Vector3(-35, 0, -4)])
	game.add_child(dressing)
	lights = load("res://scripts/3d/street_lights.gd").new()
	lights.name = "StreetLights"
	game.add_child(lights)
	roads = city.get_node("Roads")
	if not dressing.done:
		await dressing.generated

	dressing.generate(11)
	var a: Array = dressing.layout.duplicate(true)
	print("generate ms: %d  items: %d" % [dressing.last_ms, a.size()])
	_check("something was placed", a.size() > 20)
	dressing.generate(11)
	_check("same seed same layout", dressing.layout == a)
	dressing.generate(12)
	_check("seeds differ", dressing.layout != a)
	dressing.generate(11)
	_check("same seed after another seed is unchanged", dressing.layout == a)
	# a shooter standing where things go must not change the layout (online,
	# every machine has its players somewhere else)
	for spot in a.slice(0, 40):
		var body := CharacterBody3D.new()
		body.collision_layer = 1
		var cs := CollisionShape3D.new()
		cs.shape = CapsuleShape3D.new()
		body.add_child(cs)
		body.add_to_group("shooter")
		body.position = spot.xform.origin + Vector3(0, 0.9, 0)
		game.add_child(body)
	await physics_frame
	await physics_frame
	dressing.generate(11)
	_check("shooters standing in the street don't change the layout", dressing.layout == a)
	for b in get_nodes_in_group("shooter"):
		b.free()
	await physics_frame
	var z11: float = Zones.damage_at(Vector3(10, 0, 10))
	dressing.generate(12)
	_check("the seed sets the zones too", Zones.damage_at(Vector3(10, 0, 10)) != z11)
	var big := 0
	var scene_count := {}
	var weeds := [0, 0]  # calm, wrecked
	var yard_grass := 0
	for seed in [11, 1, 2, 3, 4, 5, 6, 7]:
		dressing.generate(seed)
		await physics_frame
		await physics_frame
		_check_layout("seed %d: " % seed)
		big += dressing.layout.filter(func(e): return e.id == "big_vehicle").size()
		for e in dressing.layout:
			if e.id == "plant" and not e.has("scene"):
				weeds[1 if Zones.is_wrecked(e.xform.origin) else 0] += 1
				if e.path.ends_with("tall_grass.glb") and Spots.dist_to_street(dressing._grid, e.xform.origin) >= dressing.tuning.yard_min_street_m:
					yard_grass += 1
		for sc in dressing.scenes:
			scene_count[sc.path.get_file()] = scene_count.get(sc.path.get_file(), 0) + 1
	_check("buses / trucks on the main street over 8 seeds (%d)" % big, big > 0)
	print("  scenes over 8 seeds: ", scene_count)
	_check("overgrown yards: tall grass away from the streets (%d)" % yard_grass, yard_grass > 40)
	_check("more weeds where it's calm (%d calm, %d wrecked)" % weeds, weeds[0] / 0.6 > 2.0 * weeds[1] / 0.4)
	# alleys: dumpsters against the back walls, away from the streets
	var strips := PackedVector3Array()
	for m in ["Roads", "Footways"]:
		var mi: MeshInstance3D = roads.get_parent().get_node(m)
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			for i: int in arr[Mesh.ARRAY_INDEX]:
				strips.append(mi.global_transform * arr[Mesh.ARRAY_VERTEX][i])
	var grid: Dictionary = Spots.street_grid(strips, Rect2(-180, -100, 290, 210), 1.0)
	for seed in [1, 2, 3, 4, 5]:
		dressing.generate(seed)
		var dumps: Array = dressing.layout.filter(func(e): return e.id == "dumpster")
		var near_street: Array = dumps.filter(func(e): return Spots.dist_to_street(grid, e.xform.origin) < dressing.tuning.yard_min_street_m - 1.0)
		_check("seed %d: alleys get dumpsters (%d, %d by a street)" % [seed, dumps.size(), near_street.size()], dumps.size() >= 3 and near_street.is_empty())
	var trash_nodes: Array = dressing.get_children().filter(func(n): return n.is_in_group("trash"))
	_check("loose trash is decorative (%d)" % trash_nodes.size(), not trash_nodes.is_empty() \
			and trash_nodes.all(func(n): return n.shared == false and n.collision_layer == 512))
	for f in ["barricade.tscn", "pileup.tscn", "burnt_car.tscn", "bin_trash.tscn"]:
		_check("%s placed over 8 seeds" % f, scene_count.get(f, 0) > 0)
	_check("loose trash is placed", dressing.layout.any(func(e): return e.id == "trash"))

	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


func _check_layout(tag: String) -> void:
	var space := dressing.get_world_3d().direct_space_state
	var T: Dictionary = dressing.tuning
	var lamps := lights.get_children().map(func(l: Node3D) -> Vector3: return l.global_position)

	var own: Array[RID] = []
	for b in dressing.find_children("*", "CollisionObject3D", true, false):
		own.append(b.get_rid())
	var floating := []
	var in_poles := _items_in_lamp_poles()
	var in_walls := _items_in_buildings(space)
	var trunks: Array = dressing.get_children().filter(func(n): return n.is_in_group("tree"))
	var near_spawn := []
	var near_lamp := []
	var lane := []
	var fire := []
	var kinds := {}
	for e: Dictionary in dressing.layout:
		var p: Vector3 = e.xform.origin
		kinds[e.id] = kinds.get(e.id, 0) + 1
		if absf(_visible_ground(p) - p.y) > 0.008:  # on the drawn road / pavement, not 2-3 cm under it
			floating.append([e.id, p.y, _visible_ground(p)])
		var solid: bool = D.ITEMS[e.id].body == "solid"
		if solid and dressing.avoid.any(func(v: Vector3) -> bool: return _flat(v, p) < T.spawn_clear_m):
			near_spawn.append(e.id)
		if solid and lamps.any(func(l: Vector3) -> bool: return _flat(l, p) < T.lamp_clear_m):
			near_lamp.append(e.id)
		if e.state == 2 and not Zones.is_wrecked(p):  # Prop3D.State.BURNING
			fire.append(e.id)
		if e.has("lane"):
			lane.append_array(_lane_blocked(e))
	print("  %skinds: " % tag, kinds)
	_check(tag + "items sit on the visible ground %s" % [floating.slice(0, 4)], floating.is_empty())
	_check(tag + "nothing stands in a lamp pole, standing or fallen %s" % [in_poles.slice(0, 3)], in_poles.is_empty())
	_check(tag + "no footprint reaches into a building %s" % [in_walls.slice(0, 3)], in_walls.is_empty())
	_check(tag + "dead trees have a trunk you bump into", trunks.all(func(t): return t.find_children("*", "StaticBody3D", true, false).size() == 1))
	_check(tag + "spawn points stay clear %s" % [near_spawn], near_spawn.is_empty())
	_check(tag + "no solid item within lamp_clear_m of a lamp %s" % [near_lamp], near_lamp.is_empty())
	_check(tag + "every vehicle has a free lane beside it %s" % [lane.slice(0, 4)], lane.is_empty())
	var gap: Array = _barricade_gap_hits()
	_check(tag + "barricades leave a gap %s" % [gap.slice(0, 3)], gap.is_empty())
	var calm_scenes: Array = dressing.scenes.filter(func(sc): return sc.path.get_file() in ["barricade.tscn", "pileup.tscn", "burnt_car.tscn", "camp.tscn"] \
			and not Zones.is_wrecked(sc.xform.origin))
	_check(tag + "scenes only in wrecked areas %s" % [calm_scenes.map(func(sc): return sc.path.get_file())], calm_scenes.is_empty())
	var holders: Array = dressing.layout.filter(func(o): return o.id in ["bin", "dumpster"]).map(func(o): return o.xform.origin)
	var stray: Array = dressing.layout.filter(func(o): return o.id == "trash" \
			and not holders.any(func(h: Vector3) -> bool: return _flat(h, o.xform.origin) <= 2.0))
	_check(tag + "trash sits near its bin or dumpster (%d stray)" % stray.size(), stray.is_empty())
	_check(tag + "every parked vehicle records its lane", dressing.layout.all(func(e): return e.has("scene") or not e.id in ["car", "big_vehicle", "police"] or e.has("lane")))
	_check(tag + "fire only in wrecked areas %s" % [fire], fire.is_empty())
	_check(tag + "cars were parked", kinds.get("car", 0) > 5)
	_check(tag + "kerb items were placed", kinds.get("bin", 0) + kinds.get("hydrant", 0) > 3)
	_check(tag + "bags against walls", kinds.get("bag", 0) > 2)
	var plant_n: int = dressing.layout.filter(func(e): return e.id == "plant").size()
	_check(tag + "nodes match the layout", dressing.get_child_count() - 1 == dressing.layout.size() - plant_n \
			and dressing.get_node("Plants")._where.size() == plant_n)
	_check(tag + "weeds grow (%d)" % plant_n, plant_n > 200)


## Height of the drawn surface at p: the highest road / pavement triangle over
## it, else the bare ground (0).
func _visible_ground(p: Vector3) -> float:
	var best := 0.0
	for m in ["Roads", "Footways"]:
		var mi: MeshInstance3D = roads.get_parent().get_node(m)
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for k in range(0, idx.size() - 2, 3):
				var a: Vector3 = mi.global_transform * v[idx[k]]
				var b: Vector3 = mi.global_transform * v[idx[k + 1]]
				var c: Vector3 = mi.global_transform * v[idx[k + 2]]
				if Geometry2D.point_is_inside_triangle(Vector2(p.x, p.z), Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)):
					best = maxf(best, (a.y + b.y + c.y) / 3.0)
	return best


## Items (solid or shared) whose footprint covers a lamp pole below 4 m: a
## standing pole's foot or a fallen pole lying on the ground.
func _items_in_lamp_poles() -> Array:
	var pole_pts: Array[Vector3] = []
	for l in lights.get_children():
		for cs: CollisionShape3D in l.find_children("*", "CollisionShape3D", true, false):
			if cs.shape is CylinderShape3D:
				var h: float = cs.shape.height
				for i in int(h / 0.25) + 1:
					var p: Vector3 = cs.global_transform * Vector3(0, -h / 2.0 + i * 0.25, 0)
					if p.y < 4.0:
						pole_pts.append(p)
	var out := []
	for e in dressing.layout:
		if not D.ITEMS[e.id].body in ["solid", "shared"]:
			continue
		var box: AABB = dressing._footprint(e.id, e.path, e.state)
		var inv: Transform3D = e.xform.affine_inverse()
		for p in pole_pts:
			if _flat(p, e.xform.origin) > 7.0:
				continue
			var l: Vector3 = inv * p
			if l.x > box.position.x and l.x < box.end.x and l.z > box.position.z and l.z < box.end.z and p.y < box.end.y + 0.5:
				out.append([e.id, p.snapped(Vector3.ONE * 0.1)])
				break
	return out


## Solid / shared items with a footprint corner under a building's roof.
func _items_in_buildings(space: PhysicsDirectSpaceState3D) -> Array:
	var out := []
	for e in dressing.layout:
		if not D.ITEMS[e.id].body in ["solid", "shared"]:
			continue
		var box: AABB = dressing._footprint(e.id, e.path, e.state)
		for cx in [box.position.x + 0.05, box.end.x - 0.05]:
			for cz in [box.position.z + 0.05, box.end.z - 0.05]:
				var c: Vector3 = e.xform * Vector3(cx, 0, cz)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(c + Vector3.UP * 60.0, c + Vector3.UP, 1))
				if not hit.is_empty() and String(hit.collider.get_parent().name).begins_with("Building"):
					out.append([e.id, c.snapped(Vector3.ONE * 0.1)])
	return out


## Items whose footprint reaches into a barricade's gap (local |x| < 0.8).
func _barricade_gap_hits() -> Array:
	var out := []
	for sc in dressing.scenes:
		if sc.path.get_file() != "barricade.tscn":
			continue
		var inv: Transform3D = sc.xform.affine_inverse()
		for o in dressing.layout:
			if _flat(o.xform.origin, sc.xform.origin) > 9.0:
				continue
			var box: AABB = dressing._footprint(o.id, o.path, o.state)
			for fx in 5:
				for fz in 5:
					var l: Vector3 = inv * (o.xform * Vector3(lerpf(box.position.x, box.end.x, fx / 4.0), 0, lerpf(box.position.z, box.end.z, fz / 4.0)))
					if absf(l.x) < 0.8 and l.z > -2.0 and l.z < 6.0:
						out.append([o.id, l.snapped(Vector3.ONE * 0.1)])
	return out


## Points of a vehicle's lane strip that another solid item's footprint covers.
func _lane_blocked(e: Dictionary) -> Array:
	var L: Dictionary = e.lane
	var out := []
	var near: Array = dressing.layout.filter(func(o): return o != e and D.ITEMS[o.id].body == "solid" \
			and _flat(o.xform.origin, L.pos) < L.half_len + L.width + 8.0)
	var a: float = -L.half_len
	while a <= L.half_len:
		var b: float = 0.05
		while b <= L.width:
			var p: Vector3 = L.pos + L.along * a + L.into * b
			for o in near:
				var box: AABB = dressing._footprint(o.id, o.path, o.state)
				var l: Vector3 = o.xform.affine_inverse() * p
				if l.x > box.position.x and l.x < box.end.x and l.z > box.position.z and l.z < box.end.z:
					out.append([e.id, o.id, p.snapped(Vector3.ONE * 0.1)])
			b += 0.25
		a += 0.5
	return out


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
