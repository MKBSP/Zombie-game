extends SceneTree

## Headless check for the shooter's inventory in the real game scene: an armed
## follower opens fire once the shooter shoots; medpacks / bandages are carried
## (up to Balance.LOOT.carry) and only heal when used; the Q wheel
## (scripts/ui/weapon_wheel.gd) picks a slice by mouse direction and takes a
## weapon or uses an item. Run (slow, loads the city):
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_inventory.gd

var Wheel = load("res://scripts/ui/weapon_wheel.gd")
var Pick = load("res://scripts/3d/pickup_3d.gd")
var Npc = load("res://scripts/3d/npc_3d.gd")
var L = load("res://scripts/3d/fp_loadout.gd")
var W = load("res://scripts/weapons.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# --- the wheel's slices: 0 at the top, clockwise, dead zone in the middle ---
	_check("up = slice 0 of 4", Wheel.slice_at(Vector2(0, -100), 4) == 0)
	_check("right = slice 1 of 4", Wheel.slice_at(Vector2(100, 0), 4) == 1)
	_check("down = slice 2 of 4", Wheel.slice_at(Vector2(0, 100), 4) == 2)
	_check("left = slice 3 of 4", Wheel.slice_at(Vector2(-100, 0), 4) == 3)
	_check("a bit left of up is still slice 0 of 8", Wheel.slice_at(Vector2(-10, -100), 8) == 0)
	_check("barely moved = no slice", Wheel.slice_at(Vector2(5, 5), 8) == -1)

	change_scene_to_file("res://scenes/game/city.tscn")
	while current_scene == null or current_scene.name != "Game":
		await process_frame
	var game := current_scene
	var vm: Node3D = game.get_node("Rig/CameraRig/Camera3D/Viewmodel")
	var player: CharacterBody3D = game.get_node("Rig/TestPlayer")
	for i in 900:  # survivors and the horde come after the nav bake
		await physics_frame
		if not get_nodes_in_group("npcs").is_empty() and not get_nodes_in_group("zombies").is_empty():
			break
	for i in 30:
		await physics_frame

	# --- an armed follower fires once the shooter fires ---
	var fwd := -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	var npc: Node3D = get_nodes_in_group("npcs")[0]
	npc.global_position = player.global_position + right * 2.0
	npc.shooter = player
	npc.state = Npc.State.FOLLOWING
	npc.receive_weapon(W.SHOTGUN, 8)
	var z: Node3D = get_nodes_in_group("zombies")[0]
	z.process_mode = Node.PROCESS_MODE_DISABLED  # stands still
	z.global_position = npc.global_position + fwd * 8.0
	await physics_frame
	vm._cooldown = 0.0
	vm._trigger()
	for i in 60:
		await physics_frame
		if npc.weapon_total < 8:
			break
	_check("armed follower shoots the zombie after the shooter fires (shells left %d / 8)" % npc.weapon_total, npc.weapon_total < 8)

	# --- the wheel shows only what you carry ---
	var wheel: Control = vm._wheel
	_check("start: the wheel offers just pistol + torch", wheel.entries() == [{loadout = L.PISTOL_TORCH}])

	# --- medpacks and bandages are carried, not applied ---
	var cap: int = Balance.LOOT.carry.medpack
	var hp0: int = player.hp
	var last: Node3D
	for i in cap + 1:
		last = Pick.drop(game, player.global_position + fwd * 3.0, Pick.Kind.MEDPACK)
		last.collect(vm)
	_check("picking up medpacks carries them (%d / %d)" % [vm.items.medpack, cap], vm.items.medpack == cap)
	_check("picking one up heals nothing", player.hp == hp0)
	_check("a medpack over the limit stays on the ground", is_instance_valid(last) and not last.is_queued_for_deletion())
	_check("the prompt says it is full", vm._prompt_text(last).contains("full"))

	var shown: Array = wheel.entries().map(func(e: Dictionary) -> String: return e.get("item", ""))
	_check("carried medpacks show, bandages you have none of don't %s" % [shown],
			"medpack" in shown and not "bandage" in shown)

	# --- the wheel uses an item ---
	player.hp = 30
	_steer(wheel, func(e: Dictionary) -> bool: return e.get("item") == "medpack")
	wheel.close()
	_check("wheel -> medpack heals heal_medipack (hp %d)" % player.hp, player.hp == 30 + Balance.LOOT.heal_medipack)
	_check("and uses one up", vm.items.medpack == cap - 1)
	player.hp = player.max_hp
	_check("no medpack wasted at full health", not vm.use_item("medpack") and vm.items.medpack == cap - 1)

	# --- bandages: carry 5, using one leaves 4 ---
	for i in 5:
		Pick.drop(game, player.global_position + fwd * 3.0, Pick.Kind.BANDAGE).collect(vm)
	_check("five bandages carried (%d)" % vm.items.bandage, vm.items.bandage == 5)
	_check("a sixth does not fit", not vm.take_item("bandage"))
	player.hp = 30
	_steer(wheel, func(e: Dictionary) -> bool: return e.get("item") == "bandage")
	wheel.close()
	_check("wheel -> bandage heals heal_bandage and leaves 4 (hp %d, %d left)" % [player.hp, vm.items.bandage],
			player.hp == 30 + Balance.LOOT.heal_bandage and vm.items.bandage == 4)
	player.hp = player.max_hp

	# --- picking the weapon in hand puts it away; picking it again draws it ---
	_steer(wheel, func(e: Dictionary) -> bool: return e.get("loadout") == L.PISTOL_TORCH)
	wheel.close()
	_check("wheel -> the pistol + torch in hand puts it away", vm._target() == L.EMPTY)
	_steer(wheel, func(e: Dictionary) -> bool: return e.get("loadout") == L.PISTOL_TORCH)
	wheel.close()
	_check("wheel -> pistol + torch draws it again", vm._target() == L.PISTOL_TORCH)
	wheel.open()
	wheel.close()
	_check("letting go without moving changes nothing", vm._target() == L.PISTOL_TORCH and not wheel.visible)

	# --- number keys follow the wheel's order, same put-away rule ---
	_key(vm, KEY_1)
	_check("key 1 on the pistol in hand puts it away", vm._target() == L.EMPTY)
	_key(vm, KEY_1)
	_check("key 1 draws the first carried weapon", vm._target() == L.PISTOL_TORCH)
	_key(vm, KEY_3)
	_check("a key with no weapon behind it does nothing", vm._target() == L.PISTOL_TORCH)

	# --- cheats: ammo never runs out, but the rifle still reloads after every shot ---
	vm.set_cheat(true)
	vm.give(W.RIFLE)
	for i in 120:  # the draw
		await physics_frame
	vm._cooldown = 0.0
	vm._trigger()
	_check("cheat rifle still reloads after a shot (%.2f s)" % vm._reload_left, vm._reload_left > 1.0)
	var shots := 0
	for i in 12:  # more than its 10 rounds
		vm._reload_left = minf(vm._reload_left, 0.001)  # skip the wait
		await process_frame
		await process_frame
		vm._cooldown = 0.0
		var m: int = vm._ammo[W.RIFLE].mag
		vm._trigger()
		if vm._ammo[W.RIFLE].mag < m:
			shots += 1
	_check("cheat rifle never runs dry (%d / 12 shots)" % shots, shots == 12)
	vm.set_cheat(false)

	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


## Open the wheel and move the mouse towards the first entry `pick` accepts.
func _steer(wheel: Control, pick: Callable) -> void:
	wheel.open()
	var i: int = wheel.entries().find_custom(pick)
	var a: float = TAU * i / wheel.entries().size()
	wheel.steer(Vector2(sin(a), -cos(a)) * 120.0)
	_check("wheel lights the wanted slice (%d)" % i, i >= 0 and wheel.hover == i)


func _key(vm: Node, k: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.pressed = true
	vm._unhandled_input(ev)


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
