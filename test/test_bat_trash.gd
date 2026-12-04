extends SceneTree

## Headless check that a bat swing knocks loose trash (which bullets and the
## bat's own hit ray pass through): the spec's "it still jumps when hit". Run:
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_bat_trash.gd

var P = load("res://scripts/3d/pushable_3d.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/game/city.tscn")
	while current_scene == null or current_scene.name != "Game":
		await process_frame
	for i in 30:
		await physics_frame
	var vm: Node = current_scene.find_children("Viewmodel", "", true, false)[0]
	var cam: Camera3D = vm._cam
	var fwd := -cam.global_transform.basis.z
	var trash: RigidBody3D = P.new()
	trash.shared = false
	var m := BoxMesh.new()
	m.size = Vector3(0.4, 0.3, 0.3)
	trash.mesh = m
	trash.mass_kg = 0.3
	current_scene.add_child(trash)
	trash.global_position = cam.global_position + fwd * 0.9 - Vector3(0, 0.15, 0)
	trash.freeze = true  # hold it in the swing's path until the hit
	await physics_frame
	await physics_frame
	trash.freeze = false
	var t0 := trash.global_position
	vm._strike()
	for i in 20:
		await physics_frame
	var flat := Vector2(trash.global_position.x - t0.x, trash.global_position.z - t0.z).length()  # it also falls: only the push counts
	_check("the bat knocks loose trash (pushed %.2f m sideways)" % flat, flat > 0.15)
	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
