extends SceneTree

## Headless check for scripts/3d/plants.gd: weeds and bushes drawn as
## MultiMeshes that bend away from a shot or a body and spring back, and
## never block anything. Run:
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_plants.gd

var Plants = load("res://scripts/3d/plants.gd")
var _failures := 0


func _initialize() -> void:
	var p: Node3D = Plants.new()
	root.add_child(p)
	await process_frame  # in the tree (groups, transforms)
	var grass: PackedScene = load("res://assets/props/nature/grass.glb")
	p.add(grass, Transform3D(Basis(), Vector3(0, 0, 0)))
	p.add(grass, Transform3D(Basis(Vector3.UP, 1.0), Vector3(0.5, 0, 0)))
	p.add(grass, Transform3D(Basis(), Vector3(5, 0, 0)))
	p.build()
	var mmis := p.find_children("*", "MultiMeshInstance3D", true, false)
	_check("instances built", not mmis.is_empty() and mmis.all(func(m): return m.multimesh.instance_count == 3))
	_check("custom data on", mmis.all(func(m): return m.multimesh.use_custom_data))
	_check("plants block nothing", p.find_children("*", "CollisionObject3D", true, false).is_empty())
	_check("in the plants group", p.is_in_group("plants"))

	p.pulse(Vector3(1.0, 0, 0), 1.0)  # 0.5 m from the second, 1 m from the first, 4 m from the third
	# the plants' own bend state (a headless run's MultiMesh keeps no custom data)
	_check("pulse bends the near one", p.bend_of(1).length() > 0.01)
	_check("pulse bends it away from the hit", p.bend_of(1).x < 0.0)
	_check("pulse leaves the far one alone", p.bend_of(2) == Vector2.ZERO)
	for i in 15:
		p._process(0.1)
	_check("bend decays (%.3f left)" % p.bend_of(1).length(), p.bend_of(1).length() < 0.001)

	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
