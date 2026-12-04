extends SceneTree

## Headless check for the calm / wrecked zone map (scripts/3d/zones.gd): new
## every match from the match seed, about Balance.DRESSING.wrecked_share of the
## map wrecked, and today's look when no match has set it up. Run:
##   "/Applications/Godot 2.app/Contents/MacOS/Godot" --headless --path . --script test/test_zones.gd

const B := preload("res://scripts/balance.gd")
var Z = load("res://scripts/3d/zones.gd")
var _failures := 0
const R := Rect2(-160, -97, 250, 170)


func _init() -> void:
	# --- before any setup: exactly the street lights' old formula, seed 1337 ---
	var old := FastNoiseLite.new()
	old.seed = B.STREET_LIGHTS.seed
	old.fractal_type = FastNoiseLite.FRACTAL_NONE
	old.frequency = 1.0 / B.STREET_LIGHTS.decay_zone_m
	var same := true
	for p in _points():
		if not is_equal_approx(Z.damage_at(p), smoothstep(-0.45, 0.45, old.get_noise_2d(p.x, p.z))):
			same = false
	_check("default unchanged", same)

	# --- per match ---
	Z.setup(7, R, 0.4)
	var a := _sample()
	Z.setup(7, R, 0.4)
	_check("deterministic", a == _sample())
	Z.setup(8, R, 0.4)
	var b := _sample()
	var diff := 0
	for i in a.size():
		if absf(a[i] - b[i]) > 0.01:
			diff += 1
	_check("seeds differ (%d of 50)" % diff, diff >= 10)

	var worst := 0.0
	for s in range(1, 21):
		Z.setup(s, R, 0.4)
		var n := 0
		for x in 40:
			for z in 30:
				if Z.is_wrecked(Vector3(R.position.x + (x + 0.5) * R.size.x / 40, 0, R.position.y + (z + 0.5) * R.size.y / 30)):
					n += 1
		worst = maxf(worst, absf(n / 1200.0 - 0.4))
	_check("share holds (worst off by %.3f)" % worst, worst <= 0.06)

	Z.override = 1.0
	_check("override", _sample().all(func(d: float) -> bool: return d == 1.0))
	Z.override = -1.0
	_check("override off again", not _sample().all(func(d: float) -> bool: return d == 1.0))

	print("FAILURES: %d" % _failures if _failures else "ALL PASS")
	quit(1 if _failures else 0)


func _points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in 50:
		out.append(Vector3(R.position.x + fmod(i * 37.3, R.size.x), 0, R.position.y + fmod(i * 23.9, R.size.y)))
	return out


func _sample() -> Array:
	return _points().map(func(p: Vector3) -> float: return Z.damage_at(p))


func _check(name: String, ok: bool) -> void:
	print(("  ok   " if ok else "  FAIL ") + name)
	if not ok:
		_failures += 1
