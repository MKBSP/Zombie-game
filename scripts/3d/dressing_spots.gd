extends RefCounted
## Where things can go, from the map's own mesh data (no physics, no navmesh,
## no textures, so the headless server finds the same spots). Road and path
## strips carry UVs u = metres along, v = metres across from the centreline
## (assets/blender/maps/build_small_city.py), as street_lights.gd reads them.
## Checked headless by test/test_dressing_spots.gd.

const Lights := preload("res://scripts/3d/street_lights.gd")

const JUNCTION_MIN_M2 := 20.0  # smaller overlaps are strip joins at bends, not crossings
const JUNCTION_MERGE_M := 8.0


## Parking slots: kerb spots `inset` m into the road, every `spacing` m along
## each kerb, none inside a junction. {pos, out (toward the kerb), along,
## half_width (of the road), tri (index of its first vertex, for the road type)}.
static func parking(tris: PackedVector3Array, uvs: PackedVector2Array, spacing: float, inset: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in range(0, tris.size() - 2, 3):
		var hw := maxf(absf(uvs[t].y), maxf(absf(uvs[t + 1].y), absf(uvs[t + 2].y)))
		for s in Lights.kerb_spots(tris.slice(t, t + 3), uvs.slice(t, t + 3), spacing, -inset):
			if overlap_count(s.pos, tris) == 1:
				out.append({pos = s.pos, out = s.out, along = Vector3(-s.out.z, 0.0, s.out.x), half_width = hw, tri = t})
	return out


## How many road triangles contain p (XZ). 2+ = where two roads cross.
static func overlap_count(p: Vector3, tris: PackedVector3Array) -> int:
	var q := Vector2(p.x, p.z)
	var n := 0
	for t in range(0, tris.size() - 2, 3):
		if Geometry2D.point_is_inside_triangle(q, Vector2(tris[t].x, tris[t].z),
				Vector2(tris[t + 1].x, tris[t + 1].z), Vector2(tris[t + 2].x, tris[t + 2].z)):
			n += 1
	return n


## Points on road centrelines (v = 0) every `spacing` m along u, outside
## junctions: {pos, along (direction of growing u), half_width}.
static func centre_spots(tris: PackedVector3Array, uvs: PackedVector2Array, spacing: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in range(0, tris.size() - 2, 3):
		var hw := maxf(absf(uvs[t].y), maxf(absf(uvs[t + 1].y), absf(uvs[t + 2].y)))
		var cross := []  # [u, point] where an edge crosses v = 0
		for e in 3:
			var i := t + e
			var j := t + (e + 1) % 3
			var vi := uvs[i].y
			var vj := uvs[j].y
			if vi == vj or (vi > 0.0) == (vj > 0.0) and vi != 0.0 and vj != 0.0:
				continue
			var k := vi / (vi - vj)
			cross.append([lerpf(uvs[i].x, uvs[j].x, k), tris[i].lerp(tris[j], k)])
		if cross.size() < 2:
			continue
		cross.sort_custom(func(a, b): return a[0] < b[0])
		var ua: float = cross[0][0]
		var ub: float = cross[-1][0]
		if ub - ua < 0.01:
			continue
		var pa: Vector3 = cross[0][1]
		var pb: Vector3 = cross[-1][1]
		var along := (pb - pa).normalized()
		var u := ceilf(ua / spacing) * spacing
		while u < ub:
			var p := pa.lerp(pb, (u - ua) / (ub - ua))
			if overlap_count(p, tris) == 1:
				out.append({pos = p, along = along, half_width = hw, tri = t})
			u += spacing
	return out


## Centres of road crossings: grid cells covered by 2+ road triangles, grouped,
## big enough to be a real crossing, merged when closer than JUNCTION_MERGE_M.
static func junctions(tris: PackedVector3Array, cell: float) -> PackedVector3Array:
	var count := {}  # Vector2i -> triangles covering the cell centre
	for t in range(0, tris.size() - 2, 3):
		for c in _cells_in(tris[t], tris[t + 1], tris[t + 2], cell):
			count[c] = count.get(c, 0) + 1
	var seen := {}
	var found: Array[Vector3] = []
	for c: Vector2i in count:
		if count[c] < 2 or seen.has(c):
			continue
		var stack: Array[Vector2i] = [c]
		seen[c] = true
		var sum := Vector2.ZERO
		var n := 0
		while not stack.is_empty():
			var k: Vector2i = stack.pop_back()
			sum += (Vector2(k) + Vector2(0.5, 0.5)) * cell
			n += 1
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var m: Vector2i = k + d
				if count.get(m, 0) >= 2 and not seen.has(m):
					seen[m] = true
					stack.append(m)
		if n * cell * cell >= JUNCTION_MIN_M2:
			var p := sum / n
			var near := found.filter(func(f: Vector3) -> bool: return Vector2(f.x, f.z).distance_to(p) < JUNCTION_MERGE_M)
			if near.is_empty():
				found.append(Vector3(p.x, 0.0, p.y))
	return PackedVector3Array(found)


## Distance to the nearest street surface, on a grid over `rect`: strip
## triangles (roads, footways...) rasterised, then a two-pass chamfer
## (1, sqrt 2) distance transform. {rect, cell, w, h, dist}.
static func street_grid(strips: PackedVector3Array, rect: Rect2, cell: float) -> Dictionary:
	var w := ceili(rect.size.x / cell)
	var h := ceili(rect.size.y / cell)
	var dist := PackedFloat32Array()
	dist.resize(w * h)
	dist.fill(INF)
	var origin := Vector2i((rect.position / cell).floor())
	for t in range(0, strips.size() - 2, 3):
		for c in _cells_in(strips[t], strips[t + 1], strips[t + 2], cell):
			var k := c - origin
			if k.x >= 0 and k.y >= 0 and k.x < w and k.y < h:
				dist[k.y * w + k.x] = 0.0
	var r2 := sqrt(2.0) * cell
	for y in h:  # forward pass
		for x in w:
			var i := y * w + x
			var v := dist[i]
			if x > 0: v = minf(v, dist[i - 1] + cell)
			if y > 0:
				v = minf(v, dist[i - w] + cell)
				if x > 0: v = minf(v, dist[i - w - 1] + r2)
				if x < w - 1: v = minf(v, dist[i - w + 1] + r2)
			dist[i] = v
	for y in range(h - 1, -1, -1):  # backward pass
		for x in range(w - 1, -1, -1):
			var i := y * w + x
			var v := dist[i]
			if x < w - 1: v = minf(v, dist[i + 1] + cell)
			if y < h - 1:
				v = minf(v, dist[i + w] + cell)
				if x < w - 1: v = minf(v, dist[i + w + 1] + r2)
				if x > 0: v = minf(v, dist[i + w - 1] + r2)
			dist[i] = v
	return {rect = Rect2(Vector2(origin) * cell, Vector2(w, h) * cell), cell = cell, w = w, h = h, dist = dist}


static func dist_to_street(grid: Dictionary, p: Vector3) -> float:
	var k := Vector2i(((Vector2(p.x, p.z) - grid.rect.position) / grid.cell).floor())
	if k.x < 0 or k.y < 0 or k.x >= grid.w or k.y >= grid.h:
		return INF
	# cell centre to the nearest street cell's centre; minus half a cell ~ to its edge
	return maxf(0.0, grid.dist[k.y * grid.w + k.x] - grid.cell * 0.5)


## Grid cells (cell index = floor(world / cell)) whose centre lies in the
## triangle (XZ): one scanline per cell row, half-open in x so two triangles
## sharing an edge never both claim a cell.
static func _cells_in(a: Vector3, b: Vector3, c: Vector3, cell: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var pts := [Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)]
	var zmin := minf(pts[0].y, minf(pts[1].y, pts[2].y))
	var zmax := maxf(pts[0].y, maxf(pts[1].y, pts[2].y))
	for row in range(floori(zmin / cell), ceili(zmax / cell)):
		var zc := (row + 0.5) * cell
		var xs := []
		for e in 3:
			var p: Vector2 = pts[e]
			var q: Vector2 = pts[(e + 1) % 3]
			if (p.y <= zc and q.y > zc) or (q.y <= zc and p.y > zc):
				xs.append(lerpf(p.x, q.x, (zc - p.y) / (q.y - p.y)))
		if xs.size() < 2:
			continue
		var x0: float = minf(xs[0], xs[1])
		var x1: float = maxf(xs[0], xs[1])
		for col in range(ceili(x0 / cell - 0.5), ceili(x1 / cell - 0.5)):
			out.append(Vector2i(col, row))
	return out
