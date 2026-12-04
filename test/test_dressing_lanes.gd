extends SceneTree

## Headless check that the city dressing never cuts a street off: in the real
## game scene, every road-centre point the bare map can reach stays reachable
## over the navmesh with the dressing on, on 3 seeds with the whole map
## wrecked (most barricades, pile-ups, burnt cars). Prints generate and bake
## times. Run (slow, ~1 min):
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_dressing_lanes.gd

var Npc = load("res://scripts/3d/npc_3d.gd")
var Spots = load("res://scripts/3d/dressing_spots.gd")
var Zones = load("res://scripts/3d/zones.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/game/city.tscn")
	while current_scene == null or current_scene.name != "Game":
		await process_frame
	var game := current_scene
	var d: Node3D = game.get_node("Dressing")
	var cmd: Node = game.get_node("Rig/Commander")
	for i in 900:  # the first bake (after the dressing) and the map sync
		await physics_frame
		if cmd._region and not cmd._region.is_baking() and NavigationServer3D.map_get_iteration_id(d.get_world_3d().navigation_map) > 0:
			break
	var map: RID = d.get_world_3d().navigation_map
	var inner: Rect2 = d._rect.grow(-d.tuning.edge_margin_m)
	# each street point = 5 samples 1 m apart along the road: a stray sliver of
	# navmesh (one sample's nearest polygon cut off) isn't a closed street; a
	# sealed stretch loses all five
	var pts: Array = Spots.centre_spots(d._tris, d._uvs, 15.0) \
			.filter(func(c: Dictionary) -> bool: return inner.has_point(Vector2(c.pos.x, c.pos.z))) \
			.map(func(c: Dictionary) -> Array: return [-2, -1, 0, 1, 2].map(func(k: int) -> Vector3: return c.pos + c.along * k))

	# the bare map: which centre points can be reached at all
	for c in d.get_children():
		d.remove_child(c)
		c.free()
	await _bake(cmd, map)
	var from: Vector3 = pts[0][2]
	var reach := func(samples: Array) -> bool: return samples.any(func(p: Vector3) -> bool: return Npc.reachable(map, from, p))
	var base: Array = pts.filter(reach)
	print("centre points %d, reachable on the bare map %d" % [pts.size(), base.size()])
	_check("the bare map connects most streets", base.size() > pts.size() * 0.7)

	Zones.override = 1.0
	for seed in [1, 2, 3]:
		d.generate(seed)
		var t0 := Time.get_ticks_msec()
		await _bake(cmd, map)
		var lost: Array = base.filter(func(samples: Array) -> bool: return not reach.call(samples))
		print("seed %d: generate ms: %d  bake ms: %d  items %d" % [seed, d.last_ms, Time.get_ticks_msec() - t0, d.layout.size()])
		_check("seed %d, all wrecked: every street stays reachable %s" % [seed, lost.map(func(sm): return sm[2].round())], lost.is_empty())
		_check("seed %d: generation within 3 s" % seed, d.last_ms <= 3000)
	Zones.override = -1.0

	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


## Rebake and wait until the map has the new mesh.
func _bake(cmd: Node, map: RID) -> void:
	var it := NavigationServer3D.map_get_iteration_id(map)
	cmd.rebake_nav()
	await cmd._region.bake_finished
	for i in 120:
		await physics_frame
		if NavigationServer3D.map_get_iteration_id(map) != it:
			break
	await physics_frame


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
