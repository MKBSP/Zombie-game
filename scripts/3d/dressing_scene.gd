@tool
extends Node3D
## Root of a dressing scene template (scenes/dressing/*.tscn): a little story
## (barricade, pile-up, camp, a bin with trash around it) made of
## dressing_slot.gd children. dressing.gd finds a spot of kind `where`, turns
## the template to fit (local -Z along the road, or out of the wall / kerb;
## local +X toward the kerb for road_side) and rolls each slot. Open one in
## the editor to rearrange it.

## "across_road" | "junction" | "road_side" | "yard" | "back_wall" | "kerb"
@export var where := "across_road"
## Odds of being placed at a chosen spot, calm vs wrecked area.
@export_range(0.0, 1.0) var calm_weight := 0.0
@export_range(0.0, 1.0) var wrecked_weight := 1.0
## Needs this much free ground around its spot (m).
@export var radius := 4.0
## Local XZ rectangle (x, z, width, depth) nothing solid may be placed on: a
## barricade's walkable gap, a burnt car's lane.
@export var keep_clear := Rect2()
