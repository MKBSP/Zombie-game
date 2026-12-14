# Project

## What it is
A top-down 2D zombie survival game built in **Godot 4.6.3**. Asymmetric
multiplayer for up to **5 players**: **1–4 co-op shooters** (with AI survivor NPCs
that can be armed and recruited) versus **1 zombie commander** (with merging
mechanics and variants). Built solo, iteratively, in numbered phases — each phase
has a design spec + implementation plan in `docs/`.

## Current status (2D game: Phase 9 · 3D conversion: Phase 10, in progress)
Single-player and **local multiplayer** both work; a dedicated server can be run
headless and deployed (see `DEPLOY.md` / Railway). The Railway deployment runs
**multiple concurrent matches** via the Go director (`server/director/`, Phase 9;
see `ARCHITECTURE.md` → *Server topology*). Implemented:

- ✅ Core loop: map, HUD, win/lose, props/scenery.
- ✅ Zombie control + merging + variants (standard / fast / fat / master).
- ✅ NPC survivors: hide, follow, shoot when armed, convert on contact.
- ✅ Multiplayer: rooms, lobby, role select, sequential rematch reuse. Online
  co-op for up to 5 players (1 zombie + 1–4 shooters): host-controlled start,
  per-shooter authority, friendly fire, random shooter spawns clear of the
  zombie, dead-shooter spectate, and last-man / master-death win conditions
  (Phase 7; owner multi-window playtest pending).
- ✅ "ZOMBIE COMMAND" visual identity (Phase 8, code-complete): code-built theme
  (`UITheme` autoload + `UIStyle` tokens, `docs/design_system.md`), restyled
  main-menu flow (logo, role cards, lobby/join), new loading screen (now the
  main scene) and settings screen (controls/HUD toggles/profile, persisted via
  the `Settings` autoload), restyled pause modal, shooter HUD bottom bar
  (health / weapon + ammo blocks / threat compass), zombie-commander overlay
  (stance colors, MERGE OPS, gold rally, framed minimap with green blips),
  game-over modal. Owner playtest pending.
- ✅ Shooting model: per-weapon spread, focus aim, range→damage falloff, visible
  aim cursor.
- ✅ Headshots: center-mass crit zone, 4× range-scaled damage.
- ✅ Inventory: 3-slot selection (1/2/3), full-auto machine gun.
- ✅ Melee weapon: swing, fatigue, drop, HUD readout.
- ✅ Weapon visuals: PNG sprites on player, NPCs, floor pickups, and HUD icon.
- ✅ Shooter fog-of-war: 2D-lighting flashlight cone + personal halo with real
  straight-line shadows from buildings, props, and moving entities
  (`ShooterLighting`). Tunables in `Balance.FOG_SHOOTER`.
- ✅ Zombie-commander fog: same lighting treatment — ambient darkness +
  per-zombie LOS vision lights (`ZombieLighting`), with the tile grid kept as
  unexplored-black explored memory (LOS-honest reveal). Tunables in
  `Balance.FOG_ZC`. Right-click **attack targeting** (red ping, chase while
  seen) and NPC breadcrumb-follow + combat formation (`NpcFollow`) landed
  2026-07-10 — owner playtest pending.
- ✅ Loot boxes: 8 closed crates scatter on walkable ground; `E` to open; 1–3
  items burst out onto validated tiles; sprite swaps to opened; fully replicated.
- ✅ RTS zombie experience (Phase 7): discrete cooldown attacks (zombies *hit*),
  unit separation (RVO avoidance), per-zombie stance state machine + nearest-enemy
  auto-attack, stance toolbar + control groups, health bars, a populating minimap
  (fog-aware enemy blips, ghost blips, under-attack pulse, gunshot ripple,
  click-to-jump), world-view gunshot ripple, and sound aggro. Tunables in
  `Balance.SEPARATION/STANCE/MINIMAP/AGGRO` and per-variant
  `damage_per_hit`/`attack_interval`. Owner playtest verification pending.

See [CHANGELOG.md](CHANGELOG.md) for the full phase history.

## 3D conversion (Phase 10, in progress)
The game is moving from top-down 2D to a **3D world**. Nothing in the shipping
2D game has been changed by this work yet — the only project-wide change is the
renderer (`gl_compatibility` → **Forward+**, needed for volumetric fog; the 2D
game was booted and verified unaffected).

What exists today is a **measuring instrument, not the game**: eight standalone
camera/aim test scenes in `scenes/test/`, run with **F6**, referenced by nothing
else in the project. They exist to settle the one question the conversion turns
on — *what camera makes a real Copenhagen street read as a canyon you are inside
rather than a map you are looking at?*

| Scene | View | Aim (RMB) |
|---|---|---|
| `camera_test_3d.tscn` (V1) | top-down 70° at 15 m, street-locked yaw | over-the-shoulder |
| `camera_test_v2_over_shoulder.tscn` (V2) | over-the-shoulder always | pulls to 2.0 m + 45° FOV |
| `camera_test_v3_hostile_process.tscn` (V3) | top-down at 9 m, rig yaw **is** the mouse, 80% forward view | over-the-shoulder |
| `camera_test_v4_first_person.tscn` (V4) | first person, eye height 1.65 m | 45° iron sights |

Each has a `*_night.tscn` twin (volumetric fog, moonlight, flashlight aimed at
the reticle, flickering sodium lamp). All eight share `scripts/test/camera_rig.gd`
+ `scripts/test/test_player.gd`, so a fix lands in all of them.
`scenes/test/test_structures.tscn` (an overhang and an enclosed room) is
instanced into all eight to test what each camera does under a roof.

The world is `assets/city/copenhagen_greybox.glb` — real OpenStreetMap geometry
via Blender/blosm, **ODbL 1.0, attribution required on distribution** (see
[CREDITS.md](CREDITS.md); do not strip the `asset_*` glTF extras).

**Test-scene controls:** WASD move · Shift sprint · C crouch · Space jump ·
RMB aim · ESC free mouse · LMB recapture · 1/2/3 preset cuts (V1 only).

**The trial is settled: the shooter ships in first person (V4).** The other
three scenes are kept as the record of how that was decided, and their camera
collision / occlusion work feeds the zombie-commander rig rather than the
shooter. Also settled on the way: the camera drops *below* the roofline rather
than widening the lens, and aiming and being under a roof want the same pose.

**First-person weapons:** in the v6 scene you spawn with the pistol and torch; keys
Hold **Q** for the weapon wheel: move the mouse towards a tile and let go to draw that
weapon or use a medpack / bandage; the camera stops turning while it's open. It shows
only what you carry: pistol + torch (always together), plus one heavy — shotgun, rifle
or uzi — and the bat once picked up (a second heavy swaps out the first), and the
medpacks / bandages you have. Picking the weapon in your hand puts it away (empty
hands). 1–8 pick the n-th weapon in the wheel (same put-away rule); the mouse wheel
cycles them. LMB fire / swing, RMB aim, R reload, F torch, E use. **F9** (debug builds
only) is the cheat: every weapon, no carry limit, spare ammo never runs out (you still
reload), and T refills ammo.
About 13 supply crates are spread evenly over the map, against walls. Where they go
is seeded (`Balance.LOOT_3D`), and one always holds a weapon. Look at a crate and press E to open it: 1–3 items fall out (pistol ammo,
bandage, medpack, or a weapon), and E takes each one. Medpacks and bandages go into
your inventory (up to `Balance.LOOT.carry`: 2 medpacks, 5 bandages) and only heal when
used from the Q wheel (not at full health). A prompt under the crosshair
says what E will do. Poses (hip, aim, swing keyframes, grip
points) are constants at the top of `scripts/3d/viewmodel.gd`; 3D-only tuning in
`Balance.FP`. Hits show where they land: dust off ground and walls, sparks off metal,
glass off lamp heads, blood on zombies and survivors (a part blown off bursts, and a
zombie hit without losing a part flinches). A tick around the crosshair confirms a hit:
white, orange when a part comes off, big red on a kill.

**Small dressed city (the game's map):** `scenes/game/city.tscn` (was
`scenes/test/camera_test_v6_small_city.tscn`; the player, camera, HUDs, commander
and ESC menu now live in the shared `scenes/game/rig.tscn`)
runs the first-person rig on `assets/city/westvillage_small.glb`, a 250 x 170 m
crop with procedural facades (doors, windows, shopfronts, lit windows) and road /
sidewalk / crosswalk / backlot surfaces. Rebuild it from the source .blend with
`/Applications/Blender.app/Contents/MacOS/Blender -b assets/blender/maps/manhattan_westvillage.blend --python assets/blender/maps/build_small_city.py`
(the crop rect and all classification constants are at the top of the script),
then reimport. Look tuning lives in the shader uniforms (`lit_windows`,
`window_glow`, `shop_chance`, ...).

**Zombie commander (3D, first slice):** the ESC menu (or **TAB**) swaps between
the shooter and the commander. Camera: WASD / screen edge pan, Q/E or middle-drag
rotate, HOME back to north, wheel zoom (tilts toward top-down as you zoom out). Fog
of war: you see what your zombies see (20 m, blocked by buildings); never-seen areas
are black, explored ones dim, and the shooter only shows while a zombie has eyes on
them. Zombies react with a delay and momentum, and search the last-seen spot. LMB select or drag a box (SHIFT adds), CTRL+A all, RMB move or
attack, CTRL+1-9 / 1-9 groups, Z aggressive, X hold, C free, V patrol (2 clicks),
B flee (1 click), F merge 2 -> fast, T merge 3 -> fat, G + RMB rally, ESC clear, F1
controls. Speed / sight / hearing: `Balance.ZOMBIE_3D`. Code: `scripts/3d/commander.gd`,
`scripts/3d/zombie_3d.gd`.

**HUD (from the HUD kit mockup v4):**
- **Shooter** (`scripts/ui/hud_shooter.gd`, built by the viewmodel; quiet, no boxes):
  - A crosshair, with the E prompt under it.
  - A small health bar over each survivor following you, seen through walls (a green
    tick under it = armed).
  - Bottom left: followers (and how many are armed), and health as a big number
    plus a segmented bar. It turns red under 30%, and the screen edges go red.
  - Bottom right: your left and right hand (or BOTH HANDS for a two-hander),
    each with its ammo as a number and blocks, a reload bar, and a row of
    everything you carry by its key (green = in hand). The row grows with ammo
    for a moment after a switch. Above the row: the medpacks and bandages you carry.
  - The map is top right. It shows streets, you and your followers, never
    zombies, which have their own render layer (`zombie_body.RENDER_LAYER`).
- **Commander** (`scripts/ui/hud_commander.gd`; boxed, laid out like Age of
  Empires II):
  - One panel along the bottom with three fixed slots:
    - Commands: stance and order buttons, lit for the selection.
    - Selection: up to 16 cards, each with a body diagram (lost parts in red),
      HP, what it's doing and its map square. One selected zombie shows its
      details instead.
    - The whole-city map, with an A-F / 1-4 grid and the share explored.
  - Above the panel: control groups 1-9, and F1 for the controls.
  - Top left: horde size, survivors seen, and an event feed that names map
    squares.

**Survivors (3D):** 10 NPCs hide around the v6 map and wander between hiding spots.
They pick the deepest cover they can reach (alleys and corners first, then a plain wall),
out of any zombie's sight. If a zombie spots one, it either runs for cover away from
that zombie (80%) or freezes and cowers until no zombie has seen it for 6 s (20%).
Walk into one and it follows you; press E on a follower to hand it the heavy gun in your
hand with its ammo (E again takes it back; a different heavy you picked up meanwhile drops) and it fights once you start shooting. A zombie's bite
turns a survivor into a zombie after 5 s; shooting one never does. The commander
only sees them when a zombie does. Code: `scripts/3d/npc_3d.gd`; numbers in
`Balance.NPC` (2D, converted) and `Balance.NPC_3D`.

**Test museum:** main menu → **TEST MUSEUM** (or F6 on `scenes/museum/museum.tscn`).
It's an open-air hall with a metre grid on the floor, built in code by
`scripts/museum/museum.gd`, using the same rig as the city. The ESC menu has a
**Go to** list.
- **Zoo** (north): every character and zombie variant on turntables, the weapons
  on pedestals, the crate (closed and opened), every pickup, a street light in
  every state, and every `assets/props` model. Vehicles, the dumpsters, the
  barrel and the trash can are shown again burnt and burning. Rows come from
  listing the asset folders, so a new .glb shows up with its file name as its
  sign.
- **Lighting lab** (centre): **L** opens a panel with sun strength, height and
  direction, moon, ambient, haze and mist, and NIGHT / TORCH / DAY presets. It
  can add a flickering lamp, a fire, a street light, or a grey ball, chrome ball
  and colour chart. **G** grabs and drops whatever you look at. The panel also
  has live sliders for the facade shader, and RESET CRATES + LOOT.
- **Facade wall** (south): five rows, one per wall type (shop street,
  residential, alley, back, party wall). Each row has brick and stucco at 7, 13
  and 19 m, on the real `city_building` shader, plus a roof sample.
- **Survivors + crates** (east): three survivors and three crates by a cover
  wall.
- **Stations** (west):
  - Three training dummies (`zombie_3d.dummy`: no AI, but they lose limbs and
    crawl).
  - A surface wall: ground, wall, metal, glass, wood and flesh hit effects.
  - A zombie pen with three live zombies. Watch from the platform, and hide
    behind the block to see them search. They are the commander's horde, so
    switching role gives you eyes there.
  - Yellow posts reset a station with E. Anything with `use()` / `use_label()`
    works with E (`viewmodel.gd`).
- **Gym** (south-west):
  - A firing range with boards at 5, 10, 20 and 40 m.
  - Doorways 0.8, 0.9, 1.2 and 2 m wide.
  - Stairs with 0.15, 0.2, 0.25, 0.3 and 0.4 m steps.
  - Slopes of 10 to 50 degrees.
  - A 50 m track that times you between the two yellow lines.
- **Stage** (south-east, also in **Go to**): **P** opens a picker with every zoo
  exhibit plus the crate and pickups. Click one and it stands alone on a
  turntable (SPIN on/off), and you're walked over if you're elsewhere or too
  close. The same panel switches 10 spotlights (front, sides, back, top, floor
  up-light) and 2 moving ones (orbit, searchlight sweep), with one strength
  slider; the ring grows with the exhibit so a bus fits inside it. Zoo and
  stage come from one list (`_catalogue()` / `_make()`), so a new .glb shows up
  in both. It includes the dressing's pushables, plant patches and scene templates.
- **Dressing** (past the hall's south edge, also in **Go to**): a crop of the city
  around its central crossing (`assets/city/sample_block.glb`), dressed like the real
  map. **K** opens REROLL, CALM / MIXED / WRECKED, and "how full" sliders (parked cars,
  bins, bags, alleys, weeds, scene counts) that redress the same seed as you drag.

Props are `Prop3D` (`scripts/3d/prop_3d.gd`): pick `model`, `state`
(intact/burnt/burning) and `surface`. Fire is `Fire3D`. The stand-in models
come from Poly Pizza (see CREDITS.md) and are scaled to real metres in their
`.glb.import`.

**City dressing** (`scripts/3d/dressing.gd`, the `Dressing` node in `city.tscn`): at
match start the city fills itself with cars, bins, hydrants, bag piles, dumpsters,
pallets, barrels, weeds, dead trees and small scenes (barricades, pile-ups, burnt cars,
survivor camps, a bin or dumpster with trash around it). It's a new layout every match
from one seed (`GameState.world_seed`, shown at the end of the H hint), the same on
every machine.
- The map is split into calm (abandoned, overgrown) and wrecked (burnt, barricaded)
  areas, about 40% wrecked, re-rolled each match (`scripts/3d/zones.gd`). Lamp damage
  follows the same areas.
- Every road keeps a 2 m lane beside each car, every barricade leaves a gap, and the
  navmesh is baked after the dressing, so zombies walk around cars.
- Cars, dumpsters, barriers are solid. Bags, bins and carts get shoved when you walk
  into them and stop bullets; loose trash gets shoved too but bullets pass through it;
  weeds bend away from bodies and nearby hits and block nothing.
- Numbers in `Balance.DRESSING`; scene templates are editable in `scenes/dressing/`.
  Design: `docs/superpowers/specs/2026-12-04-map-dressing-design.md`.

**Street lights:** the v6 scene's `StreetLights` node lines every kerb with lamps
at runtime (working, blinking, dead, sparking, or fallen in four builds). Each lamp's
state is rolled from its position and the match's zone map, so it's the same on every
peer and new every match. Odds
and light numbers are in `Balance.STREET_LIGHTS`. To place one by hand, add a Node3D
with `scripts/3d/street_light.gd` (class `StreetLight`), with -Z facing the road; `state`
forces a state, and `salt` rerolls the variant. Shoot a lamp's head and the glass shatters:
the lamp goes dark, and about 3 in 10 keep sparking.

The full design — first-person shooter, top-down commander over the 3D world
with buildings going ~90% transparent when a zombie is underneath, per-part
zombie HP replacing the old headshot model, and an 11-stage plan — is
**[docs/superpowers/specs/2026-09-09-3d-conversion-design.md](docs/superpowers/specs/2026-09-09-3d-conversion-design.md)**.
Read it before starting any conversion work. See
[CHANGELOG.md](CHANGELOG.md) → Phase 10 for the full measured history.

## How to run
- **In editor:** open the project in Godot 4.6.3 and press Play. The loading
  screen leads to the menu. **PLAY** → shooter or zombie commander → the 3D
  city (`scenes/game/city.tscn`; F6 on that scene skips the menu and starts as
  shooter). In game, **ESC** opens the menu: resume, switch role, cheats (all
  weapons + unlimited ammo, in any build), settings, restart, quit to menu.
  **H** shows the debug sliders and camera readout (hidden by default). With an
  MCP session live, use `project_run` / `editor_screenshot`.
- **Tester builds:** macOS and Windows presets; see `DEPLOY.md` Part 3.
- **Local multiplayer (old 2D game):** `./run_local_mp.command` launches host +
  client locally. The menu's MULTIPLAYER row is hidden until the 3D game is online.
- **Dedicated server:** run headless with `--server`; see `DEPLOY.md` (Dockerfile
  + Railway) for hosted play.
- **3D camera tests:** open any scene in `scenes/test/` and press **F6** (run
  current scene). They do not go through the menu and do not touch game state.

## Tests
Headless unit tests live in `test/` (`test_aim_model`, `test_melee`,
`test_npc_aim`, `test_weapon_visuals`, `test_lobby_model`, `test_shooter_select`)
covering the pure-logic helpers. Run via the godot-ai MCP `test_run`, or headless
with the editor closed. Run them after touching aim, melee, NPC accuracy,
weapon-visual, or lobby/shooter-selection logic.

## Tooling notes
- The **godot-ai MCP** plugin (`addons/godot_ai/`) is installed for AI-driven
  editing against the live editor — not part of the shipped game.
- `.claude/settings.local.json` holds local Claude Code settings.

## Next / backlog
**The organized open-work list lives in [docs/BACKLOG.md](docs/BACKLOG.md)** —
keep that file current. Status notes below:

Phase 8 visual identity is code-complete across
menus, loading, settings, pause, shooter HUD, zombie-commander overlay, and
game over (owner playtest pending — flows should behave exactly as before;
only visuals changed. Verify: solo both roles, host→lobby→start, join-by-code,
ESC pause→settings→back, merge/stance/rally buttons still clickable, game-over
buttons). Design ideas not yet built (from the mockup): selected-unit portraits
with HP micro-bars + group stats in a ZC bottom panel, control-group slot bar,
placement banner for patrol/flee point picking, shooter inventory slot cards. Phase 7 RTS zombie experience landed (code-complete,
clean boot). **Owner playtest pending** to confirm behavior: discrete-hit damage
chunks, no unit overlap, stance behaviors (hold ignores fire, patrol loops,
skittish flees on sight), health bars on both views, minimap terrain/blips/ripples,
and sound aggro. Known follow-up: stance/patrol/flee state is server-side, so the
selection-drawer preview + stance glyph render correctly for a host zombie player
or in single-player; client-side preview would need those fields replicated.

**Online 5-player co-op (Phase 7) is code-complete with a clean boot; a
multi-window owner playtest is pending** to confirm: lobby roster + host Start,
each shooter driving only its own body, random spawns clear of the zombie,
friendly fire, dead-shooter spectate (non-pausing banner + camera follows a
living ally), and the win/lose conditions (zombie wins on wipe, shooters win on
master death). Known visual follow-up: a spectator sees the match through the
fog set up for their own (dead) shooter, not the ally they're watching.
