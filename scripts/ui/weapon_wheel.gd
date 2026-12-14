extends Control
## Weapon and item wheel ("field kit" look): hold Q (the swap_weapon action),
## move the mouse towards a tile, let go to draw that weapon or use that item.
## Picking the weapon in hand puts it away (viewmodel.pick). The camera stops
## turning while it's open; nothing fires. Offers every weapon you carry
## (fp_loadout.available) and the medpacks / bandages you have at least one of.
## Built by viewmodel.gd; checked by test/test_inventory.gd.

const L := preload("res://scripts/3d/fp_loadout.gd")
const RING := 150.0          # canvas px from the centre to each tile
const TILE := Vector2(118, 52)
const HUB := 54.0            # centre disc (covers the crosshair)
const DEAD := 30.0           # mouse travel (px) before a tile lights up

var vm: Node                 # scripts/3d/viewmodel.gd
var hover := -1              # lit tile, -1 = none
var _pick := Vector2.ZERO    # mouse travel since the wheel opened
var _entries: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false


## The tile under direction `v` when there are `n`: tile 0 at the top, then
## clockwise. -1 inside the dead zone.
static func slice_at(v: Vector2, n: int) -> int:
	if n <= 0 or v.length() < DEAD:
		return -1
	var a := atan2(v.x, -v.y) + PI / n
	return int(fposmod(a, TAU) / (TAU / n)) % n


## {loadout = n} for each weapon you carry, then {item = "medpack"} etc. for
## each item you have at least one of.
func entries() -> Array:
	var out: Array = vm._avail().map(func(n: int) -> Dictionary: return {loadout = n})
	for it in vm.items:
		if vm.items[it] > 0:
			out.append({item = it})
	return out


func open() -> void:
	_entries = entries()
	_pick = Vector2.ZERO
	hover = -1
	visible = true
	queue_redraw()


## Mouse moved by `rel` while open.
func steer(rel: Vector2) -> void:
	_pick = (_pick + rel).limit_length(RING)
	hover = slice_at(_pick, _entries.size())
	queue_redraw()


## Shut; draw the lit weapon or use the lit item, unless `cancel`.
func close(cancel := false) -> void:
	visible = false
	if cancel or hover < 0:
		return
	var e: Dictionary = _entries[hover]
	if e.has("loadout"):
		vm.pick(e.loadout)  # the one in hand: put away
	else:
		vm.use_item(e.item)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("swap_weapon"):
		if vm._captured() and not vm._player.is_dead:
			open()
	elif event.is_action_released("swap_weapon") and visible:
		close()
	elif visible and not vm._captured():
		close(true)  # ESC menu opened on top
	elif visible and (event is InputEventMouseMotion or event is InputEventMouseButton):
		if event is InputEventMouseMotion:
			steer(event.relative)
		get_viewport().set_input_as_handled()  # no turning, aiming or firing


## Dimmed screen, a thin ring of tiles (the lit one slides out with green
## corner brackets, the one in hand has a green bar), a needle towards the
## mouse, and the lit choice in the centre.
func _draw() -> void:
	var n := _entries.size()
	if n == 0:
		return
	var c := size / 2.0
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.4))
	draw_arc(c, RING, 0, TAU, 128, UIStyle.fade(UIStyle.MOSS, 0.45), 1.0, true)
	for i in n:
		var e: Dictionary = _entries[i]
		var lit := i == hover
		var p := c + Vector2.from_angle(-PI / 2.0 + TAU * i / n) * (RING + (16.0 if lit else 0.0))
		var r := Rect2(p - TILE / 2.0, TILE)
		draw_rect(r, Color(UIStyle.BUNKER, 0.94))
		draw_rect(r, UIStyle.MOSS if lit else UIStyle.BORDER, false, 1.0)
		if lit:
			_brackets(r.grow(4), 12.0)
		if e.has("loadout") and e.loadout == vm._target():
			draw_rect(Rect2(r.position + Vector2(0, r.size.y - 3), Vector2(r.size.x, 3)), UIStyle.INFECTION)
		var lab := _label(e)
		_text(p + Vector2(0, -3), lab[0], TILE.x, 12, UIStyle.INFECTION if lit else UIStyle.ASH)
		_text(p + Vector2(0, 14), lab[1], TILE.x, 11, UIStyle.MOSS)
	if _pick.length() > DEAD:
		var d := _pick.normalized()
		draw_line(c + d * (HUB + 4.0), c + d * (RING - 34.0), UIStyle.fade(UIStyle.INFECTION, 0.8), 1.5, true)
		draw_circle(c + d * (RING - 34.0), 3.0, UIStyle.INFECTION)
	draw_circle(c, HUB, Color(UIStyle.ABYSS, 0.92))
	draw_arc(c, HUB, 0, TAU, 64, UIStyle.BORDER, 1.0, true)
	if hover >= 0:
		var lab := _label(_entries[hover])
		_text(c + Vector2(0, 2), lab[0], HUB * 2.0 - 4.0, 17, UIStyle.INFECTION, UIStyle.FONT_BODY_BOLD)
		_text(c + Vector2(0, 19), lab[1], HUB * 2.0 - 4.0, 11, UIStyle.MOSS)


## Green corner brackets around `r`, arms `l` long.
func _brackets(r: Rect2, l: float) -> void:
	for k in 4:
		var x: float = r.position.x if k % 2 == 0 else r.end.x
		var y: float = r.position.y if k < 2 else r.end.y
		var sx := 1.0 if k % 2 == 0 else -1.0
		var sy := 1.0 if k < 2 else -1.0
		draw_line(Vector2(x, y), Vector2(x + l * sx, y), UIStyle.INFECTION, 2.0)
		draw_line(Vector2(x, y), Vector2(x, y + l * sy), UIStyle.INFECTION, 2.0)


func _text(p: Vector2, s: String, w: float, px: int, col: Color, f := UIStyle.FONT_MONO) -> void:
	draw_string(UIStyle.font(f), p - Vector2(w / 2.0, 0), s, HORIZONTAL_ALIGNMENT_CENTER, w, px, col)


## [name, detail] for one tile: ammo for a gun, count and heal for an item.
func _label(e: Dictionary) -> Array:
	if e.has("item"):
		var heal: int = Balance.LOOT.heal_medipack if e.item == "medpack" else Balance.LOOT.heal_bandage
		return [String(e.item).to_upper(), "x%d  +%d HP" % [vm.items[e.item], heal]]
	var n: int = e.loadout
	var id: int = L.WEAPON[n]
	var detail := "MELEE" if L.data(n).is_melee else "%d / %d" % [vm._ammo[id].mag, vm._ammo[id].reserve]
	return [String(L.NAMES[n]).to_upper(), detail]
