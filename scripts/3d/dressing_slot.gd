@tool
extends Marker3D
## One slot of a dressing scene template (scenes/dressing/*.tscn, root
## dressing_scene.gd): "maybe put one of these here". The generator
## (dressing.gd place_scene) rolls the slots in child order. Its transform is
## where the item stands (yaw only); the Marker3D cross shows it in the editor.

## Item ids from dressing.gd ITEMS ("car", "barrier", "trash", ...): one is picked.
@export var pick: PackedStringArray = []
## Odds the slot is used at all.
@export_range(0.0, 1.0) var chance := 1.0
## Random turn either way, degrees.
@export var yaw_jitter_deg := 0.0
## Only where the map is wrecked.
@export var wrecked_only := false
## Solid items may come out burnt or burning where it's wrecked (Balance odds).
@export var may_burn := false
## Force a Prop3D state: 1 burnt, 2 burning (burning only where it's wrecked;
## burnt elsewhere). -1 = don't.
@export var force_state := -1
## If this slot isn't placed (odds or no room), the rest of the scene isn't
## either: the bin the trash belongs around.
@export var anchor := false
