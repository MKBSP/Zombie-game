extends CanvasLayer
## Shooter HUD, the "quiet register" of the HUD kit mockup (v4,
## https://claude.ai/artifact/5hAuRpAShsPkGvKjN127Mc): crosshair; the E prompt
## under it; followers + health bottom left; both hands bottom right, each with
## its own ammo, a reload bar, and a small row of everything carried (green =
## in hand; it grows with ammo for a moment after a switch). The map is the
## TuningHUD's, top right (scripts/test/test_hud.gd). Built by viewmodel.gd and
## read-only: it polls the viewmodel and the player every frame.

const L := preload("res://scripts/3d/fp_loadout.gd")
const Npc := preload("res://scripts/3d/npc_3d.gd")
const U := 0.8            # mockup units (1600 wide) -> 1280 canvas px
const SWITCH_SHOW_S := 1.5

var vm: Node               # scripts/3d/viewmodel.gd
var _player: Node
var _prompt: HBoxContainer
var _prompt_text: Label
var _follow: Label
var _hp_num: Label
var _hp_fill: ColorRect
var _hands: HBoxContainer
var _reload: HBoxContainer
var _reload_fill: ColorRect
var _rack: HBoxContainer
var _low: ColorRect
var _cheat: Label
var _items: Label          # carried medpacks / bandages
var _tags: Control         # a health bar over each follower
var _followers: Array = []
var _sig := ""             # what the hands/rack show; rebuilt only when it changes
var _last_loadout := -1
var _switch_t := 0.0


func _ready() -> void:
	layer = 4
	_player = vm._player
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = get_window().theme
	add_child(root)

	_low = ColorRect.new()  # red edges under 30% health
	_low.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_low.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float k = 0.0;
void fragment() {
	float d = length((UV - 0.5) * vec2(1.6, 1.0));
	COLOR = vec4(0.75, 0.05, 0.05, smoothstep(0.45, 0.95, d) * k);
}"""
	_low.material = ShaderMaterial.new()
	_low.material.shader = sh
	root.add_child(_low)

	_tags = Control.new()
	_tags.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tags.draw.connect(_draw_tags)
	root.add_child(_tags)

	var xh := Control.new()  # four ticks
	xh.set_anchors_preset(Control.PRESET_CENTER)
	xh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for r in [Rect2(-1, -14, 2, 8), Rect2(-1, 6, 2, 8), Rect2(-14, -1, 8, 2), Rect2(6, -1, 8, 2)]:
		var t := ColorRect.new()
		t.color = UIStyle.fade(UIStyle.ASH, 0.9)
		t.position = r.position * U
		t.size = r.size * U
		xh.add_child(t)
	root.add_child(xh)

	_prompt = HBoxContainer.new()
	_prompt.add_theme_constant_override("separation", int(10 * U))
	var key := PanelContainer.new()
	key.add_theme_stylebox_override("panel", UIStyle.cut_box(Color(0.03, 0.055, 0.016, 0.92), UIStyle.INFECTION, Color.TRANSPARENT, 0, 4.0))
	key.get_theme_stylebox("panel").content_margin_left = 6
	key.get_theme_stylebox("panel").content_margin_right = 6
	key.get_theme_stylebox("panel").content_margin_top = 1
	key.get_theme_stylebox("panel").content_margin_bottom = 1
	key.add_child(_label("E", 15, UIStyle.INFECTION))
	_prompt.add_child(key)
	_prompt_text = _label("", 16, UIStyle.ASH, 3)
	_prompt.add_child(_prompt_text)
	root.add_child(_prompt)

	var vitals := VBoxContainer.new()  # bottom left
	vitals.add_theme_constant_override("separation", int(8 * U))
	_follow = _label("", 14, UIStyle.ASH, 2)
	vitals.add_child(_follow)
	var hprow := HBoxContainer.new()
	hprow.add_theme_constant_override("separation", int(14 * U))
	hprow.alignment = BoxContainer.ALIGNMENT_END
	_hp_num = _label("100", 52, UIStyle.ASH)
	hprow.add_child(_hp_num)
	var side := VBoxContainer.new()
	side.alignment = BoxContainer.ALIGNMENT_END
	side.add_child(_label("HEALTH", 12, UIStyle.MOSS, 4))
	var bar := ColorRect.new()
	bar.color = Color(0, 0, 0, 0.55)
	bar.custom_minimum_size = Vector2(210, 6) * U
	_hp_fill = ColorRect.new()
	_hp_fill.size = bar.custom_minimum_size
	bar.add_child(_hp_fill)
	for i in range(1, 10):  # ten segments
		var cut := ColorRect.new()
		cut.color = Color(0, 0, 0, 0.7)
		cut.position = Vector2(210 * U * i / 10.0 - 1, 0)
		cut.size = Vector2(1, 6 * U)
		bar.add_child(cut)
	side.add_child(bar)
	hprow.add_child(side)
	vitals.add_child(hprow)
	_corner(root, vitals, Control.PRESET_BOTTOM_LEFT, Vector2(40, -34))

	var wpn := VBoxContainer.new()  # bottom right
	wpn.add_theme_constant_override("separation", int(12 * U))
	wpn.alignment = BoxContainer.ALIGNMENT_END
	_cheat = _label("CHEATS ON", 11, UIStyle.INFECTION, 4, HORIZONTAL_ALIGNMENT_RIGHT)
	wpn.add_child(_cheat)
	_hands = HBoxContainer.new()
	_hands.add_theme_constant_override("separation", int(40 * U))
	_hands.alignment = BoxContainer.ALIGNMENT_END
	wpn.add_child(_hands)
	_reload = HBoxContainer.new()
	_reload.alignment = BoxContainer.ALIGNMENT_END
	_reload.add_theme_constant_override("separation", int(10 * U))
	_reload.add_child(_label("RELOADING", 12, UIStyle.LURE_YELLOW, 4))
	var rb := ColorRect.new()
	rb.color = Color(0, 0, 0, 0.6)
	rb.custom_minimum_size = Vector2(110, 3) * U
	_reload_fill = ColorRect.new()
	_reload_fill.color = UIStyle.LURE_YELLOW
	_reload_fill.size = Vector2(0, 3 * U)
	rb.add_child(_reload_fill)
	_reload.add_child(rb)
	wpn.add_child(_reload)
	_items = _label("", 12, UIStyle.ASH, 3, HORIZONTAL_ALIGNMENT_RIGHT)
	wpn.add_child(_items)
	_rack = HBoxContainer.new()
	_rack.alignment = BoxContainer.ALIGNMENT_END
	_rack.add_theme_constant_override("separation", int(5 * U))
	wpn.add_child(_rack)
	_corner(root, wpn, Control.PRESET_BOTTOM_RIGHT, Vector2(-40, -30))


func _process(delta: float) -> void:
	var view := get_viewport().get_visible_rect().size
	var p: String = vm.prompt
	_prompt.visible = p != ""
	if p != "":
		_prompt_text.text = p.trim_prefix("E  ").to_upper()
		_prompt.reset_size()
		_prompt.position = Vector2((view.x - _prompt.size.x) / 2, view.y / 2 + 34 * U)

	var hp: int = _player.hp
	var frac := clampf(float(hp) / _player.max_hp, 0.0, 1.0)
	var col := UIStyle.ASH if frac > 0.6 else UIStyle.LURE_YELLOW if frac > 0.3 else UIStyle.HEMORRHAGE
	_hp_num.text = str(hp)
	_hp_num.add_theme_color_override("font_color", col)
	_hp_num.modulate.a = 1.0 if frac > 0.3 else 0.75 + 0.25 * sin(Time.get_ticks_msec() / 1000.0 * TAU / 1.1)
	_hp_fill.color = col
	_hp_fill.size.x = 210 * U * frac
	(_low.material as ShaderMaterial).set_shader_parameter("k", 0.0 if frac > 0.3 or _player.is_dead else 0.55)

	var f: Array = get_tree().get_nodes_in_group("npcs").filter(func(n):
		return n.get("shooter") == _player and not n.is_dead and n.state == Npc.State.FOLLOWING)
	var armed := f.filter(func(n): return n.weapon_id != -1).size()
	_follow.visible = not f.is_empty()
	_follow.text = "FOLLOWERS %d%s" % [f.size(), "  ·  %d ARMED" % armed if armed else ""]
	_followers = f
	_tags.visible = not vm._wheel.visible
	_tags.queue_redraw()
	var it: Dictionary = vm.items
	_items.visible = it.medpack + it.bandage > 0
	_items.text = "Q  MEDPACK %d  ·  BANDAGE %d" % [it.medpack, it.bandage]

	_cheat.visible = vm.cheat
	var lo: int = vm.loadout
	if lo != _last_loadout:
		if _last_loadout != -1:
			_switch_t = SWITCH_SHOW_S
		_last_loadout = lo
	_switch_t = maxf(_switch_t - delta, 0.0)
	var reloading: bool = vm._reload_left > 0.0
	_reload.visible = reloading
	if reloading:
		_reload_fill.size.x = 110 * U * (1.0 - vm._reload_left / maxf(vm._reload_total, 0.01))
	var sig := "%d|%s|%s|%s|%s|%s" % [lo, _ammo_sig(), _player.flashlight_enabled, vm._fatigued, vm._avail(), _switch_t > 0.0]
	if sig != _sig:
		_sig = sig
		_build_hands(lo)
		_build_rack(lo)


## A small health bar over the head of every survivor you saved (following you),
## through walls, so you can see where they are and how they're doing.
func _draw_tags() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _player.is_dead:
		return
	var w := 46.0 * U
	for n in _followers:
		var head: Vector3 = n.global_position + Vector3.UP * 2.05
		if cam.is_position_behind(head):
			continue
		var frac := clampf(float(n.hp) / n.max_hp, 0.0, 1.0)
		var r := Rect2(cam.unproject_position(head) - Vector2(w / 2.0, 0.0), Vector2(w, 5.0 * U))
		_tags.draw_rect(r.grow(1.0), Color(0, 0, 0, 0.6))
		_tags.draw_rect(Rect2(r.position, Vector2(w * frac, r.size.y)), \
				UIStyle.ASH if frac > 0.6 else UIStyle.LURE_YELLOW if frac > 0.3 else UIStyle.HEMORRHAGE)
		if n.weapon_id != -1:  # armed: a green tick under the bar
			_tags.draw_rect(Rect2(r.position + Vector2(w / 2.0 - 3.0, r.size.y + 3.0), Vector2(6, 2)), UIStyle.INFECTION)


func _ammo_sig() -> String:
	var id: int = L.WEAPON[vm.loadout]
	return "%s" % [vm._ammo.get(id, {})] if id >= 0 else ""


# ----------------------------------------------------------------- hands

## Left and right hand like your own hands; a two-hander is one BOTH HANDS block.
func _build_hands(lo: int) -> void:
	for c in _hands.get_children():
		c.queue_free()
	var id: int = L.WEAPON[lo]
	var torch: String = L.TORCH_HAND[lo]
	var weapon := _weapon_block(id) if id >= 0 else {}
	if id >= 0 and L.two_handed(lo):
		_hands.add_child(_hand("BOTH HANDS", weapon))
		return
	var torch_block := {name = "TORCH", word = "ON" if _player.flashlight_enabled else "OFF"}
	var empty := {name = "EMPTY", word = "—", dim = true}
	var left: Dictionary = torch_block if torch == "L" else empty
	var right: Dictionary = torch_block if torch == "R" else (weapon if id >= 0 else empty)
	_hands.add_child(_hand("L HAND", left))
	_hands.add_child(_hand("R HAND", right))


func _weapon_block(id: int) -> Dictionary:
	var d: Resource = L.data(vm.loadout)
	var name := String(L.NAMES[L.WEAPON.find(id)]).to_upper()
	if d.is_melee:
		return {name = name, word = "TIRED" if vm._fatigued else "SWING"}
	var a: Dictionary = vm._ammo[id]
	return {name = name, mag = a.mag, reserve = a.reserve, size = d.mag_size}


func _hand(side: String, h: Dictionary) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_END
	v.size_flags_vertical = Control.SIZE_SHRINK_END  # both hands sit on one baseline
	v.add_theme_constant_override("separation", int(5 * U))
	var dim: bool = h.get("dim", false)
	v.add_child(_label(side, 11, UIStyle.MOSS, 5, HORIZONTAL_ALIGNMENT_RIGHT))
	v.add_child(_label(h.name, 14, UIStyle.DIM if dim else UIStyle.ASH, 3, HORIZONTAL_ALIGNMENT_RIGHT))
	if h.has("mag"):
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_END
		row.add_theme_constant_override("separation", int(8 * U))
		row.add_child(_label(str(h.mag), 52, UIStyle.HEMORRHAGE if h.mag == 0 else UIStyle.ASH))
		row.add_child(_label("/ %d" % h.reserve, 20, UIStyle.MOSS, 1))
		v.add_child(row)
		v.add_child(_blocks(h.mag, h.size))
	else:
		v.add_child(_label(h.word, 26, UIStyle.DIM if dim else UIStyle.ASH, 3, HORIZONTAL_ALIGNMENT_RIGHT))
	return v


## One block per round: thin for big mags, chunky for a shotgun, red when low.
func _blocks(mag: int, size: int) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	var w := 3.0 if size > 20 else 16.0 if size <= 4 else 7.0
	row.add_theme_constant_override("separation", int((2.0 if size > 20 else 3.0) * U))
	var low := mag > 0 and mag <= size / 4.0
	for i in size:
		var b := ColorRect.new()
		b.custom_minimum_size = Vector2(w, 16) * U
		b.color = Color(0, 0, 0, 0.5) if i >= mag else (UIStyle.HEMORRHAGE if low else UIStyle.ASH)
		row.add_child(b)
	return row


## Everything carried, by its key; green = in hand. Grows with ammo right after
## a switch.
func _build_rack(lo: int) -> void:
	for c in _rack.get_children():
		c.queue_free()
	var wide := _switch_t > 0.0
	_rack.modulate.a = 1.0 if wide else 0.8
	var av: Array = vm._avail()
	for i in av.size():
		var n: int = av[i]
		var on := n == lo
		var cell := PanelContainer.new()
		var sb := UIStyle.cut_box(Color(0.024, 0.016, 0.008, 0.8), UIStyle.INFECTION if on else UIStyle.BORDER, UIStyle.fade(UIStyle.INFECTION, 0.45) if on and wide else Color.TRANSPARENT, 6 if on and wide else 0, 4.0)
		sb.content_margin_left = 7 * U
		sb.content_margin_right = 7 * U
		sb.content_margin_top = 4 * U
		sb.content_margin_bottom = 4 * U
		cell.add_theme_stylebox_override("panel", sb)
		cell.custom_minimum_size.x = (106 if wide else 64) * U
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", int(2 * U))
		v.add_child(_label(str(i + 1), 10, UIStyle.INFECTION if on else UIStyle.MOSS, 1))
		v.add_child(_label(String(L.NAMES[n]).to_upper(), 13 if wide else 11, UIStyle.ASH if on else UIStyle.MOSS, 1))
		if wide:
			var id: int = L.WEAPON[n]
			var a := "MELEE" if L.data(n).is_melee else "%d / %d" % [vm._ammo[id].mag, vm._ammo[id].reserve]
			v.add_child(_label(a, 10, UIStyle.DIM, 1))
		cell.add_child(v)
		_rack.add_child(cell)


# --------------------------------------------------------------- helpers

func _label(t: String, px: float, col: Color, spacing := 0, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = t
	var f := FontVariation.new()
	f.base_font = UIStyle.font(UIStyle.FONT_MONO)
	f.spacing_glyph = spacing
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", int(px * U))
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Pin `c` to a screen corner, growing away from it, `off` mockup units in.
func _corner(root: Control, c: Control, preset: int, off: Vector2) -> void:
	root.add_child(c)
	c.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE)
	c.grow_horizontal = Control.GROW_DIRECTION_END if off.x > 0 else Control.GROW_DIRECTION_BEGIN
	c.grow_vertical = Control.GROW_DIRECTION_BEGIN
	c.position += off * U
