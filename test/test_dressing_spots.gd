extends SceneTree

## Headless check for scripts/3d/dressing_spots.gd: parking along kerbs, the
## centreline, junctions and distance to the street, on two synthetic roads
## crossing at x = 50. Run:
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_dressing_spots.gd

var S = load("res://scripts/3d/dressing_spots.gd")
var _failures := 0


func _init() -> void:
	# road A: 100 m along +X, 7 m wide (u = x, v = z); road B: along +Z through x = 50
	var tris := PackedVector3Array([Vector3(0, 0, -3.5), Vector3(100, 0, -3.5), Vector3(100, 0, 3.5),
			Vector3(0, 0, -3.5), Vector3(100, 0, 3.5), Vector3(0, 0, 3.5),
			Vector3(46.5, 0, -50), Vector3(53.5, 0, -50), Vector3(53.5, 0, 50),
			Vector3(46.5, 0, -50), Vector3(53.5, 0, 50), Vector3(46.5, 0, 50)])
	var uvs := PackedVector2Array([Vector2(0, -3.5), Vector2(100, -3.5), Vector2(100, 3.5),
			Vector2(0, -3.5), Vector2(100, 3.5), Vector2(0, 3.5),
			Vector2(0, -3.5), Vector2(0, 3.5), Vector2(100, 3.5),
			Vector2(0, -3.5), Vector2(100, 3.5), Vector2(100, -3.5)])

	var park: Array = S.parking(tris, uvs, 6.5, 1.3)
	var on_a := park.filter(func(s): return absf(s.along.x) > 0.99)
	var on_b := park.filter(func(s): return absf(s.along.z) > 0.99)
	_check("parking on both roads (%d / %d)" % [on_a.size(), on_b.size()], on_a.size() > 20 and on_b.size() > 20)
	_check("every spot runs along a road", on_a.size() + on_b.size() == park.size())
	_check("parking inset", on_a.all(func(s): return is_equal_approx(absf(s.pos.z), 2.2)) \
			and on_b.all(func(s): return is_equal_approx(absf(s.pos.x - 50.0), 2.2)))
	_check("out points at the kerb", park.all(func(s): return s.out.dot(Vector3(0, 0, signf(s.pos.z))) > 0.99 \
			or s.out.dot(Vector3(signf(s.pos.x - 50.0), 0, 0)) > 0.99))
	_check("no parking in the junction", on_a.all(func(s): return absf(s.pos.x - 50.0) >= 3.5))

	_check("overlap: plain road is 1", S.overlap_count(Vector3(20, 0, 1), tris) == 1)
	_check("overlap: junction is 2", S.overlap_count(Vector3(50.3, 0, 0.7), tris) == 2)

	var j: PackedVector3Array = S.junctions(tris, 2.0)
	_check("one junction found (%s)" % j, j.size() == 1 and Vector2(j[0].x, j[0].z).distance_to(Vector2(50, 0)) < 1.0)

	var centre: Array = S.centre_spots(tris, uvs, 15.0)
	_check("centre spots exist (%d)" % centre.size(), centre.size() >= 8)
	_check("centre spots on the centreline", centre.all(func(s): return absf(s.pos.z) < 0.01 or absf(s.pos.x - 50.0) < 0.01))
	_check("centre spots know the width", centre.all(func(s): return is_equal_approx(s.half_width, 3.5)))
	_check("centre spots skip the junction", centre.all(func(s): return S.overlap_count(s.pos, tris) == 1))

	var g: Dictionary = S.street_grid(tris, Rect2(-10, -60, 120, 120), 1.0)
	var d: float = S.dist_to_street(g, Vector3(20, 0, 13.5))
	_check("street distance 10 m (got %.2f)" % d, absf(d - 10.0) <= 1.0)
	_check("on the street is 0", S.dist_to_street(g, Vector3(20, 0, 0)) == 0.0)
	var diag: float = S.dist_to_street(g, Vector3(107.5, 0, 10.5))  # off road A's end: nearest is its corner (100, 3.5)
	_check("diagonal distance ~10.3 (got %.2f)" % diag, absf(diag - Vector2(7.5, 7.0).length()) <= 1.0)

	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
