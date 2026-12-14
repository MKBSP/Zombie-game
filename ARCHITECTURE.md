# Architecture

Top-down 2D survival game in **Godot 4.6.3** (GL Compatibility renderer).
Authoritative-server multiplayer: one peer (or a dedicated headless server) runs
the simulation; clients send input and render replicated state. A match is up to
**5 players — 1 zombie commander (required) + 1–4 co-op shooters**.

> `addons/godot_ai/` is the godot-ai MCP plugin — **tooling, not game code.**
> Ignore it when reasoning about the game.

## Renderer
**Forward+** (`rendering/renderer/rendering_method`). Switched from
`gl_compatibility` for the Brief 11 night test: volumetric fog, which the
flashlight look depends on, does not exist on GL Compatibility. The 2D game
renders correctly through it (verified: menu, fog of war, Light2D vision
cones, HUD). Web export is dropped: testers get native macOS / Windows builds
(`export_presets.cfg`, DEPLOY.md Part 3). Apple Silicon builds need
`textures/vram_compression/import_etc2_astc`.

## Boot flow
`project.godot` → main scene `scenes/ui/loading_screen.tscn` (brand/boot screen;
skipped for `--server`/`--host`/`--join`/`--role`/`--autojoin` launches) →
`scenes/ui/main_menu.tscn`. **PLAY** sets `GameState.role` and loads the 3D
game, `scenes/game/city.tscn` (offline). The commander reads the role at
`_ready` (zombie = start as commander). The MULTIPLAYER row is hidden until the 3D
game is networked (plan phase 5). The launch flags (`--host`/`--join`/`--autojoin`)
and the dedicated server still drive the old 2D online flow: `Net` loads
`scenes/world/world.tscn` (`world.gd`), which spawns one shooter per assigned
peer, the zombies, NPCs and items, then runs the authoritative loop.

**3D game:** `scenes/game/city.tscn` = `City` (the GLB) + `WorldEnvironment` +
`StreetLights` + **`Rig`** (`scenes/game/rig.tscn`, shared with the test
museum). The rig holds `TestPlayer`, `CameraRig`/`Camera3D`/`Viewmodel`,
`DebugHUD`, `TuningHUD`, `Commander` and `GameMenu`. Its NodePaths to `City`,
`StreetLights` and `WorldEnvironment` point one level up (`../../`), so any scene
with those three siblings can host it. `GameMenu` (`scenes/ui/game_menu.gd`) is
the ESC menu: it pauses, switches role (`commander.set_active`), toggles cheats
(`viewmodel.set_cheat`), opens settings, restarts and quits. It is in group
`keep_visible` so the commander's role switch doesn't hide it. The commander's
`spawn_horde` / `spawn_npcs` / `spawn_crates` exports let a scene place its own.

## Netcode model (who owns what)
- **Your own shooter's movement is client-authoritative** (Among Us model): the
  owning client integrates movement locally in `_physics_process` (zero input
  lag) and reports its position via `_send_input`; the server adopts it
  **speed-clamped** and snaps the client back if divergence exceeds
  `Balance.NET.reclaim_dist_px`. This is the hook that tightens into full
  server prediction/reconciliation when ranked play arrives.
- **Everything that decides outcomes is server-authoritative**: shooting,
  damage, hp, ammo, pickups, merges, NPC/zombie simulation.
- **Everything you watch is interpolated**: synchronizers replicate
  `sync_pos`/`sync_rot` vars (not raw position) and clients ease toward them
  (`NetSmooth`, tunables in `Balance.NET`). Shooter root authority = owning
  peer (re-derived from the `Shooter_<peer>` name in `_enter_tree`; NOT
  replicated by the spawner); its MultiplayerSynchronizer stays pinned to the
  server, which broadcasts state.

## Server topology — concurrent games (Railway)
The Railway container's entry point is the **director** (`server/director/`, Go),
not Godot. It listens on `$PORT` and runs a pool of single-match Godot children
(`godot --headless -- --server --port=<n> --room=<CODE>`) on internal ports —
**one child = one match**, so none of the single-`SceneTree`, server-authoritative
game code changes. Each client's WebSocket connect URL carries a routing query the
director reads: `?host=1` (allocate a fresh child + room code) or `?join=CODE`
(route to that child). The director rewrites the request line to `/` before
forwarding, so every child sees a byte-identical handshake — web (itch.io) and
native clients are identical to it. The director keeps a small **warm buffer** of
pre-booted children (`WARM_CHILDREN`, default 1) so hosting connects instantly,
and **dial-retries** a still-booting child. A child **exits when its room
empties**; the director reaps the slot and refills the buffer. Pool cap
`MAX_GAMES` (default 5). Local dev
still works director-less: `--server` reads `$PORT`/`--port=`, and `create_room`
generates a code when `--room=` is absent. The director is pure Go stdlib with
unit + integration tests in `server/director/`; design spec in
`docs/superpowers/specs/2026-07-09-concurrent-games-director-design.md`.

## Autoloads (singletons)
Defined in `project.godot [autoload]`:
- **GameState** (`scripts/game_state.gd`) — cross-scene state: `role`
  (HUMAN=shooter / ZOMBIE=commander), `multiplayer_active`, `is_dedicated_server`,
  `world_seed`, and `shooter_peers` (peer ids assigned to shooters, set by Net
  before the world loads). Set by the menu/Net, read by `world.gd` at match start.
- **Net** (`scripts/network.gd`) — multiplayer transport: rooms, lobby, role
  claiming, host-controlled start, rematch, dedicated `--server` mode. `Host`/
  `Join` open the connection with a `?host=1` / `?join=CODE` query so the director
  can route it (see Server topology), then fire `create_room`/`join_room` once
  connected. A room holds one `_zombie_peer` + a `_shooter_peers` list (max 4;
  `MAX_MEMBERS` = 5).
  The host calls `request_start()` once `LobbyModel.can_start()` (zombie + ≥1
  shooter). Emits `connected_to_server`, `room_joined`,
  `lobby_updated(zombie_peer, shooter_peers, host_peer)`, `room_closed`, etc.
  Role claim/switch/capacity/start rules live in the pure, unit-tested
  `LobbyModel` (`scripts/lobby_model.gd`).
- **Balance** (`scripts/balance.gd`) — **single source of truth for all gameplay
  tuning** (player, zombie variants, NPC, weapons, melee, headshots, merging,
  fog, aim). Read as e.g. `Balance.ZOMBIE.speed`, `Balance.PISTOL.damage`.
- **UITheme** (`scripts/ui_theme.gd`) — builds the "ZOMBIE COMMAND" Theme in
  code from `UIStyle` tokens and applies it to the root window at startup, so
  every Control inherits it. Type variations: `TitleLabel`, `HeadingLabel`,
  `MonoLabel`, `MicroLabel`, `BodyLabel`, `MenuItemButton`, `DangerButton`,
  `CardPanel`, `ModalPanel`. See `docs/design_system.md`.
- **Settings** (`scripts/settings.gd`) — user prefs persisted to
  `user://settings.cfg` (HUD toggles); emits `changed(key, value)`.
- **_mcp_game_helper** — part of the MCP plugin; ignore.

## Directory map
```
scenes/            # Game scenes, each .tscn paired with its .gd
  world/           # world.gd — authoritative spawn + match orchestration; fog
                   #   draw; spawns one shooter/peer, nearest_shooter() targeting,
                   #   dead-shooter spectate + co-op win/lose
  shooter/         # shooter.gd — player (CharacterBody2D): movement, inventory,
                   #   shooting, reload, melee swing, focus/recoil aim, HP/death
  zombie/          # zombie.gd + master_zombie.gd; variants: zombie/fast/fat/master.tscn
  npc/             # npc_human.gd — AI survivors: hide, follow, shoot, convert
  bullet/          # bullet.gd — projectile w/ range→damage falloff, headshot crit
  pickup/          # pickup.gd — floor weapon/ammo/heal pickups (show weapon PNGs)
  loot_box/        # loot_box.gd — crate that bursts 1-3 items on interact; replicated
  props/           # static scatter props (car, dumpster, fence, statue, tree)
  ui/              # loading_screen, main_menu, pause_menu, settings_menu
                   #   (code-built, no .tscn), game_over, hud, aim_cursor;
                   #   ZOMBIE COMMAND widgets: game_bg, logo_lockup, menu_widgets
scripts/ui/        # 3D HUDs (HUD kit mockup v4): hud_shooter.gd (built by viewmodel.gd; polls the
                   #   viewmodel + player; follower health bars), weapon_wheel.gd (hold Q: weapons +
                   #   medpacks / bandages, built by viewmodel.gd) and hud_commander.gd (built by commander.gd; bottom panel,
                   #   feed, groups; the commander's map sits in its right slot). Zombie bodies render
                   #   on layer 4 (zombie_body.RENDER_LAYER) so the shooter's map can leave them out
scripts/           # Shared logic, autoloads, RefCounted helpers (see below)
  loot_table.gd    # LootTable — pure roll helpers (roll_item_count, roll_kind); headless-safe
  interact_pick.gd # Interact — choose_nearest() contextual interact resolver
scenes/dressing/   # dressing scene templates (dressing_scene.gd root + dressing_slot.gd children):
                   #   barricade, pileup, burnt_car, camp, bin_trash, dumpster_trash
scenes/game/       # the 3D game: city.tscn (map + Dressing + environment + Rig), rig.tscn (player,
                   #   camera, viewmodel, HUDs, commander, ESC menu; shared with the museum)
scenes/museum/     # museum.tscn: test museum = City (built by scripts/museum/museum.gd)
                   #   + WorldEnvironment + Rig. Zoo / lighting lab / facade wall / survivors /
                   #   stations (dummies, surfaces, pen) / gym / stage (P picker, one exhibit
                   #   on a turntable; zoo + stage share _catalogue/_make); reset posts = Post.use() on E;
                   #   areas() + go() feed the ESC menu's "Go to" list; DRESSING = the sample
                   #   street (assets/city/sample_block.glb) + its own lamps + Dressing, K panel
scenes/test/       # 3D camera/aim test scenes (Brief 11) - 4 daylight + 4 night
                   #   + test_structures.tscn (overhang + room). Standalone, F6.
scripts/test/      # camera_rig.gd (4 view modes) + test_player.gd (locomotion,
                   #   aim, flashlight) + flicker_light.gd + test_hud.gd. Despite the
                   #   folder name, the 3D game's rig (scenes/game/rig.tscn) uses them
scripts/3d/        # city_import.gd — post-import for the OSM city GLB: material name -> city shader
                   #   prop_3d.gd — Prop3D (@tool): an assets/props model set on the ground, box
                   #     collider on layer 1 (cover + navmesh), `surface` meta for hit FX, state
                   #     INTACT / BURNT (charred override) / BURNING (+ Fire3D)
                   #   fire_3d.gd — Fire3D: CPU-particle flames + smoke + flickering shadowed light
                   #   viewmodel.gd — first-person arms/weapons/firing (child of the v6 camera)
                   #     (skinned arms posed per frame on grips; own FOV via X/Y stretch; own lights on render layer 2)
                   #   fp_loadout.gd — pure loadout + 2D ammo/reload rules (headless-tested)
                   #   loot_crate.gd — supply crate: E opens it into 1-3 Pickup3D (LootTable + Balance.LOOT
                   #     weights, own seeded rng; guarantee_weapon crate always has a weapon)
                   #   loot_scatter.gd — pure seeded jittered-grid scatter (crates: random but even);
                   #     LootCrate.spawn_all() feeds it the navmesh bounds and slides spots to walls
                   #   pickup_3d.gd — loot on the ground (physics layer 7 = interact ray only): ammo mag,
                   #     bandage / medpack into viewmodel.items (take_item; used from the Q wheel via
                   #     use_item), or a weapon via viewmodel.give() (the one it replaces drops)
                   #   impact_fx.gd — shared hit effects: surface_of() (collider meta "surface", else
                   #     normal -> ground/wall) + spawn() burst & bullet hole per Balance.IMPACT; used by
                   #     shooter and survivor shots; particles() = idle one-shot burst (caller emits)
                   #   street_light.gd — StreetLight (@tool): lamp + its states; roll() = deterministic
                   #     state from position (calm/wrecked odds by damage noise, Balance.STREET_LIGHTS);
                   #     shatter() when a bullet hits its LensHitbox (glass gone -> dark or sparking)
                   #   street_lights.gd — lines the road mesh's kerbs with StreetLights at runtime; rebuild()
                   #   zones.gd — calm / wrecked noise per match (setup(seed, rect, share)); lamps + dressing
                   #   dressing.gd — the city dressing: Dressing node after City in city.tscn. Match start:
                   #     _ready seeds GameState.world_seed + zones -> 2 physics frames (lamps placed) ->
                   #     generate(seed) -> commander bakes the navmesh (waits for `generated`) -> horde,
                   #     survivors, crates. Passes decide first (own rng each, static-map rays, own
                   #     occupancy grid), then build nodes. ITEMS maps ids to models + body kind.
                   #     It also gives the drawn strips a trimesh collider (City/StripCollision).
                   #   dressing_spots.gd — pure spot finding from road/footway UVs: parking, centrelines,
                   #     junctions, street-distance grid (no physics/textures: the headless server agrees)
                   #   dressing_scene.gd / dressing_slot.gd — scene templates (scenes/dressing/*.tscn)
                   #   pushable_3d.gd — shove-able RigidBody (bags, bins, carts: layer 8, stop bullets,
                   #     one owner; loose trash: layer 10, bullets pass, local only); push() = one entry
                   #   plants.gd — weeds/bushes as MultiMeshes (shader/plant_bend.gdshader), bend from
                   #     bodies and hits (ImpactFx.spawn pulses group "plants"), no colliders
                   #   commander.gd — 3D zombie commander (TAB swap with the FP shooter): RTS camera,
                   #     selection/orders/stances/groups/rally/merge, building fade, runtime navmesh bake
                   #   commander_fog.gd — commander fog of war: 2D light/occluder SubViewports -> vis +
                   #     explored textures -> full-screen quad (shader/commander_fog.gdshader); hides unseen enemies
                   #   commander_map.gd — commander minimap (top right): city snapshot under the fog's vis/explored
                   #     textures, units, seen enemies, camera view, gunshot hearing rings; LMB look, RMB send
                   #     (render layer 4 = drawn by shooter cameras, not the commander's)
                   #   zombie_3d.gd — 3D zombie unit: capsule placeholder + 2D stance machine in metres
                   #   character_anim.gd — Idle/Walk/Run/Death for a Quaternius-rig model under a body
                   #   npc_3d.gd — NPC survivor: 2D states (hide/relocate/follow/convert) + flee/cower when a
                   #     zombie sees it (react(): 20% cower); formation, armed shooting, hand-over;
                   #     spot helpers shared with crates: spot_by_wall, cover_score, outdoors, reachable
                   #   zombie_body.gd — zombie model: clips per variant/speed, root-motion strip, six
                   #     bone hitboxes (physics layer 6) -> zombie_3d.take_part_hit (returns Zombie3D.Hit),
                   #     limb hiding + gore burst, flinch() on a hit that takes nothing off
                   #     (render layer 3 = commander-only markers; group "noise_listeners" hears gunshots)
assets/weapons/    # CC0 weapon GLBs + fp_arms.glb (baked by assets/blender/other/build_fp_arms.py)
assets/characters/ # character GLBs (adventurer.glb, Quaternius CC0); licences in CREDITS.md
shader/            # fog_zc.gdshader (zombie-controller fog; fog_of_war.gdshader removed)
                   #   city_building / city_ground.gdshader — procedural facades + ground,
                   #   driven by UV/UV2/vertex-colour data baked by
                   #   assets/blender/maps/build_small_city.py (crop + wall tagging)
resources/         # city_tileset.tres; fonts/ (Share Tech Mono + Rajdhani, OFL)
sprites/           # weapon + entity PNG art
textures/          # generated tiles
test/              # headless unit tests (test_aim_model, test_melee, test_npc_aim,
                   #   test_weapon_visuals, test_loot_table, test_interact_pick,
                   #   test_city_dressing, test_fp_loadout)
docs/              # per-phase design specs + implementation plans
addons/godot_ai/   # MCP plugin — IGNORE
```

## scripts/ — shared logic
- **ui_style.gd** (`class_name UIStyle`, RefCounted) — **single source of truth
  for UI styling**: palette/border/font constants, `hp_color(pct)`, `fade()`,
  `box()` StyleBoxFlat builder, cached `font()` / `mono_spaced()` loaders.
  The visual counterpart of balance.gd; rules in `docs/design_system.md`.
- **balance.gd** — all tuning constants (see Autoloads). Includes `LOOT` block
  for loot box tuning (box count, item-count chances, per-kind weights, heal
  amounts, burst geometry, interact radii).
- **loot_table.gd** (`class_name LootTable`, RefCounted) — pure, headless-safe
  loot math: `roll_item_count(r, chance_two, chance_three) -> int`,
  `roll_kind(r, weights: Dictionary) -> Variant`. No Pickup or Balance references.
- **interact_pick.gd** (`class_name Interact`, RefCounted) — `choose_nearest(
  origin, candidates) -> int` contextual interact resolver (nearest-wins, per-type
  radius). Pure; unit-tested in `test/test_interact_pick.gd`.
- **weapons.gd** (`class_name Weapons`, RefCounted) — weapon catalogue
  (`get_data(id)`) + the shared `fire()` that spawns pellets with spread.
  Used by both shooter and armed NPCs so spread math lives in one place. Runs
  server-side; bullets replicate via the spawner.
- **weapon_data.gd** (`class_name WeaponData`, Resource) — per-weapon stat
  struct (damage, cooldown, mag_size, pellets, bullet_speed, aim_base/max,
  range fields, `is_special`, `is_melee`).
- **aim_model.gd** (`AimModel`) — spread/falloff/headshot math (`random_in_disk`,
  range→damage, `is_headshot`). Pure functions, unit-tested.
- **npc_aim.gd** (`NpcAim`) — armed-NPC accuracy: debuffs, recoil, fire cap.
- **melee.gd** (`class_name Melee`, RefCounted) — `forward_strike` cone + recent-hit
  fatigue math. Unit-tested.
- **weapon_visuals.gd** — weapon id → PNG texture map (Phase 5 visuals).
- **merge_manager.gd / zombie_controller.gd** — zombie-side control & merging.
  `zombie_controller.gd` also drives the RTS layer: drag/click selection, the
  stance toolbar + click-to-place patrol/flee points, control groups (Ctrl+1-9),
  the minimap, and gunshot world-ripples.
- **combat_math.gd** (`CombatMath`) — `can_attack(distance, contact_px, cooldown)`
  attack gate. **targeting.gd** (`Targeting`) — `nearest_index()` nearest-eligible
  enemy. **stance_logic.gd** (`StanceLogic`) — patrol-leg / arrival helpers.
  **minimap_math.gd** (`MinimapMath`) — world↔minimap mapping + `fuzz()`. All pure,
  unit-tested.
- **lobby_model.gd** (`LobbyModel`) — pure role claim/switch/capacity/start rules
  for the 1-zombie + up-to-4-shooter lobby (`test/test_lobby_model.gd`).
  **shooter_select.gd** (`ShooterSelect`) — `nearest_alive_index()` for picking
  the nearest living shooter (`test/test_shooter_select.gd`). Both pure.
- **health_bar.gd** (`HealthBar`, Node2D) — upright health bar above zombies, shown
  when damaged or selected. **minimap.gd** — AoE-style minimap (terrain from fog,
  fog-aware enemy blips, ghost blips, under-attack pulse, gunshot ripple,
  click-to-jump). **noise_ripple.gd** — brief world-space gunshot ripple.
- **shooter_lighting.gd** (`ShooterLighting`) — HUMAN-role fog of war built on
  Godot 2D lighting: generates a hard-edged cone flashlight texture and a soft
  radial halo texture, builds `LightOccluder2D`s from building/edge tiles and
  props, and exposes `setup(shooter, world, ...)` which assembles a dark
  `CanvasModulate` + a cone `PointLight2D` + a halo `PointLight2D` (both
  parented to the shooter so the beam tracks aim with no per-frame code) +
  static occluders. Called from `world.gd::_setup_fog()` on the HUMAN role only.
- **fog_zombie_controller.gd** (`FogZombieController`) — zombie-side explored-map
  fog, driving `fog_zc.gdshader`. Unchanged.
- **prop_scatter.gd** — seeded scenery placement (seed from GameState so both
  peers match). **ping_visual.gd** — command ping marker.

## Core systems
- **Loot boxes:** 8 closed crates (`LootBox`, `scenes/loot_box/`) scatter on
  walkable tiles at match start. Pressing `E` near a crate calls `b.open()` on the
  server, which rolls 1–3 items (via `LootTable`) and bursts them as `Pickup`
  nodes within `burst_radius_px` of the box — each landing on a validated walkable,
  prop-free tile. The crate sprite swaps to opened and replicates via
  `MultiplayerSynchronizer` (`ON_CHANGE`). All tuning in `Balance.LOOT`.
- **Zombie RTS control:** the ZOMBIE player commands the horde top-down. Each
  zombie runs a stance state machine (`Zombie.Stance`: aggressive / hold /
  patrol-attack / patrol-flee / skittish / flee-point) evaluated server-side, with
  nearest-visible-enemy targeting (`Targeting`, scanning `shooter`+`npcs`). Zombies
  attack on a cooldown for discrete damage (`Balance.<variant>.damage_per_hit` /
  `attack_interval`) and emit `took_damage`. Units (zombies + NPCs) separate via
  `NavigationAgent2D` RVO avoidance (`Balance.SEPARATION`). Stances are issued from
  the stance toolbar (`rpc_set_stance`); right-click move overrides until arrival.
  A minimap and a shared gunshot "noise event" (`World.emit_noise` → `noise_event`)
  drive map ripples, world ripples, and sound aggro (Aggressive zombies turn toward
  shots). Tunables: `Balance.SEPARATION/STANCE/MINIMAP/AGGRO`.
- **Inventory (3 slots):** `1`=pistol, `2`=heavy/special, `3`=melee
  (`select_pistol/heavy/melee` actions). `Q` swaps, `X` drops, `E` gives the
  special to a following NPC. Weapons: Pistol, Rifle, Shotgun, Machine Gun
  (full-auto), Melee — all stats in `Balance`.
- **Aiming:** the on-screen aim ring radius and the real bullet spread read the
  **same** Balance numbers, so they stay coupled. Held `focus_aim` (Ctrl)
  shrinks spread over time; moving/being hurt/recoil widen it. Range → damage
  falloff is mirrored by cursor opacity.
- **Headshots:** center-mass crit zone on zombies (`Balance.HEADSHOT`), 4×
  range-scaled damage, "HEADSHOT!" toast.
- **NPCs:** survivors hide, can follow the shooter, shoot zombies when armed, and
  get converted to zombies on contact over `convert_duration`.
- **Fog of war:** two independent systems. **Shooter (HUMAN role):** a dark
  `CanvasModulate` fog is pierced by a hard-edged flashlight cone and a soft
  personal halo, both `PointLight2D`s parented to the shooter and casting
  real straight-line shadows through Godot's 2D shadow system; static
  `LightOccluder2D`s are built from building/edge tiles and props, dynamic ones
  sit on zombies/NPCs/master. Lives in `scripts/shooter_lighting.gd`
  (`ShooterLighting`), assembled by `world.gd::_setup_fog()`. Tunables:
  `Balance.FOG_SHOOTER` (ambient darkness, beam range/angle/energy, halo
  radius/energy, shadow toggles). **Zombie-controller fog:** explored-map AoE2
  style, `FogZombieController` / `fog_zc.gdshader` — unchanged. Both systems
  toggleable; `Balance.WORLD.fog_enabled` default off.

## Conventions
- **All tuning goes in `balance.gd`.** Never hardcode gameplay numbers in scenes.
- **Authoritative server:** gameplay mutations happen server-side; clients send
  input. Spawners replicate bullets/entities. Check `multiplayer.is_server()`
  patterns before adding state changes.
- **Physics layers:** 1 player, 2 zombie, 3 bullet, 4 npc. 3D game: 1 world + solid props
  (the navmesh bakes mask 1 only), 2 zombie capsules, 4 NPCs, 5 lamp debris, 6 zombie part
  hitboxes, 7 loot (interact ray), 8 shared pushables (bags/bins/carts), 9 the museum's grab
  areas, 10 loose trash (outside `ImpactFx.SHOT_MASK`; `ImpactFx.shot_through` knocks it).
- **Groups:** `zombies`, `shooter`, `fast_zombie`, `npcs`, `pickups`, `loot_boxes`.
- **Pure math in RefCounted helpers** (`AimModel`, `Melee`, `NpcAim`, `Weapons`,
  `LootTable`, `Interact`, `CombatMath`, `Targeting`, `StanceLogic`, `MinimapMath`)
  so it can be headless-unit-tested in `test/`.
- **Testing gotcha:** the `test/` `SceneTree` scripts run via
  `Godot --headless --path . --script test/x.gd`, but that runner can't resolve
  `class_name` globals that extend scene types (`Pickup`, sometimes
  `AimModel`/`Weapons`) — reference helpers via `load("res://...")` in tests, and
  keep testable logic in RefCounted helpers. **Do not run these headless commands
  while the editor is open** — concurrent Godot processes can wipe `.godot/`
  ("Project data folder missing"; just Restart, it's cache). See CLAUDE.md Gotchas.

## Input map (`project.godot [input]`)
**2D game:** WASD move · `Q` swap weapon · `E` **interact** (contextual: open
nearest crate / grab nearest dropped item / give weapon to an adjacent following
NPC at tight radius / take a weapon back from an armed NPC — nearest-wins via
`Interact`) · `X` drop · `1/2/3` select slot · `Ctrl` focus aim · `F1` toggle
debug · arrows pan camera · toggle view.

**Added for the 3D test scenes** (Phase 10; no existing action was changed):
`move_forward` (W) · `move_back` (S) · `sprint` (Shift) · `crouch` (C — Ctrl is
already `focus_aim`) · `jump` (Space). The test scenes also read RMB (aim), ESC
(free the mouse), LMB (recapture it) and `1/2/3` (V1 preset cuts) directly,
without input actions.
