extends RigidBody3D
## A small street item you can shove and shoot: trash bags, bins, shopping carts
## (shared) and loose trash (decorative). Walking into it pushes it: players,
## zombies and survivors don't collide with its layer, but it collides with
## them, so the physics shoves it aside and they walk on. Never in the navmesh
## (not on layer 1).
##
## Multiplayer (spec 2026-12-04-map-dressing-design.md):
##  - shared: stops bullets (ImpactFx.SHOT_MASK), one owner (the server)
##    simulates it; everyone else holds it frozen and will follow the owner
##    once 3D netcode (S10) sends moved items. In single player you own it.
##  - decorative (shared = false): bullets pass through (ImpactFx.shot_through
##    still knocks it); every machine simulates its own copy, never synced.
## Every push goes through push(). Checked headless by test/test_pushable.gd.

const ImpactFx := preload("res://scripts/3d/impact_fx.gd")
const Prop3D := preload("res://scripts/3d/prop_3d.gd")
const B := preload("res://scripts/balance.gd")

@export var model: PackedScene
## Used when model is null (loose trash is made in code).
@export var mesh: Mesh
## What it is ("bag", "bin", "cart", "trash"): also its group.
@export var kind := ""
@export var shared := true
@export var surface := "ground"
@export var mass_kg := 1.0


func _ready() -> void:
	if kind != "":
		add_to_group(kind)
	mass = mass_kg
	collision_layer = ImpactFx.SHARED_LAYER if shared else ImpactFx.DECOR_LAYER
	collision_mask = 1 | 2 | 8 | ImpactFx.SHARED_LAYER | ImpactFx.DECOR_LAYER
	set_meta("surface", surface)
	var vis: Node3D
	if model:
		vis = model.instantiate()
	else:
		vis = MeshInstance3D.new()
		vis.mesh = mesh
	add_child(vis)
	var box := Prop3D.bounds_of(self, vis)
	var off := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	vis.position -= off  # centred on the origin, sitting on the ground (the cart's model isn't)
	box.position -= off
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = box.size.max(Vector3.ONE * 0.02)
	cs.position = box.get_center()
	add_child(cs)
	sleeping = true
	freeze = not is_owner()


func is_owner() -> bool:
	return not shared or multiplayer.is_server()


func push(impulse: Vector3, at: Vector3) -> void:
	if not is_owner():
		return  # S10: ask the server instead
	sleeping = false
	apply_impulse(impulse, at - global_position)


## A bullet or a bat (shared items are on SHOT_MASK; loose trash gets here
## through ImpactFx.shot_through).
func take_hit(_damage: float, pos: Vector3, dir: Vector3) -> void:
	push(dir * B.DRESSING.shot_impulse * mass_kg, pos)
