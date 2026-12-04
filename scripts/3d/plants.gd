extends Node3D
## Weeds and bushes, many at once: one MultiMeshInstance3D per plant mesh, no
## colliders (they block nothing). Each instance bends away from a shot that
## lands near it (pulse, from ImpactFx.spawn via the "plants" group) and from
## shooters and zombies walking through it, then springs back. Decorative:
## every machine bends its own. Shader: shader/plant_bend.gdshader. Checked
## headless by test/test_plants.gd.

const SHADER := preload("res://shader/plant_bend.gdshader")
const CELL := 2.0         # spatial hash cell (m)
const SHOT_RADIUS := 1.5  # a hit bends plants this close
const BODY_RADIUS := 1.0  # a body bends plants this close
const SPRING := 1.25      # bend units per second back to upright (full bend ~0.8 s)

var _adds: Array = []     # [PackedScene, Transform3D] until build()
var _mms: Array[MultiMesh] = []
var _where: Array = []    # instance -> [Array of [multimesh index, local index]], Vector3 position
var _hash := {}           # Vector2i cell -> Array[int] instances
var _bend := PackedVector2Array()
var _active := {}         # instances currently bent

static var _parts := {}   # model path -> Array of [Mesh with bend materials, Transform3D]


func _ready() -> void:
	add_to_group("plants")


## xform is in this node's space (it may be moved after build(), as the
## museum's zoo rows do).
func add(model: PackedScene, xform: Transform3D) -> void:
	_adds.append([model, xform])


func build() -> void:
	for c in get_children():
		c.free()
	_mms.clear()
	_where.clear()
	_hash.clear()
	_active.clear()
	var by_model := {}
	for a in _adds:
		by_model.get_or_add(a[0].resource_path, []).append(a[1])
	for path: String in by_model:
		var xforms: Array = by_model[path]
		var slots := []  # per part: multimesh index
		for part in _parts_of(load(path)):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = part[0]
			mm.instance_count = xforms.size()
			for i in xforms.size():
				mm.set_instance_transform(i, xforms[i] * part[1])
				mm.set_instance_custom_data(i, Color(0, 0, 0, 0))
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
			slots.append(_mms.size())
			_mms.append(mm)
		for i in xforms.size():
			var pos: Vector3 = xforms[i].origin
			var n := _where.size()
			_where.append([slots.map(func(m: int) -> Array: return [m, i]), pos])
			_hash.get_or_add(_cell(pos), []).append(n)
	_bend.resize(_where.size())
	_bend.fill(Vector2.ZERO)
	_adds.clear()


## Bend the plants within SHOT_RADIUS of `at` away from it (a bullet or a bat
## landing there).
func pulse(at_world: Vector3, strength: float) -> void:
	var at := to_local(at_world)
	for n in _near(at, SHOT_RADIUS):
		var away := Vector2(_where[n][1].x - at.x, _where[n][1].z - at.z)
		var k := strength * (1.0 - away.length() / SHOT_RADIUS)
		_push(n, away.normalized() * k)


func _process(delta: float) -> void:
	var tree := get_tree()
	for body: Node3D in tree.get_nodes_in_group("shooter") + tree.get_nodes_in_group("zombies"):
		var at := to_local(body.global_position)
		for n in _near(at, BODY_RADIUS):
			var away := Vector2(_where[n][1].x - at.x, _where[n][1].z - at.z)
			var want := away.normalized() * (1.0 - away.length() / BODY_RADIUS)
			if want.length() > _bend[n].length():
				_push(n, want - _bend[n])
	for n: int in _active.keys():
		_bend[n] = _bend[n].move_toward(Vector2.ZERO, SPRING * delta)
		_write(n)
		if _bend[n] == Vector2.ZERO:
			_active.erase(n)


## Instance n's current push (world XZ), in add() order.
func bend_of(n: int) -> Vector2:
	return _bend[n]


func _push(n: int, by: Vector2) -> void:
	_bend[n] = (_bend[n] + by).limit_length(1.0)
	_active[n] = true
	_write(n)


func _write(n: int) -> void:
	var c := Color(_bend[n].x, 0.0, _bend[n].y, 0.0)
	for s: Array in _where[n][0]:
		_mms[s[0]].set_instance_custom_data(s[1], c)


func _near(at: Vector3, r: float) -> Array[int]:
	var out: Array[int] = []
	var c := _cell(at)
	var reach := ceili(r / CELL)
	for i in range(-reach, reach + 1):
		for j in range(-reach, reach + 1):
			for n: int in _hash.get(c + Vector2i(i, j), []):
				var p: Vector3 = _where[n][1]
				if Vector2(p.x - at.x, p.z - at.z).length() < r:
					out.append(n)
	return out


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))


## A model's meshes with bendable materials, and where each sits in the model.
static func _parts_of(model: PackedScene) -> Array:
	if not _parts.has(model.resource_path):
		var root: Node3D = model.instantiate()
		var parts := []
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			var at := Transform3D()
			var n: Node = mi
			while n != root:
				at = (n as Node3D).transform * at
				n = n.get_parent()
			at = root.transform * at
			var mesh: Mesh = mi.mesh.duplicate()
			for s in mesh.get_surface_count():
				mesh.surface_set_material(s, _bend_material(mi.get_active_material(s)))
			parts.append([mesh, at])
		root.free()
		_parts[model.resource_path] = parts
	return _parts[model.resource_path]


static func _bend_material(src: Material) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	if src is BaseMaterial3D:
		m.set_shader_parameter("albedo", src.albedo_color)
		if src.albedo_texture:
			m.set_shader_parameter("albedo_tex", src.albedo_texture)
			m.set_shader_parameter("use_tex", true)
	return m
