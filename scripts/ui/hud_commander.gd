extends Control
## Zombie commander HUD, the "boxed register" of the HUD kit mockup (v4,
## https://claude.ai/artifact/5hAuRpAShsPkGvKjN127Mc), laid out like Age of
## Empires II: one panel along the bottom with three fixed slots (commands |
## selection | map). Only the middle slot's content changes with the selection,
## so nothing moves. Above it: control groups (left) and F1 for the controls
## (right). Top left: horde / survivors-seen stats and the event feed, which
## names map squares (A-F, 1-4, commander_map.gd square()). Built by
## commander.gd, which puts its map in `map_slot`; reads the commander's state.

const Z := preload("res://scripts/3d/zombie_3d.gd")
const Map := preload("res://scripts/3d/commander_map.gd")
const U := 0.8                 # mockup units (1600 wide) -> 1280 canvas px
const PANEL_H := 240.0
const FEED_S := 6.0
const FEED_MAX := 4
const COLS := 8                # selection cards per row; two rows, then +N
const SHOWN := 16
const VARIANT_COL := [UIStyle.INFECTION, UIStyle.FAST_CYAN, UIStyle.FAT_AMBER, UIStyle.INFECTION]
const HELP := """WASD / SCREEN EDGE  PAN        Q E / MIDDLE-DRAG  ROTATE      HOME  NORTH
WHEEL  ZOOM                    LMB  SELECT / DRAG A BOX      SHIFT  ADD      CTRL+A  ALL
RMB  MOVE / ATTACK             CTRL+1-9  SAVE GROUP          1-9  RECALL
MAP: LMB LOOK THERE · RMB SEND THE SELECTION        ESC  CLEAR, THEN MENU      TAB  SHOOTER"""

var cmd: Node3D                # scripts/3d/commander.gd
var map_slot: VBoxContainer
var _panel: PanelContainer
var _horde: Label
var _seen: Label
var _feed: VBoxContainer
var _groups: HBoxContainer
var _help: PanelContainer
var _btns := {}                # id -> [Button, on-colour]
var _title: Label
var _cards: GridContainer
var _detail: HBoxContainer
var _explored: Label
var _sig := ""
var _refresh_t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = get_window().theme

	var top := HBoxContainer.new()  # top left: stats
	top.add_theme_constant_override("separation", int(8 * U))
	_horde = _stat(top, "HORDE", UIStyle.INFECTION)
	_seen = _stat(top, "SURVIVORS SEEN", UIStyle.ASH)
	top.position = Vector2(28, 28) * U
	add_child(top)
	_feed = VBoxContainer.new()
	_feed.add_theme_constant_override("separation", int(6 * U))
	_feed.position = Vector2(28, 92) * U
	add_child(_feed)

	_panel = PanelContainer.new()  # the bottom panel
	var sb := StyleBoxFlat.new()
	sb.bg_color = UIStyle.fade(UIStyle.BUNKER, 0.96)
	sb.border_color = UIStyle.BORDER
	sb.border_width_top = 1
	sb.content_margin_left = 24 * U
	sb.content_margin_right = 24 * U
	sb.content_margin_top = 14 * U
	sb.content_margin_bottom = 14 * U
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks on it never reach the world
	_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_panel.offset_top = -PANEL_H * U
	add_child(_panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(22 * U))
	_panel.add_child(row)
	row.add_child(_commands())
	row.add_child(_vdiv())
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", int(8 * U))
	_title = _label("", 11, UIStyle.MOSS, 4)
	mid.add_child(_title)
	_cards = GridContainer.new()
	_cards.columns = COLS
	_cards.add_theme_constant_override("h_separation", int(6 * U))
	_cards.add_theme_constant_override("v_separation", int(6 * U))
	mid.add_child(_cards)
	_detail = HBoxContainer.new()
	_detail.add_theme_constant_override("separation", int(18 * U))
	mid.add_child(_detail)
	row.add_child(mid)
	row.add_child(_vdiv())
	map_slot = VBoxContainer.new()
	map_slot.custom_minimum_size.x = 268 * U
	map_slot.add_theme_constant_override("separation", int(6 * U))
	row.add_child(map_slot)

	_groups = HBoxContainer.new()  # above the panel, left
	_groups.add_theme_constant_override("separation", int(4 * U))
	_groups.position = Vector2(28 * U, 0)
	add_child(_groups)
	var f1 := HBoxContainer.new()  # above the panel, right
	f1.add_theme_constant_override("separation", int(6 * U))
	f1.add_child(_key("F1", UIStyle.MOSS))
	f1.add_child(_label("CONTROLS", 12, UIStyle.MOSS, 4))
	f1.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE)
	f1.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	f1.grow_vertical = Control.GROW_DIRECTION_BEGIN
	f1.position += Vector2(-28, -252) * U
	add_child(f1)
	_help = PanelContainer.new()
	_help.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.fade(UIStyle.BAR_BG, 0.92), UIStyle.BORDER))
	_help.add_child(_label(HELP, 12, UIStyle.ASH, 1))
	_help.visible = false
	add_child(_help)
	_fit_buttons.call_deferred()  # label sizes are known once they're in the tree


func _fit_buttons() -> void:
	for id in _btns:
		_btns[id][0].custom_minimum_size.x = _btns[id][2].get_combined_minimum_size().x + 18 * U


## Map placed by commander.gd: it fills the slot's width; caption under it.
func set_map(map: Control) -> void:
	map_slot.add_child(map)
	var cap := HBoxContainer.new()
	_explored = _label("EXPLORED 0%", 11, UIStyle.MOSS, 4)
	_explored.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cap.add_child(_explored)
	cap.add_child(_label("N ↑", 11, UIStyle.MOSS, 4))
	map_slot.add_child(cap)


## True over anything that should stop edge panning and world clicks.
func over_hud(p: Vector2) -> bool:
	return _panel.get_global_rect().has_point(p) or (_help.visible and _help.get_global_rect().has_point(p))


func toggle_help() -> void:
	_help.visible = not _help.visible
	_help.reset_size()
	_help.position = Vector2((size.x - _help.size.x) / 2, size.y - PANEL_H * U - _help.size.y - 40 * U)


## A line in the feed, with the map square when it happened somewhere.
func event(text: String, col: Color, at := Vector3.INF) -> void:
	if _feed.get_child_count() > 0 and _feed.get_child(0).get_meta("text") == text:
		_feed.get_child(0).set_meta("t", FEED_S)  # the same again: refresh, don't stack
		return
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.024, 0.016, 0.008, 0.82)
	sb.border_color = col
	sb.border_width_left = int(3 * U)
	sb.content_margin_left = 12 * U
	sb.content_margin_right = 12 * U
	sb.content_margin_top = 5 * U
	sb.content_margin_bottom = 5 * U
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_child(_label(text.to_upper(), 14, col, 2))
	if at != Vector3.INF and cmd._map:
		h.add_child(_label("·  " + Map.square(at, cmd._map.rect), 12, UIStyle.MOSS, 2))
	p.add_child(h)
	p.set_meta("text", text)
	p.set_meta("t", FEED_S)
	_feed.add_child(p)
	_feed.move_child(p, 0)
	while _feed.get_child_count() > FEED_MAX:
		var old := _feed.get_child(_feed.get_child_count() - 1)
		_feed.remove_child(old)
		old.queue_free()


func _process(delta: float) -> void:
	for p in _feed.get_children():
		var t: float = p.get_meta("t") - delta
		p.set_meta("t", t)
		p.modulate.a = clampf(t, 0.0, 1.0)
		if t <= 0.0:
			p.queue_free()
	if not is_visible_in_tree():
		return
	_groups.position.y = size.y - 252 * U - _groups.size.y
	_refresh_t -= delta
	if _refresh_t > 0.0:
		return
	_refresh_t = 0.2
	var units: Array = cmd._units()
	_horde.text = str(units.size())
	_seen.text = str(cmd._fog.visible_enemies.filter(func(e): return is_instance_valid(e) and not e.is_in_group("shooter")).size()) if cmd._fog else "0"
	if _explored and cmd._map:
		_explored.text = "EXPLORED %.1f%%" % (cmd._map.explored * 100.0)
	_update_groups()
	_update_buttons()
	var sel: Array = cmd.selected.filter(func(z): return is_instance_valid(z) and not z.is_dead)
	var sig := ",".join(sel.map(func(z): return "%d:%d:%s:%s" % [z.get_instance_id(), z.hp, _doing(z), Map.square(z.global_position, cmd._map.rect) if cmd._map else ""]))
	if sig == _sig:
		return
	_sig = sig
	_update_selection(sel)


# ------------------------------------------------------------- commands

func _commands() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 356 * U
	v.add_theme_constant_override("separation", int(6 * U))
	v.add_child(_label("STANCE", 11, UIStyle.MOSS, 4))
	v.add_child(_btn_row([
		["aggr", "Z", "AGGRESSIVE", UIStyle.HEMORRHAGE, func(): cmd._combat(Z.Combat.AGGRESSIVE)],
		["hold", "X", "HOLD", UIStyle.HOLD_BLUE, func(): cmd._combat(Z.Combat.HOLD)]]))
	v.add_child(_btn_row([
		["free", "C", "FREE", UIStyle.ASH, func(): cmd._movement(Z.Movement.FREE, 0)],
		["patrol", "V", "PATROL", UIStyle.PATROL_PURPLE, func(): cmd._movement(Z.Movement.PATROL, 0)]]))
	v.add_child(_btn_row([
		["flee0", "B", "FLEE · SEEN", UIStyle.LURE_YELLOW, func(): cmd._movement(Z.Movement.FLEE, Z.FleeTrigger.ON_SIGHT)],
		["flee1", "", "FLEE · HIT", UIStyle.LURE_YELLOW, func(): cmd._movement(Z.Movement.FLEE, Z.FleeTrigger.ON_DAMAGE)],
		["flee2", "", "FLEE · IDLE", UIStyle.LURE_YELLOW, func(): cmd._movement(Z.Movement.FLEE, Z.FleeTrigger.IDLE)]]))
	var orders := _label("ORDERS", 11, UIStyle.MOSS, 4)
	v.add_child(orders)
	v.add_child(_btn_row([
		["rally", "G", "RALLY", UIStyle.LURE_YELLOW, func(): cmd._key_rally()],
		["fast", "F", "MERGE 2 › FAST", UIStyle.FAST_CYAN, func(): cmd._merge(Z.Variant.FAST)],
		["fat", "T", "MERGE 3 › FAT", UIStyle.FAT_AMBER, func(): cmd._merge(Z.Variant.FAT)]]))
	return v


func _btn_row(defs: Array) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(6 * U))
	for d in defs:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(d[4])
		var inner := HBoxContainer.new()
		inner.add_theme_constant_override("separation", int(8 * U))
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		if d[1] != "":
			inner.add_child(_label(d[1], 11, UIStyle.DIM, 0))
		inner.add_child(_label(d[2], 12, UIStyle.MOSS, 2))
		b.add_child(inner)
		b.custom_minimum_size.y = 26 * U
		_btns[d[0]] = [b, d[3], inner]
		h.add_child(b)
	return h


## Lights up what the selection is doing now (its first zombie, as in 2D).
func _update_buttons() -> void:
	var on := {}
	var z0 = cmd.selected[0] if not cmd.selected.is_empty() and is_instance_valid(cmd.selected[0]) else null
	if z0:
		on["aggr" if z0.combat_stance == Z.Combat.AGGRESSIVE else "hold"] = true
		match z0.movement_mode:
			Z.Movement.FREE: on["free"] = true
			Z.Movement.PATROL: on["patrol"] = true
			Z.Movement.FLEE: on["flee%d" % z0.flee_trigger] = true
	if cmd._rally_armed:
		on["rally"] = true
	for id in _btns:
		var b: Button = _btns[id][0]
		var col: Color = _btns[id][1]
		var lit: bool = on.has(id)
		var sb := UIStyle.cut_box(UIStyle.fade(col, 0.12) if lit else Color(0.055, 0.04, 0.024, 0.95),
				col if lit else UIStyle.BORDER, UIStyle.fade(col, 0.45) if lit else Color.TRANSPARENT, 6 if lit else 0, 4.0)
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, sb)
		var labels: Array = _btns[id][2].get_children()
		labels[-1].add_theme_color_override("font_color", col if lit else (col if id in ["rally", "fast", "fat"] else UIStyle.MOSS))
		if labels.size() > 1:
			labels[0].add_theme_color_override("font_color", col if lit else UIStyle.DIM)


func _update_groups() -> void:
	var g: Dictionary = cmd._groups
	if _groups.get_child_count() == 0:
		for i in range(1, 10):
			var p := PanelContainer.new()
			p.custom_minimum_size.x = 46 * U
			var h := HBoxContainer.new()
			var k := _label(str(i), 12, UIStyle.DIM)
			k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(k)
			h.add_child(_label("–", 12, UIStyle.DIM))
			p.add_child(h)
			_groups.add_child(p)
	for i in range(1, 10):
		var units: Array = g.get(i, []).filter(func(z): return is_instance_valid(z) and not z.is_dead)
		var p: PanelContainer = _groups.get_child(i - 1)
		var full := not units.is_empty()
		p.add_theme_stylebox_override("panel", UIStyle.cut_box(Color(0.024, 0.016, 0.008, 0.85), UIStyle.BORDER if full else UIStyle.BORDER_DIM, Color.TRANSPARENT, 0, 3.0))
		var labels := p.get_child(0).get_children()
		labels[0].add_theme_color_override("font_color", UIStyle.ASH if full else UIStyle.DIM)
		labels[1].text = str(units.size()) if full else "–"
		labels[1].add_theme_color_override("font_color", UIStyle.INFECTION if full else UIStyle.DIM)


# ------------------------------------------------------------ selection

func _update_selection(sel: Array) -> void:
	for c in _cards.get_children():
		c.queue_free()
	for c in _detail.get_children():
		c.queue_free()
	_cards.visible = sel.size() > 1
	_detail.visible = sel.size() == 1
	if sel.is_empty():
		_title.text = "NOTHING SELECTED  ·  CLICK A ZOMBIE, DRAG A BOX, OR CTRL+A FOR ALL"
		return
	if sel.size() == 1:
		_title.text = "SELECTED 1"
		_build_detail(sel[0])
		return
	var avg := 0.0
	for z in sel:
		avg += float(z.hp) / z.max_hp
	_title.text = "SELECTED %d  ·  AVG HP %d%%" % [sel.size(), roundi(avg / sel.size() * 100.0)]
	for i in mini(sel.size(), SHOWN if sel.size() <= SHOWN else SHOWN - 1):
		_cards.add_child(_card(sel[i]))
	if sel.size() > SHOWN:
		var more := PanelContainer.new()
		more.add_theme_stylebox_override("panel", UIStyle.cut_box(Color(0.055, 0.04, 0.024, 0.95), UIStyle.BORDER, Color.TRANSPARENT, 0, 4.0))
		more.add_child(_label("+%d" % (sel.size() - SHOWN + 1), 14, UIStyle.MOSS))
		_cards.add_child(more)


func _card(z) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UIStyle.cut_box(Color(0.055, 0.04, 0.024, 0.95), UIStyle.BORDER, Color.TRANSPARENT, 0, 4.0))
	p.custom_minimum_size.x = 76 * U
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", int(3 * U))
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var doll := Doll.new()
	doll.setup(z)
	doll.custom_minimum_size = Vector2(22, 34) * U
	doll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(doll)
	v.add_child(_hp_bar(z, 60 * U, 4 * U))
	var doing := _doing(z)
	v.add_child(_label(doing, 10, _doing_col(doing), 1, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(_label(Map.square(z.global_position, cmd._map.rect) if cmd._map else "", 10, UIStyle.MOSS, 2, HORIZONTAL_ALIGNMENT_CENTER))
	p.add_child(v)
	return p


func _build_detail(z) -> void:
	var doll := Doll.new()
	doll.setup(z)
	doll.custom_minimum_size = Vector2(70, 112) * U
	_detail.add_child(doll)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", int(7 * U))
	info.add_child(_label("%s ZOMBIE" % Z.NAMES[z.variant].to_upper(), 18, VARIANT_COL[z.variant], 3))
	var hl := HBoxContainer.new()
	hl.add_theme_constant_override("separation", int(10 * U))
	hl.add_child(_hp_bar(z, 200 * U, 6 * U))
	hl.add_child(_label("%d / %d" % [z.hp, z.max_hp], 14, UIStyle.ASH))
	info.add_child(hl)
	var doing := _doing(z)
	var lost: Array = z.parts.keys().filter(func(k): return k != "body" and z.parts[k] <= 0)
	var rows := [
		["DOING", doing, _doing_col(doing)],
		["STANCE", "%s · %s" % ["AGGRESSIVE" if z.combat_stance == Z.Combat.AGGRESSIVE else "HOLD",
			["FREE", "FLEE", "PATROL"][z.movement_mode]], UIStyle.ASH],
		["WHERE", Map.square(z.global_position, cmd._map.rect) if cmd._map else "", UIStyle.ASH],
		["LOST", ", ".join(lost.map(func(k): return k.replace("_l", " L").replace("_r", " R").to_upper())) if not lost.is_empty() else "NOTHING", UIStyle.HEMORRHAGE if not lost.is_empty() else UIStyle.MOSS],
		["STATS", "SPEED %.1f M/S · SIGHT %d M · BITE %d" % [z.speed, roundi(z.vision_m), z.damage_per_hit], UIStyle.ASH],
	]
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", int(14 * U))
	grid.add_theme_constant_override("v_separation", int(4 * U))
	for r in rows:
		grid.add_child(_label(r[0], 11, UIStyle.MOSS, 4))
		grid.add_child(_label(r[1], 13, r[2], 2))
	info.add_child(grid)
	_detail.add_child(info)


## What a zombie is doing, in a word.
static func _doing(z) -> String:
	if z.merging:
		return "MERGING"
	if z._chasing != null or z.attack_target != null:
		return "CHASING"
	if z._search_t > 0.0:
		return "SEARCHING"
	if z._fled:
		return "FLEEING"
	if z.command_mode or Vector2(z.velocity.x, z.velocity.z).length() > 0.3:
		return "MOVING"
	if z.movement_mode == Z.Movement.PATROL:
		return "PATROL"
	return "IDLE"


static func _doing_col(d: String) -> Color:
	match d:
		"CHASING": return Color("ff6a60")
		"SEARCHING", "FLEEING": return UIStyle.LURE_YELLOW
		"MOVING", "MERGING", "PATROL": return UIStyle.ASH
	return UIStyle.MOSS


func _hp_bar(z, w: float, h: float) -> ColorRect:
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.7)
	bg.custom_minimum_size = Vector2(w, h)
	var frac := clampf(float(z.hp) / z.max_hp, 0.0, 1.0)
	var fill := ColorRect.new()
	fill.color = UIStyle.hp_color(frac)
	fill.size = Vector2(w * frac, h)
	bg.add_child(fill)
	return bg


# --------------------------------------------------------------- helpers

func _stat(parent: Control, k: String, col: Color) -> Label:
	var p := PanelContainer.new()
	var sb := UIStyle.cut_box(Color(0.024, 0.016, 0.008, 0.88), UIStyle.BORDER, Color.TRANSPARENT, 0, 4.0)
	sb.content_margin_left = 14 * U
	sb.content_margin_right = 14 * U
	sb.content_margin_top = 7 * U
	sb.content_margin_bottom = 7 * U
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(10 * U))
	h.add_child(_label(k, 11, UIStyle.MOSS, 4))
	var v := _label("0", 20, col)
	h.add_child(v)
	p.add_child(h)
	parent.add_child(p)
	return v


func _key(t: String, col: Color) -> PanelContainer:
	var k := PanelContainer.new()
	var sb := UIStyle.cut_box(col, col, Color.TRANSPARENT, 0, 3.0)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	k.add_theme_stylebox_override("panel", sb)
	k.add_child(_label(t, 11, UIStyle.ASH))
	return k


func _vdiv() -> ColorRect:
	var d := ColorRect.new()
	d.color = UIStyle.BORDER
	d.custom_minimum_size.x = 1
	return d


func _label(t: String, px: float, col: Color, spacing := 0, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = t
	var f := FontVariation.new()
	f.base_font = UIStyle.font(UIStyle.FONT_MONO)
	f.spacing_glyph = spacing
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", int(px * U))
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## The body diagram: six parts in the variant's colour; a lost part is a
## red outline; the master wears a crown. Drawn in the mockup's 20 x 34 box.
class Doll extends Control:
	var col := UIStyle.INFECTION
	var lost: Array = []
	var weak := false
	var fat := false
	var master := false

	func setup(z) -> void:
		col = [UIStyle.INFECTION, UIStyle.FAST_CYAN, UIStyle.FAT_AMBER, UIStyle.INFECTION][z.variant]
		lost = z.parts.keys().filter(func(k): return z.parts[k] <= 0)
		weak = float(z.hp) / z.max_hp < 0.3
		fat = z.variant == Z.Variant.FAT
		master = z.variant == Z.Variant.MASTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var k := minf(size.x / 20.0, size.y / 34.0)
		var o := (size - Vector2(20, 34) * k) / 2.0
		var w := 1.5 if fat else 0.0
		var fill := UIStyle.fade(col, 0.55 if weak else 0.9)
		var parts := {
			body = Rect2(6.8 - w, 10, 6.4 + 2 * w, 10.5),
			arm_l = Rect2(3.2 - w, 10.4, 2.6, 9.5), arm_r = Rect2(14.2 + w, 10.4, 2.6, 9.5),
			leg_l = Rect2(6.9 - w / 2, 21.4, 2.7, 11.6), leg_r = Rect2(10.4 + w / 2, 21.4, 2.7, 11.6)}
		for p in parts:
			var r: Rect2 = parts[p]
			r = Rect2(o + r.position * k, r.size * k)
			if p in lost:
				draw_rect(r, UIStyle.HEMORRHAGE, false, 1.0)
			else:
				draw_rect(r, fill)
		var head := o + Vector2(10, 6.4) * k
		if "head" in lost:
			draw_arc(head, 3 * k, 0, TAU, 16, UIStyle.HEMORRHAGE, 1.0)
		else:
			draw_circle(head, 3 * k, fill)
		if master:
			var crown := PackedVector2Array([Vector2(6.5, 1.2), Vector2(8, 2.6), Vector2(10, 0.6), Vector2(12, 2.6), Vector2(13.5, 1.2), Vector2(13.5, 3.2), Vector2(6.5, 3.2)])
			for i in crown.size():
				crown[i] = o + crown[i] * k
			draw_colored_polygon(crown, UIStyle.LURE_YELLOW)
