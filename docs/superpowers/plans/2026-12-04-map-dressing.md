# Map Dressing Generator Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fill the 3D city with cars, street furniture, trash, plants and small scenes, placed by rules from a match seed, new every match, the same on every machine, with a sample street in the museum gym to tune it.

**Architecture:** A `Dressing` node in `city.tscn` runs once at match start. It first seeds the calm/wrecked zone map (`zones.gd`, shared with the street lights). After the lamps are placed, it finds spots from the map's own data (road strip UVs, a street-distance grid, wall raycasts), rolls items and scene templates per pass with its own seeded RNG, and places them. Then the commander bakes the navmesh. Solid items are `Prop3D`, which is carved from the navmesh. Pushables are a new `Pushable3D` rigid body with an owner check. Plants go into bendable MultiMeshes.

**Tech Stack:** Godot 4.6.3 (Forward+), GDScript, headless `SceneTree` test scripts in `test/`, Blender 4 for the gym crop.

**Spec:** `docs/superpowers/specs/2026-12-04-map-dressing-design.md`

## Global Constraints

- **Engine and tools:** Godot 4.6.3, binary `"/Applications/Godot 2.app/Contents/MacOS/Godot"` (below: `$GODOT`).
- **Editor open or closed:**
  - Check `pgrep -fl Godot` first.
  - **Editor open:** game files are edited through the godot-ai MCP. Tests run in a scratch copy: `rsync -a --delete --exclude .git ~/Desktop/zombie-game/ $SCRATCH/zg/`, then `$GODOT --headless --path $SCRATCH/zg --script test/<t>.gd`.
  - **Editor closed:** edit files directly and run tests on the repo.
- **Tests:** `extends SceneTree`; load scripts with `load("res://...")`, never a bare `class_name`. Print `ALL PASS` or `FAILURES: n`, and `quit(0)` on pass. Copy the `_check(name, ok)` helper from `test/test_street_lights.gd`.
- **Git:** no commits unless Mads asks, and never `git push`. At the end, suggest a 1–2 phrase commit message with no attribution trailer.
- **Tuning numbers:** every number lives in `scripts/balance.gd` → `const DRESSING`. Tuned copies at runtime are `Balance.DRESSING.duplicate(true)`; a const dictionary is read-only.
- **Determinism:**
  - The generator never calls the global `randi()`, `randf()` or `Array.shuffle()`. Each pass has its own `RandomNumberGenerator` seeded with `hash([seed, "<pass name>"])`.
  - Spots and items are visited in a fixed order.
  - Raycasts only hit the static map. Overlap between new items uses the generator's own bookkeeping, because a new body isn't in the physics space until the next physics step.
- **Physics layers:**
  - Existing: 1 = world, solid props and the player; 2 = zombies; 4 (value 8) = NPCs; 5 (16) = lamp debris; 6 (32) = zombie hitboxes; 7 (64) = loot.
  - **New:** layer 8 = `SHARED_LAYER := 128` (bags, bins, carts: these stop bullets) and layer 10 = `DECOR_LAYER := 512` (loose trash: bullets pass through it; 9 is the museum's grab areas).
  - The navmesh bakes mask 1 only, so pushables never block paths.
- **Rules from the spec:**
  - Every road keeps a walkable lane, and every barricade leaves a gap.
  - Fire only appears in wrecked areas.
  - About 40% of each match is wrecked.
  - The generator's share of load time is ≤ ~3 s.

## Review Focus

1. **Restart, or quit to menu and press PLAY again.** Expected: a new layout, and no leftover static state. The `Zones` statics and the generator's caches must not leak between matches. → Task 4 test `same seed after another seed is unchanged`.
2. **Items at kerbs and road edges.** Roads sit at y≈0.02 and ground at 0. Expected: nothing floats or sinks. → Task 4 test `items sit on the ground`.
3. **The player start and the horde spawn point.** Expected: nothing solid lands on them. → Task 4 test `spawn points stay clear`.
4. **Street lamps placed in the same frame.** Expected: no bin or car inside a lamp pole. → Task 4 test `no solid item within lamp_clear_m of a lamp`.
5. **REROLL pressed many times in the gym.** Expected: old items are freed, the navmesh is rebaked, and the counts stay stable. → Task 8 test `reroll x5 leaves exactly one layout`.

---

### Task 1: Zones: calm/wrecked map per match

**Files:**
- Create: `scripts/3d/zones.gd`
- Modify: `scripts/3d/street_light.gd:64-79` (`damage_at`, `roll`)
- Modify: `scripts/3d/street_lights.gd` (add `rebuild()`)
- Modify: `scripts/balance.gd` (add `const DRESSING` with `force_seed = 0`, `wrecked_share = 0.4`, `zone_blend = 0.15`)
- Test: `test/test_zones.gd`; `test/test_street_lights.gd` must still pass.

**Interfaces:**
- Produces (`zones.gd`, `extends RefCounted`, all static):
  - `static var seed: int = Balance.STREET_LIGHTS.seed`
  - `static var override := -1.0`: when ≥ 0, `damage_at` returns it (the gym's CALM/WRECKED switch).
  - `static func setup(seed_: int, rect: Rect2, wrecked_share: float) -> void`
  - `static func damage_at(pos: Vector3) -> float`: 0 = calm, 1 = wrecked.
  - `static func is_wrecked(pos: Vector3) -> bool`: `damage_at(pos) >= 0.5`.
- Produces (`street_lights.gd`): `func rebuild() -> void` frees the lamps and places them again on the next physics frame.

- [ ] **Step 1: Write `test/test_zones.gd`**
  - `deterministic`: `setup(7, R, 0.4)` twice gives the same `damage_at` at 50 sample points.
  - `seeds differ`: seeds 7 and 8 differ at ≥ 10 of the 50 points.
  - `share holds`: for seeds 1..20 on `R = Rect2(-160, -97, 250, 170)`, the share of a 40×30 sample grid with `is_wrecked` is within 0.40 ± 0.06 for every seed.
  - `override`: `override = 1.0` makes `damage_at` return 1.0 everywhere; reset to -1 afterwards.
  - `default unchanged`: before any `setup`, `damage_at` equals the old formula `smoothstep(-0.45, 0.45, noise)` with seed 1337. Compute it inline in the test.
- [ ] **Step 2: Run it.** Expected: FAIL (`zones.gd` missing).
- [ ] **Step 3: Implement `zones.gd`.**
  - `FastNoiseLite` with `FRACTAL_NONE` and frequency `1 / STREET_LIGHTS.decay_zone_m`, as today.
  - `setup` samples the noise on a 32×32 grid over `rect`. The threshold is the `(1 - share)` quantile of those samples.
  - `damage_at = smoothstep(thr - zone_blend, thr + zone_blend, n)`. Before `setup`, use `thr = 0` with blend `0.45`, which is today's look.
- [ ] **Step 4: Point the lamps at the zones.** In `street_light.gd`, `damage_at` returns `Zones.damage_at(pos)`, and `roll` seeds with `Zones.seed` instead of `S.seed`. Add `rebuild()` to `street_lights.gd`.
- [ ] **Step 5: Run `test_zones.gd` and `test_street_lights.gd`.** Expected: both `ALL PASS`.

### Task 2: Pushable3D: shoot it, shove it, one owner

**Files:**
- Create: `scripts/3d/pushable_3d.gd`
- Modify: `scripts/3d/prop_3d.gd`:
  - Extract the bounds loop into `static func bounds_of(root: Node3D, inst: Node3D) -> AABB`.
  - Add `@export var kind := ""`, and call `add_to_group(kind)` in `_ready` when it is set.
- Modify: `scripts/3d/impact_fx.gd`:
  - Add `const DECOR_LAYER := 256` and `const SHARED_LAYER := 128`.
  - `SHOT_MASK` also excludes `DECOR_LAYER`.
  - Add `shot_through`.
- Modify: `scripts/3d/viewmodel.gd` `_shoot` (~1150) and `scripts/3d/npc_3d.gd` shot loop (~550): call `ImpactFx.shot_through` once per pellet.
- Modify: `balance.gd` `DRESSING`: add `mass = {bag = 4.0, bin = 8.0, cart = 15.0, trash = 0.3}` and `shot_impulse = 1.5`.
- Test: `test/test_pushable.gd`

**Interfaces:**
- Produces (`pushable_3d.gd`, `extends RigidBody3D`, no `class_name`):
  - Exports: `model: PackedScene`, `mesh: Mesh` (used when `model` is null, for code-made trash), `kind := ""` (also its group), `shared := true`, `surface := "ground"`, `mass_kg := 1.0`.
  - `func is_owner() -> bool`: `not shared or multiplayer.is_server()`.
  - `func push(impulse: Vector3, at: Vector3) -> void`: does nothing unless `is_owner()`. This is the one place every push goes through.
  - `func take_hit(damage: float, pos: Vector3, dir: Vector3) -> void`: calls `push(dir * Balance.DRESSING.shot_impulse * mass_kg, pos)`.
  - On `_ready`:
    - Layer = `SHARED_LAYER` if `shared`, else `DECOR_LAYER`.
    - Mask = `1 | 2 | 8 | SHARED_LAYER | DECOR_LAYER`. The player is on layer 1, so players, zombies and NPCs shove it. Their masks don't include these layers, so they walk on unblocked.
    - Box collider from `Prop3D.bounds_of`.
    - Starts `sleeping`.
    - `freeze = not is_owner()`.
- Produces (`impact_fx.gd`): `static func shot_through(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, dir: Vector3) -> void` casts one ray with mask `DECOR_LAYER` and calls `take_hit(0, pos, dir)` on what it hits.

- [ ] **Step 1: Write `test/test_pushable.gd`.** Build a floor and a wall with `StaticBody3D` boxes on layer 1, then check:
  - `shared bag stops a shot ray`: a `SHOT_MASK` ray hits the bag, not the wall behind it.
  - `loose trash lets a shot through`: a `SHOT_MASK` ray hits the wall.
  - `shot_through moves the trash`: its position changes by > 0.05 m within 30 physics frames.
  - `take_hit moves a shared bag`.
  - `walking shoves it`: a `CharacterBody3D` on layer 1 with mask 1, `move_and_slide` toward the bag at 4 m/s for 60 frames. The bag moves > 0.3 m and the body ends > 2 m past its start, so it was not blocked.
  - `not in the navmesh`: `collision_layer & 1 == 0` for both kinds.
  - `single player owns it`: `is_owner()` is true.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement** `pushable_3d.gd`, `Prop3D.bounds_of` and `kind`, then the `ImpactFx` changes and the two `shot_through` calls. Each call goes from the shot origin to the hit position, or to `origin + dir * max_range_m` on a miss.
- [ ] **Step 4: Run it, plus `test_impact_fx.gd`, `test_loot_3d.gd` and `test_street_lights.gd`.** Expected: `ALL PASS` for all four.

### Task 3: Spot finding (pure)

**Files:**
- Create: `scripts/3d/dressing_spots.gd` (`extends RefCounted`, all static)
- Test: `test/test_dressing_spots.gd`

**Interfaces:**
- Consumes: `street_lights.gd` `kerb_spots(tris, uvs, spacing, offset)` and `on_road(p, tris)`.
- Produces:
  - `static func parking(tris: PackedVector3Array, uvs: PackedVector2Array, spacing: float, inset: float) -> Array[Dictionary]`
    - Returns `{pos, out, along}`: kerb spots moved `inset` *into* the road (`kerb_spots` with `offset = -inset`), keeping only those where `overlap_count == 1`.
  - `static func overlap_count(p: Vector3, tris: PackedVector3Array) -> int`: how many road triangles contain p. 2 or more = a junction.
  - `static func centre_spots(tris: PackedVector3Array, uvs: PackedVector2Array, spacing: float) -> Array[Dictionary]`
    - Returns `{pos, along, half_width}` on the centreline (v = 0), every `spacing` metres along u, with `overlap_count == 1`.
  - `static func junctions(tris: PackedVector3Array, cell: float) -> PackedVector3Array`: centres of clusters of grid cells with `overlap_count >= 2`. Merge clusters closer than 8 m.
  - `static func street_grid(strips: PackedVector3Array, rect: Rect2, cell: float) -> Dictionary`
    - Returns `{rect, cell, w, h, dist: PackedFloat32Array}`. Rasterise all strip triangles (roads, footways, cycleways, pedestrian areas), then BFS the distance in metres to the nearest street cell.
    - It is computed from mesh data, so the headless server needs no PNG.
  - `static func dist_to_street(grid: Dictionary, p: Vector3) -> float`

- [ ] **Step 1: Write the test.** Use the straight 100 m × 7 m road from `test_street_lights.gd`, plus a second road crossing it at x = 50.
  - `parking inset`: every spot is 1.3 m inside a kerb (`|z| = 2.2`) and `along` is parallel to ±X.
  - `no parking in the junction`: no spot has `|x - 50| < 3.5`.
  - `one junction found`: within 1 m of (50, 0, 0).
  - `centre spots on the centreline`: `|z| < 0.01` and `half_width == 3.5`.
  - `street distance`: `dist_to_street` at (20, 0, 13.5) is 10 ± 1 m with `cell = 1`.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement `dressing_spots.gd`.**
- [ ] **Step 4: Run it.** Expected: `ALL PASS`.

### Task 4: Generator core plus road rules, wired into the city

**Files:**
- Create: `scripts/3d/dressing.gd`
- Modify: `scenes/game/city.tscn`: add a `Dressing` node (script `dressing.gd`) after `City` and before `StreetLights`.
- Modify: `scripts/3d/commander.gd`:
  - Add `@export var dressing_path: NodePath = ^"../../Dressing"`. The rig lives under the scene root; match how `lights_path` resolves.
  - In `_bake_nav`, after the lamps: if the dressing node exists, await its `generated` unless `done`, then `add_to_group("nav_source")`.
  - Crates are seeded with `GameState.world_seed` instead of `Balance.LOOT_3D.seed`.
  - Add `func rebake_nav() -> void`, which re-runs `_region.bake_navigation_mesh(true)`.
- Modify: `scripts/test/test_hud.gd` `_adapt_eyes`: the hint line ends with `  seed %d` % `GameState.world_seed`.
- Modify: `balance.gd` `DRESSING`. Starting values:
  - Parking: `park_spacing_m = 6.5`, `park_inset_m = 1.3`, `park_chance = {calm = 0.45, wrecked = 0.3}`.
  - Wrecked cars: `angled_chance = 0.6` (wrecked only), `burnt_chance = 0.5` and `burning_chance = 0.15` (both wrecked only).
  - Lanes: `lane_clear_m = 0.6` (a car's footprint stops this far short of the centreline).
  - Main street: `big_vehicle_chance = 0.15` (`roads_secondary` only).
  - Kerbs: `kerb_spacing_m = 9.0`, `bin_chance = 0.35`, `hydrant_chance = 0.12`, `lamp_clear_m = 1.2`.
  - Bag piles: `wall_bag_chance = 0.25`.
  - Spawns: `spawn_clear_m = 5.0`.
- Test: `test/test_dressing.gd`, which builds the real city: `westvillage_small.glb` instance + `StreetLights` + `Dressing`.

**Interfaces:**
- Consumes: `Zones` (Task 1), `Pushable3D` and `Prop3D.kind` (Task 2), `DressingSpots` (Task 3), `Npc.wall_spot` and `Npc.outdoors` (`npc_3d.gd:283,300`).
- Produces (`dressing.gd`, `extends Node3D`):
  - Exports: `city: NodePath = ^"../City"`, `lights: NodePath = ^"../StreetLights"`, `avoid: Array[Vector3]` (filled by the scene with the player start and the commander's `spawn_point`).
  - `signal generated`, `var done := false`, `var last_ms := 0`.
  - `var tuning: Dictionary`, initialised to `Balance.DRESSING.duplicate(true)`.
  - `var layout: Array[Dictionary]`: one entry per placed item, `{id: String, xform: Transform3D, state: int}`, in placement order. This is what the determinism tests compare.
  - `func generate(seed_: int) -> void`: frees the previous items, runs the passes, then sets `done`, `last_ms` and emits `generated`.
  - `const ITEMS := {id: {paths: [...], body: "solid" | "shared" | "decor" | "plant", surface: String, kind: String}}`, mapping every model in `assets/props/**`:
    - `car` (sedan, sedan_b, hatchback, taxi, suv, pickup_truck), `big_vehicle` (bus, delivery_truck), `police`, `dumpster`, `barrier` (the 3 barriers + plastic) and `container`: `solid`, surface `metal`.
    - `cone`, `pallet`, `block`, `tyres` and `couch`: `solid`, with the right surface. `barrel` is `solid` because it can burn.
    - `bin` (trash_can), `bag` (trash_bag, trash_bags) and `cart` (shopping_cart): `shared`.
    - `hydrant`: `solid`.
    - `dead_tree` (dead_tree, dead_tree_b): `solid`, surface `wood`.
    - `plant` (grass, grass_wispy, tall_grass, fern, plant_big, bush): `plant`.
    - `trash`: `decor`, made in code (Task 6).
  - In `_ready`:
    - Single player: `GameState.world_seed = tuning.force_seed if tuning.force_seed != 0 else randi()`. This is the only global RNG call, and it picks the seed.
    - Call `Zones.setup(world_seed, roads_aabb_rect, tuning.wrecked_share)`.
    - Wait 2 physics frames for the lamps, then call `generate(GameState.world_seed)`.
- Passes in this task, in order:
  - `cars`: parking spots. `roads_secondary` slots may get a `big_vehicle`. Wrecked cars may be angled up to 35° toward the centre but must pass the lane rule, otherwise they get parked straight. Wrecked cars may be burnt or burning.
  - `kerb`: `kerb_spots(+0.6)` with `bin` and `hydrant`, skipping spots within `lamp_clear_m` of a lamp.
    - On `roads_secondary` kerbs, a `cart` with `cart_chance = 0.2`.
    - In wrecked areas a bin may lie on its side (`tipped_chance = 0.4`, rolled 90°), and a `couch` may appear (`couch_chance = 0.05`).
  - `wall_front`: `Npc.wall_spot(kerb_pos - out * 2.5, 4.0)` gets a `bag` pile (1–3 bags).
  - Every item: placed at the downward ray's ground hit (mask 1), rejected if `not Npc.outdoors`, if it is within `spawn_clear_m` of `avoid`, or if it overlaps an earlier item (own 1 m occupancy grid).

- [ ] **Step 1: Write `test/test_dressing.gd`** (city + lights + dressing; wait for `generated`):
  - `same seed same layout`: `generate(11)` twice gives equal `layout`.
  - `seeds differ`: `generate(12)` differs from 11.
  - `same seed after another seed is unchanged`: 11 → 12 → 11 equals the first 11. (Review Focus 1)
  - `items sit on the ground`: every `layout` y is within 0.1 of a downward ray (mask 1) at its XZ. (Review Focus 2)
  - `spawn points stay clear`: no solid item within `spawn_clear_m` of `avoid`. (Review Focus 3)
  - `no solid item within lamp_clear_m of a lamp`. (Review Focus 4)
  - `lanes stay open`: for every car, the 4 corners of its footprint stay ≥ `lane_clear_m` from the road centreline. Use `centre_spots` and the nearest centre point.
  - `fire only in wrecked areas`: every item with state BURNING has `Zones.is_wrecked(pos)`.
  - Print `generate ms: %d` from `last_ms`.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement** `dressing.gd` (core plus the 3 passes), the `city.tscn` node, the commander hooks, the seed in the H hint, and the `DRESSING` values.
- [ ] **Step 4: Run `test_dressing.gd` and `test_loot_3d.gd`.** Expected: `ALL PASS`, and `generate ms` printed.
- [ ] **Step 5: Boot check.** Run `city.tscn` windowed for 10 s from the scratch copy (or MCP `project_run` + `logs_read`). Expected: 0 `SCRIPT ERROR`, the crates still spawn, and the H hint shows the seed. Take one screenshot of a street.

### Task 5: Scene templates (barricade, pile-up, burnt car, camp, trash clusters)

**Files:**
- Create: `scripts/3d/dressing_slot.gd`
  - `extends Marker3D`, `@tool`.
  - Exports: `pick: PackedStringArray` (item ids), `chance := 1.0`, `yaw_jitter_deg := 0.0`, `wrecked_only := false`, `may_burn := false`.
  - In the editor it draws a small box so you can see the slot.
- Create: `scripts/3d/dressing_scene.gd`
  - `extends Node3D`, `@tool`.
  - Exports: `where := "across_road"`, one of `"across_road" | "junction" | "road_side" | "yard" | "back_wall" | "kerb"`.
  - Also: `calm_weight := 0.0`, `wrecked_weight := 1.0`, `radius := 4.0` (its footprint for the occupancy grid).
- Create: `scenes/dressing/barricade.tscn`, `pileup.tscn`, `burnt_car.tscn`, `camp.tscn`, `bin_trash.tscn`, `dumpster_trash.tscn`. Each is a `dressing_scene.gd` root with `dressing_slot.gd` children; local −Z points along the road, or out of the wall.
  - **barricade:** `across_road`, slots across a 9 m road (barriers, cars, pallets, cones). One `police` slot at the end has `chance = 0.5`. The slots from x = -0.8 to +0.8 stay **empty**: that's the gap.
  - **pileup:** `junction`, 3–5 car slots around the centre, kept ≥ 3 m from it.
  - **burnt_car:** `road_side`, one car slot that is always burnt, with cones, blocks and tyres around it.
  - **camp:** `yard`, couch, barrel (which can burn), pallets, tyres and bags.
  - **bin_trash:** `kerb`, a bin with 3–6 loose `trash` slots within 1.2 m.
  - **dumpster_trash:** `back_wall`, a dumpster with 1–3 `bag` slots and 4–8 `trash` slots within 2 m.
- Modify: `dressing.gd`:
  - Add `func place_scene(path: String, xform: Transform3D, rng: RandomNumberGenerator) -> void`, which rolls each slot in child order.
  - Add a `scenes` pass after `cars` that places `across_road`, `junction` and `road_side` scenes by weight × zone.
  - The `kerb` pass places `bin_trash` instead of a bare bin.
- Modify: `balance.gd` `DRESSING`: `scenes = {barricade = 4, pileup = 2, burnt_car = 5, camp = 3}`. These are maximum counts per match, all in wrecked areas.
- Test: extend `test/test_dressing.gd`.

- [ ] **Step 1: Add tests.**
  - `barricades leave a gap`: in every placed barricade, no item footprint crosses the template's local x ∈ [-0.8, 0.8].
  - `scenes only in wrecked areas`.
  - `trash sits near its bin or dumpster`: every `trash` item is ≤ 2 m from a `bin` or `dumpster` in `layout`.
  - `layout still deterministic`: rerun the earlier check.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement** the two scripts, the six templates (built through MCP `scene_*` / `node_*` when the editor is open) and the `scenes` pass.
- [ ] **Step 4: Run them.** Expected: `ALL PASS`.

### Task 6: Alley and yard rules, plus loose trash

**Files:**
- Modify: `dressing.gd`:
  - Add a `back_wall` pass:
    - Jittered grid samples (`LootScatter.scatter`) over the map with `dist_to_street >= yard_min_street_m`, slid onto a wall with `Npc.wall_spot`.
    - Each sample places `dumpster_trash`, a `pallet` stack or a `barrel`.
  - Add a `yard` pass:
    - Open yard samples away from walls.
    - Calm: `dead_tree`, `tyres`, bushes (`plant`).
    - Wrecked: the `camp` scene, the `container`.
  - Loose `trash` is built in code as a `Pushable3D` with `shared = false` and a primitive `mesh`:
    - can: `CylinderMesh` r 0.033, h 0.12, surface `metal`
    - bottle: r 0.035, h 0.25, surface `glass`
    - paper: `BoxMesh` 0.3×0.003×0.22, surface `ground`
    - cardboard: 0.4×0.3×0.3, surface `wood`
  - The 4 variants are chosen by the slot's rng.
  - *Approximation (ponytail):* "reachable from a street" is not checked. An enclosed courtyard may get dressed too; only the commander sees it. Upgrade path: drop spots that are unreachable after the bake.
- Modify: `balance.gd` `DRESSING`: `yard_cell_m = 14.0`, `yard_min_street_m = 6.0`, `back_wall_chance = 0.6`.
- Test: extend `test/test_dressing.gd`.

- [ ] **Step 1: Add tests.**
  - `alleys get dumpsters`: for seeds 1..5, at least 3 `dumpster` items per layout, all with `dist_to_street >= yard_min_street_m - 1`.
  - `loose trash is decorative`: every `trash` node has `shared == false` and is on `DECOR_LAYER`.
  - Rerun the determinism and ground checks.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them.** Expected: `ALL PASS`, and `generate ms` still printed.

### Task 7: Plants: weeds and bushes that bend

**Files:**
- Create: `scripts/3d/plants.gd`
  - `extends Node3D`, joins group `"plants"`.
  - `func add(model: PackedScene, xform: Transform3D) -> void`
  - `func build() -> void`: one `MultiMeshInstance3D` per source mesh, with `use_custom_data`. Each mesh's local transform is baked into its instance transforms.
  - `func pulse(at: Vector3, strength: float) -> void`: bends instances within 1.5 m away from `at`. Find them with a 2 m-cell spatial hash.
  - `_process`: each frame, bodies in groups `shooter` and `zombies` within 1 m of an instance bend it away. Bends decay over ~0.8 s.
- Create: `shader/plant_bend.gdshader`
  - Spatial, `cull_disabled`, alpha scissor 0.5.
  - It copies the source material's `albedo_texture` and `albedo_color`.
  - Vertex offset = `INSTANCE_CUSTOM.xz * VERTEX.y²`, plus a slow wind sway.
- Modify: `dressing.gd`: a `weeds` pass after all the others.
  - Along every kerb (`kerb_spots`, offset ±0.2) and wall base, at `weeds_per_m = {calm = 0.5, wrecked = 0.15}`, pick a random `plant` model.
  - Yard bushes from Task 6 go through `Plants.add` too.
  - Then call `build()`.
- Modify: `scripts/3d/impact_fx.gd` `spawn`: `root.get_tree().call_group("plants", "pulse", pos, 1.0)`.
- Test: `test/test_plants.gd`.

- [ ] **Step 1: Write the test.**
  - `instances built`: 3 plants added at known spots give a MultiMesh with 3 instances.
  - `pulse bends the near one only`: the custom data of the instance 0.5 m away is ≠ 0, and the one 5 m away is 0.
  - `bend decays`: after 1.5 s of `_process(0.1)` steps, the custom data is ≈ 0.
  - `plants block nothing`: no `CollisionObject3D` is under the `Plants` node.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement** `plants.gd`, the shader, the `weeds` pass and the `ImpactFx` hook.
- [ ] **Step 4: Run it plus `test_dressing.gd` and `test_impact_fx.gd`.** Expected: `ALL PASS`.

### Task 8: Gym sample street with REROLL

**Files:**
- Modify: `assets/blender/maps/build_small_city.py`:
  - Env overrides `CITY_CROP="x0,x1,y0,y1"` and `CITY_OUT=<glb path>`, both defaulting to today's values.
  - Pick a ~70×60 m crop holding one junction of the secondary road with a residential road, plus a yard behind the buildings. Check it with the `CITY_REPORT` output and write the chosen rect in a comment.
  - Output `assets/city/sample_block.glb` plus `_mask.png`.
  - Its `.import` copies `westvillage_small.glb.import`'s `import_script/path` and scale settings.
  - With the editor open, let the editor import it; don't run a headless `--import`.
- Modify: `scripts/museum/museum.gd`:
  - Add `"DRESSING": [pos, yaw]` to `AREAS`, next to the gym. It gets an instance of `sample_block.glb` plus a `StreetLights` node and a `Dressing` node pointing at it (`avoid` = []), all added to `nav_source`.
  - **K** opens a panel built with `_modal` and `_slider`:
    - REROLL: new seed from a panel-owned rng; then `Zones.setup`, `lights.rebuild()`, `dressing.generate(seed)`, `commander.rebake_nav()`.
    - CALM / MIXED / WRECKED: sets `Zones.override` to 0 / −1 / 1, then rerolls with the same seed.
    - Amount sliders write into `dressing.tuning`: park chance, kerb items, wall bags, back-wall chance, weeds per m, scene counts.
    - A label: seed, item count, `last_ms`.
  - `_toggle` closes the other panels (L, P).
- Test: `test/test_dressing_gym.gd` loads `museum.tscn`.

- [ ] **Step 1: Write the test.**
  - `reroll x5 leaves exactly one layout`: after 5 rerolls, the item nodes under `Dressing` match the last `layout` (excluding the `Plants` MultiMeshes). (Review Focus 5)
  - `wrecked switch`: with WRECKED, every lamp roll uses damage 1 and every car is in the wrecked set.
  - `sample block has a junction and a yard`: `DressingSpots.junctions(...)` is non-empty, and at least one `dumpster` appears over 3 seeds.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement** the crop, the import, and the museum area and panel. Run Blender with `/Applications/Blender.app/Contents/MacOS/Blender -b assets/blender/maps/manhattan_westvillage.blend --python assets/blender/maps/build_small_city.py` and the two env vars set.
- [ ] **Step 4: Run it.** Expected: `ALL PASS`. Then take screenshots in the windowed harness style (see `$SCRATCH/harness_lights.gd`): `dressing_calm.png` and `dressing_wrecked.png`.

### Task 9: Zoo and stage show the new things

**Files:**
- Modify: `scripts/museum/museum.gd` `_catalogue()` / `_make()`:
  - Group `PUSHABLES`, kind `"pushable"`, arg = item id: bag, bin, cart, and the 4 loose trash variants. Each is built as `Pushable3D`.
  - Group `PLANTS`, kind `"plants"`: a 2×2 m patch of each plant model in a `Plants` node.
  - Group `SCENES`, kind `"scene"`, arg = template path: built through `Dressing.place_scene` with a fixed seed of 1 and `Zones.override = 1`.
  - `_show(i)` (stage) sets `freeze = true` on any `RigidBody3D` it shows, because the turntable moves them.
- Test: the existing museum harness (`$SCRATCH/harness.gd`) shows every `_cat` entry. It must pass with the new entries: no errors, and each exhibit centred.

- [ ] **Step 1: Run the harness on the current code** and save its layout dump as the "before".
- [ ] **Step 2: Implement.**
- [ ] **Step 3: Run the harness.** Expected: the new entries show up, 0 errors, all centred. The existing rows' layout is unchanged except where the new rows are added.

### Task 10: Full check, docs

**Files:**
- Create: `test/test_dressing_lanes.gd`
  - Loads `city.tscn` with seeds 1..3 and `Zones.override = 1` (worst case), waits for the bake.
  - Asserts every `centre_spots(..., 15.0)` point is `Npc.reachable` from the first one. This checks that every street stays passable.
  - Prints `generate ms` and the bake time.
- Modify: `PROJECT.md`:
  - Add the city dressing and the museum DRESSING area (K panel).
  - Add the controls: K, and the seed in the H hint.
- Modify: `ARCHITECTURE.md`: add the new files, the layers 8/9 and the order at match start.
- Modify: `CHANGELOG.md`: add a Phase 10 entry.
- Modify: `docs/BACKLOG.md`: check off "Place the props in the city".
- Modify: the 3D spec §9's S2 note: it now points to this design.

- [ ] **Step 1: Run `test_dressing_lanes.gd`.** Expected: `ALL PASS` for 3 seeds, and generation ≤ 3000 ms on this Mac. If it is slower, report the number to Mads rather than tuning silently.
- [ ] **Step 2: Run every `test/` script touched by this plan.** Expected: all `ALL PASS`.
- [ ] **Step 3: Update the docs.**
- [ ] **Step 4: Suggest a commit message:** `Add map dressing generator with gym sample street`. Do not commit.
