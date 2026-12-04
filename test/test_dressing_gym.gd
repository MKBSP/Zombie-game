extends SceneTree

## Headless check for the museum's DRESSING area (scripts/museum/museum.gd):
## the sample street block gets dressed, REROLL swaps the whole layout cleanly,
## the CALM / WRECKED switch drives lamps and props, and leaving the museum
## resets the switch. Run:
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_dressing_gym.gd

var Zones = load("res://scripts/3d/zones.gd")
var Spots = load("res://scripts/3d/dressing_spots.gd")
var Lamp = load("res://scripts/3d/street_light.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://scenes/museum/museum.tscn")
	for i in 10:
		await process_frame
	var m := current_scene
	var d: Node3D = m.get_node("Dressing")
	if not d.done:
		await d.generated
	_check("the sample street is dressed (%d items)" % d.layout.size(), d.layout.size() > 30)
	_check("sample block has a junction", not Spots.junctions(d._tris, 2.0).is_empty())
	_check("DRESSING is in Go to", "DRESSING" in m.areas())
	var boot_seed: int = d._seed
	m._set_zone(-1.0)  # MIXED, same seed, before any REROLL
	_check("a change before REROLL keeps the current seed (%d -> %d)" % [boot_seed, d._seed], d._seed == boot_seed and d._seed != 0)

	for i in 5:
		m._reroll()
		await physics_frame
	await physics_frame
	await physics_frame
	var plants: int = d.layout.filter(func(e): return e.id == "plant").size()
	_check("reroll x5 leaves exactly one layout", d.get_child_count() - 1 == d.layout.size() - plants \
			and d.get_node("Plants")._where.size() == plants)

	var dumpsters := 0
	for i in 3:
		m._reroll()
		dumpsters += d.layout.filter(func(e): return e.id == "dumpster").size()
	_check("the sample has alleys (%d dumpsters over 3 seeds)" % dumpsters, dumpsters > 0)

	m._set_zone(1.0)  # WRECKED
	for i in 3:
		await physics_frame
	var lamps: Array = m.get_node("SampleLights").get_children()
	_check("wrecked switch: lamps read full damage (%d lamps)" % lamps.size(), not lamps.is_empty() \
			and lamps.all(func(l): return Lamp.damage_at(l.global_position) == 1.0))
	var cars: Array = d.layout.filter(func(e): return e.id == "car")
	_check("wrecked switch: every car is in a wrecked area", cars.all(func(e): return Zones.is_wrecked(e.xform.origin)))
	m._set_zone(0.0)  # CALM
	_check("calm switch: nothing burns", not d.layout.any(func(e): return e.state == 2 and e.id != "bin"))

	m.queue_free()
	await process_frame
	await process_frame
	_check("leaving the museum resets the zone switch", Zones.override == -1.0)

	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
