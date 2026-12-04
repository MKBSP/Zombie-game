extends SceneTree

## Headless check for scripts/3d/pushable_3d.gd: bags stop bullets, loose trash
## lets them through but still jumps, walking into either shoves it without
## blocking you, and neither is ever part of the navmesh. Run:
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_pushable.gd

var P = load("res://scripts/3d/pushable_3d.gd")
var F = load("res://scripts/3d/impact_fx.gd")
var _failures := 0


func _initialize() -> void:
	var world := Node3D.new()
	root.add_child(world)
	_box(world, Vector3(0, -0.5, 0), Vector3(40, 1, 40))  # floor
	_box(world, Vector3(5, 2, 0), Vector3(1, 4, 12))      # wall, x 4.5..5.5
	var bag = _item(world, true, Vector3(2, 0, 0))
	var trash = _item(world, false, Vector3(2, 0, 3))
	var shove = _item(world, true, Vector3(1, 0, -3))
	for i in 3:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state

	var hit := _ray(space, Vector3(-3, 0.12, 0), Vector3(9, 0.12, 0))
	_check("shared bag stops a shot ray", hit.get("collider") == bag)
	hit = _ray(space, Vector3(-3, 0.12, 3), Vector3(9, 0.12, 3))
	_check("loose trash lets a shot through", not hit.is_empty() and hit.collider != trash and hit.position.x > 4.4)

	_check("not in the navmesh", bag.collision_layer & 1 == 0 and trash.collision_layer & 1 == 0)
	_check("single player owns it", bag.is_owner() and trash.is_owner())

	var t0: Vector3 = trash.global_position
	F.shot_through(space, Vector3(-3, 0.12, 3), Vector3(9, 0.12, 3), Vector3.RIGHT)
	for i in 30:
		await physics_frame
	_check("shot_through moves the trash (%.2f m)" % trash.global_position.distance_to(t0), trash.global_position.distance_to(t0) > 0.05)

	var b0: Vector3 = bag.global_position
	bag.take_hit(10.0, bag.global_position + Vector3(0, 0.1, 0), Vector3.RIGHT)
	for i in 30:
		await physics_frame
	_check("take_hit moves a shared bag (%.2f m)" % bag.global_position.distance_to(b0), bag.global_position.distance_to(b0) > 0.05)

	# a body walking into a bag: shoves it, isn't stopped by it
	var body := CharacterBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 1
	var cs := CollisionShape3D.new()
	cs.shape = CapsuleShape3D.new()
	cs.shape.radius = 0.4
	cs.shape.height = 1.8
	body.add_child(cs)
	body.position = Vector3(-2, 0.95, -3)
	world.add_child(body)
	var s0: Vector3 = shove.global_position
	for i in 60:
		body.velocity = Vector3(4, 0, 0)
		body.move_and_slide()
		await physics_frame
	_check("walking shoves it (%.2f m)" % shove.global_position.distance_to(s0), shove.global_position.distance_to(s0) > 0.3)
	_check("walking isn't blocked (body at x=%.2f)" % body.position.x, body.position.x > 0.0)

	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


func _item(parent: Node3D, shared: bool, at: Vector3) -> RigidBody3D:
	var p: RigidBody3D = P.new()
	p.shared = shared
	if shared:
		p.model = load("res://assets/props/street/trash_bag.glb")
		p.mass_kg = 4.0
	else:
		var m := BoxMesh.new()
		m.size = Vector3(0.4, 0.3, 0.3)
		p.mesh = m
		p.mass_kg = 0.3
	p.position = at
	parent.add_child(p)
	return p


func _box(parent: Node3D, at: Vector3, size: Vector3) -> void:
	var b := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = size
	b.add_child(cs)
	b.position = at
	parent.add_child(b)


func _ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, F.SHOT_MASK))


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
