# Map dressing generator: design

**Date:** 2026-12-04
**Status:** Approved by Mads 2026-12-04 and built (plan: `docs/superpowers/plans/2026-12-04-map-dressing.md`). From a brainstorm with Mads (2026-12-03/04), reviewed once by a fresh builder.
**Stage:** S2's "3D prop scatter" (3D conversion spec §9), done for the whole small city

## Why

The game map (`scenes/game/city.tscn` on `assets/city/westvillage_small.glb`) is bare.
It has street lights along the kerbs and 14 supply crates, and nothing else. The stand-in
props (cars, dumpsters, bins, barriers, plants...) exist only in the test museum.

The setting is **1–3 years into the apocalypse**. The streets should look abandoned and
fought over, and every match should look and play a bit differently. Placement is
**generative and semi-random**: rules say where each kind of item can go, and a roll picks
which spots get used and what goes there.

## Goals

1. **New layout every match**, from one **match seed**. Every machine builds the same
   layout from that seed, so the layout itself is never sent over the network.
2. **Calm and wrecked areas, re-rolled each match.**
   - *Calm* = abandoned and overgrown: dust, weeds everywhere, dead cars where they stopped.
   - *Wrecked* = fought over: burnt and burning cars, pile-ups, barricades, spilled trash, few weeds.
   - Street-light damage follows the same zone map. Lamps keep their fixed spots along the
     kerbs; which ones are broken changes every match.
3. **Placement rules by area** (the starting point; tune in the gym):

   | Where | Calm | Wrecked |
   |---|---|---|
   | Roads | dead cars parked at the kerb | cars at angles across lanes, burnt / burning; pile-ups at junctions; barricades with cones and barriers |
   | Main (shop) street (`roads_secondary`) | bus, delivery truck, shopping carts near shopfronts | same, plus a police car by a barricade |
   | Sidewalks | trash cans and hydrants at the kerb, bag piles against walls | tipped cans, spilled trash, the odd couch |
   | Alleys: against `back` walls (the yards behind buildings, reachable from a street) | dumpsters with bags and loose trash around them; pallets, barrels | burning dumpsters and barrels |
   | Alleys: open yard ground | overgrown: tall grass, bushes, dead trees | survivor camps, tyre stacks, the container |
   | Everywhere | weeds in kerb cracks and along wall bases (lots) | fewer weeds |

   Fire only appears in wrecked areas.
4. **Small scenes** (templates) placed where they fit, more of them in wrecked areas:
   a barricade across a street, a pile-up at a junction, a burnt car with debris around it,
   a survivor camp in a yard, and "dumpster / bin with trash around it" (the tiny scene
   that puts small trash in and around bins and dumpsters).
5. **Every street stays passable.** Every road keeps a walkable lane, and every barricade
   leaves a gap that zombies can path through. The low parts can be jumped over.
6. **Everything can be touched.**
   - Big items (cars, bus, trucks, dumpsters, barriers, container) are solid: they block
     movement and bullets, and zombie paths go around them.
   - Trash bags, bins and shopping carts have collision: you can push them by walking into
     them, and they **stop bullets** (cover). They do **not** block zombie paths; they get
     shoved aside.
   - Loose trash (cans, bottles, paper) can be pushed too, but **bullets pass through it**;
     it still jumps when hit.
   - Tall grass and plants react when walked through or shot, and block nothing, bullets included.
7. **Interactive items are their own object types from day one:** car, dumpster, trash bag,
   loose trash. Mounting cars, climbing into dumpsters, etc. are designed later (backlog);
   they must be addable without changing placement.
8. **Testing in the museum.**
   - **Gym:** a sample street block that the generator fills, with REROLL, a CALM / WRECKED
     switch, and amount sliders. This is where we tune how full the streets are.
   - **Zoo and stage:** the new interactive versions (pushable trash, reacting grass), and
     the scenes as exhibits.
9. **Load time:** a match may take 5–10 s to start in total (Mads, 2026-12-04). The
   generator's share should stay around 3 s or less; measure it.

## Non-goals (later, in `docs/BACKLOG.md`)

- Mounting cars, getting into dumpsters, climbing over barricades, impassable barricades
  (barbed wire, a burning bus across the road).
- Parks. The map has none; plants only grow in yards and cracks for now.
- Fixed unique items (statues, fountains) with a random condition each match.
- Online play itself (S10). This design only makes sure it needs no rework then.
- Final art. Stand-ins are fine.
- Zombies or survivors spawning as part of scenes.

## Anti-goals (would make it a failure even if it works)

- Different layouts on different machines.
- Any area sealed off, or a crate / spawn point that can't be reached.
- A street that looks like random noise instead of telling what happened.
- Items floating, sunk into the ground, or inside buildings.
- Load time over ~10 s, or the frame rate collapsing because of thousands of items.

## Approaches considered

1. **Generator runs at match start (picked).** It reads what the map already carries,
   finds spots, rolls items, places them, then the navmesh is baked. Scenes are small
   `.tscn` files with slots. This is the street-light and crate pattern. A new layout
   every match comes free, it works on any map the Blender script builds, and rules live
   in one place. The cost is load time, which Mads OK'd (5–10 s for the whole start).
2. **Blender bakes the spots, the game only rolls them.** Faster to load and Blender
   knows more about each wall. But every rule change means a Blender rebuild, the gym's
   sample needs its own bake, and the rules are split across Python and GDScript.
3. **Hand-placed spot markers.** Not generative, and the work grows with the map. Dropped.

The earlier 2D generator spec (`2026-07-19-city-map-generator-design.md`) chose
"bake to .tscn, no runtime generation". That is reversed here because the layout must
change every match.

## How it fits the existing code

- **Map data available at runtime** (from `assets/blender/maps/build_small_city.py` and
  `scripts/3d/city_import.gd`):
  - Road / footway / cycleway strips with UVs: u = metres along, v = metres across from the
    centreline. `street_lights.gd` already finds kerbs and their outward direction from
    this (`kerb_spots`, `on_road`).
  - Road type by material name: `roads_secondary` (main / shop street),
    `roads_residential` / `roads_unclassified` (street), `roads_service` (alley).
  - `westvillage_small_mask.png`: distance to the nearest street (1 px = 1 m, 0..16 m),
    with its rect stored on `Ground-col`. Far from streets = yard / backlot.
  - Wall finding: `Npc.wall_spot` / `Npc.spot_by_wall` (raycasts against buildings).
  - The map has no trees. `Tree_02-col` is a flat grass area, not a tree.
  - The small map has no `roads_service` roads and no wall marked `alley`. **Its alleys are
    the yards behind and between buildings** (Mads, 2026-12-04): ground far from the streets
    (the street mask) and `back` walls, where a street can reach them. The alley rules use those.
  - The generator runs before the navmesh exists, so it uses `Npc.wall_spot` (raycasts
    only), not `Npc.spot_by_wall` (needs the navmesh).
- **Zones:** `StreetLight.damage_at(pos)` is a noise field (`decay_zone_m` = 110 m) seeded
  with the fixed `STREET_LIGHTS.seed`. It becomes seeded by the match seed and is shared by
  the lamps and the generator, so wrecked lamps and wrecked props line up.
  - *Claude's call:* every match gets both kinds of area. Plain 110 m noise over a
    250 x 170 m map can come out almost all calm or all wrecked, so each match's
    noise is stretched to hit a wrecked share from Balance (start at about 40%).
- **Order at match start** (today in `commander.gd`): the street lights are placed on the
  first physics frame → nav bake (group `nav_source`, collision mask 1) → horde, survivors,
  crates. The generator runs **before the bake** and adds its root to `nav_source`.
  - Solid items use collision layer 1 (carved out of the navmesh, block bullets).
  - Pushable items use another layer that is outside the bake mask, as lamp debris
    (layer 5) does today.
  - **Bullets** (`ImpactFx.SHOT_MASK`, used by `viewmodel.gd` shots and melee and by
    `npc_3d.gd` shots) stop at the first thing hit. Bags, bins and carts stay inside the
    mask. Loose trash and grass go on a layer outside it, and each shot does one extra
    ray against that layer only, up to its hit point, to make them jump or bend.
- **Props:** `Prop3D` (`scripts/3d/prop_3d.gd`) already does model, intact / burnt /
  burning, `surface` for hit FX, and a solid box collider. The generator builds on it.
- **Tuning numbers** go in `scripts/balance.gd` (a new dict, e.g. `Balance.DRESSING`),
  per the house rule.
- **Match seed.** In single player, a fresh random seed per match, shown in the H debug
  panel so a layout can be reproduced. Online, the server picks it and sends it at match
  start. `LOOT_3D.seed` (crates) uses the same seed.

## Multiplayer: who owns what (researched 2026-12-03)

Common practice (Valve's Source engine, and Godot forum experience with synced rigid
bodies) is to split physics objects by whether they matter for play. Our transport is
WebSocket to a dedicated server, so every message arrives in order and one late message
holds up the rest; fewer messages is better.

1. **The layout is never sent.** Same seed, same layout. Items start asleep, so physics
   doesn't nudge them differently on each machine.
2. **Decorative (local on each machine, forever):** cans, bottles, paper, small debris,
   grass bending. Each machine simulates its own copy; small differences don't matter.
   Zero network cost. Bullets pass through these, so they can never decide a fight.
3. **Shared (one owner, the server):** trash bags, bins, shopping carts, cars, dumpsters.
   These stop bullets, which is why they must look the same everywhere.
   - Built with an owner check now. In single player you are the owner, so it is the same
     code path.
   - Later, the server sends an item's position only while it moves, and where it stops.
     Items at rest send nothing. Players joining late get the list of moved items.
   - Every push and shot impulse goes through one function that checks ownership.
     Shots are already planned server-side (3D spec, S6).

## Left to the builder

- How spots are found and stored, the scene / slot file format, and how scenes pick
  their spot (e.g. barricades across the narrowest stretch of a street, pile-ups at junctions).
- Exact counts and spacing (start sensible, tune in the gym).
- How the gym's sample street is made. Suggestion: a small crop of the same .blend
  through the same Blender script (one junction plus parts of two blocks, with a yard /
  alley behind the buildings), so the generator reads the same data as in the city.
- Rendering many small items cheaply (e.g. MultiMesh for weeds and grass), and how grass
  reacts (e.g. a shader bend from nearby bodies and bullet hits).
- How walking into pushable items pushes them (`CharacterBody3D` does not push rigid
  bodies by itself). Both shooters and zombies should push.
- Loose-trash models (cans, bottles, paper, cardboard): the asset library has none.
  Get stand-ins from Poly Pizza, per the backlog's source rule, or make simple ones.
- Whether a survivor camp may hold one of the 14 supply crates.
- One runnable check (per the repo's `test/` style): same seed gives the same layout,
  a different seed a different one, every road keeps an open lane, and a timing print.

## Known risks

- **Determinism.** A body added this frame isn't in the physics space until the next
  physics step. Overlap checks between newly placed items must use the generator's own
  bookkeeping, not raycasts. Iterate spots and roll the RNG in a fixed order.
- **The headless server must generate too.** Reading the street mask PNG and any
  mesh data must work without a renderer.
- **Nav bake time** grows with more obstacles. Measure bake plus generation together
  against the 5–10 s budget.
