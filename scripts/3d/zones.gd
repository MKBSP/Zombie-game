extends RefCounted
## Calm / wrecked areas of the map, new every match: one slow noise field read
## by the street lights (which lamps are broken) and the dressing generator
## (burnt cars, barricades, fewer weeds). setup() seeds it from the match seed
## and moves the calm/wrecked line so about `wrecked_share` of the map is
## wrecked, whatever the seed. Before any setup it gives the street lights'
## original look (seed STREET_LIGHTS.seed, line at 0). Checked headless by
## test/test_zones.gd.

const B := preload("res://scripts/balance.gd")

static var seed: int = B.STREET_LIGHTS.seed
## >= 0: every spot reads this damage (the museum's CALM / WRECKED switch).
static var override := -1.0
static var _noise: FastNoiseLite
static var _line := 0.0    # noise value where calm turns wrecked
static var _blend := 0.45  # noise band either side of the line that fades between them


static func setup(seed_: int, rect: Rect2, wrecked_share: float) -> void:
	seed = seed_
	_noise = null
	_blend = B.DRESSING.zone_blend
	var vals := PackedFloat32Array()
	for x in 32:
		for z in 32:
			vals.append(_n(rect.position.x + (x + 0.5) * rect.size.x / 32, rect.position.y + (z + 0.5) * rect.size.y / 32))
	vals.sort()
	_line = vals[clampi(int((1.0 - wrecked_share) * vals.size()), 0, vals.size() - 1)]


## 0 = calm, 1 = wrecked.
static func damage_at(pos: Vector3) -> float:
	if override >= 0.0:
		return override
	return smoothstep(_line - _blend, _line + _blend, _n(pos.x, pos.z))


static func is_wrecked(pos: Vector3) -> bool:
	return damage_at(pos) >= 0.5


static func _n(x: float, z: float) -> float:
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.seed = seed
		_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
		_noise.frequency = 1.0 / B.STREET_LIGHTS.decay_zone_m
	return _noise.get_noise_2d(x, z)
