# AGENTS.md - ZPU-4 Desert Defense

Operational guide for coding agents working on this Godot project. Read this before changing
gameplay, UI, saves, NPCs, lighting or assets.

## 1. Project facts

- Engine: **Godot 4.7.2** (Forward+, Jolt physics, D3D12 on Windows).
- Project root: `C:\Users\olobu_nanowoh\OneDrive\Documents\mygames\mytown`.
- Main scene: `scenes/main.tscn`; entry script: `scripts/main.gd`.
- World: **4080 x 4080 m** desert (`DesertWorld.SIZE = 4080`, 9x the old 1360 map area).
  The inner **1360 x 1360 m** high-detail camp floor is preserved for save compatibility; four
  outer terrain strips fill the rest. The old second clearing **(-260, -220)** (48 m flat pad,
  `DesertWorld.get_second_castle_site()`) hosts only the decorative menu castle during INTRO.
- Five large empty castle clearings with IDs **1..5** (`DesertWorld.CASTLE_SITES`, 95 m flat
  radius + 45 m blend) stay empty in single-player. In LAN castle mode each player builds the
  Sculta default castle at their selected site ID; conflicts are reassigned to a free site.
- A Stronghold-Crusader-style RTL main menu (`scripts/main_menu.gd`, `scripts/menu_art.gd`,
  procedural art, no copied assets) runs during state INTRO while the HUD is hidden. It offers
  New Game, Continue, LAN host/join with site IDs, Settings, Help and Quit.
- Game is a Persian (RTL) desert defense game: ZPU-4 AA gun, enemy planes, resource loop
  (wood/iron/stone/meat), mosaic warehouses, cold storage, iron mine, laptop shop, two-storey base,
  four worker NPCs, huntable animals, natural day/night clock, save/load.
- The git repository root is the user's home folder, not this project. Always scope git:
  `git status --short -- .`, `git add scripts/main.gd ...`, and never `git add -A` from home.

## 2. Run and verify

Use the console executable; GUI executable is only for manual play.

```powershell
# Full gameplay regression
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_gameplay.tscn

# Warehouses, base, shop, visuals, day/night, tactical map, save/load
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_warehouse.tscn

# Stone quarry and NPC stone hauling
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_stone_mine.tscn

# Walls, A* routes and the wall ghost
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_wall_system.tscn

# Animals, hunting, NPC running and the cold storage
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_animals.tscn

# Bottom build dock, cards, prices and action routing
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_build_menu.tscn

# Player helicopter: pad, F mount, flight, landing and save data
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_helicopter.tscn

# Player tank: model, mount, driving, turret, camera, cannon, health, repair, save
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_tank.tscn

# Stronghold menu, five empty clearings, 4080 map, LAN host castle flow
& 'C:\Godot_v4.7.2-stable_win64_console.exe' --headless --path . res://tests/test_castle_lan.tscn
```

Two-process LAN castle test: run `tests/test_mp_castle_host.tscn` in the background, wait for
`mp_castle_host_ready.txt`, then run `tests/test_mp_castle_client.tscn` (port 7782, both scene
roots named `MpCastleTest`). Success lines: `MP CASTLE HOST TESTS PASSED` and
`MP CASTLE CLIENT TESTS PASSED`. The legacy co-op pair (`test_mp_host` + `test_mp_client`, port
7779) stays on site ID `0` and must keep passing.

Expected final lines:

```text
TESTS PASSED
WAREHOUSE TESTS PASSED
STONE MINE TESTS PASSED
WALL TESTS PASSED
ANIMAL TESTS PASSED
BUILD MENU TESTS PASSED
HELICOPTER TESTS PASSED
TANK TESTS PASSED
CASTLE LAN TESTS PASSED
```

All tests exit 0 on success. Godot 4 may still print `resources still in use at exit`;
that warning alone is not a failure. Inspect `SCRIPT ERROR`, `Parse Error`, `FAIL` and
`Invalid call` lines instead.

Visual checks need a real renderer (no `--headless`). Create a temporary scene under
`tools/` (for example a camera setup that calls `main.day_night.set_time(22.0, 2)` and saves
`get_viewport().get_texture().get_image()`), run it, inspect the PNG with the read tool, then
delete the scene and screenshots.

Screenshot tools write PNGs into the project root. **Delete screenshots, `.import` files and
logs before committing**; they are QA artifacts, not game assets.

## 3. Architecture

`main.gd` is the composition root and game-flow controller. It wires systems, handles input,
bullet pools, enemy fire, building interactions and the HUD. Do not add another unrelated
system to it; create a class and inject dependencies.

| File | Responsibility |
| --- | --- |
| `scripts/main.gd` | Scene composition, state machine (INTRO/PLAYING/PAUSED/GAMEOVER), input, bullets, enemy fire, build interactions, main-menu/LAN hooks |
| `scripts/world.gd` | 4080 m procedural desert (inner 1360 m detail floor + 4 outer strips), five empty castle clearings, second clearing, mesas, trees, décor, map texture, tree save/restore |
| `scripts/castle_model.gd` | Sculta default castle loader: normalized materials, owner-colored banners, simple wall/tower/gate/keep colliders, owner label |
| `scripts/castle_site_system.gd` | Session-only LAN castles per site ID, spawn point outside gate, owner removal/cleanup |
| `scripts/main_menu.gd` | Stronghold-style RTL main menu: new/continue/LAN/settings/help/quit, LAN host/join + 5 site buttons |
| `scripts/menu_art.gd` | Procedural menu art: cinematic gradient, crest, towers/flags, parchment panels |
| `scripts/animal.gd` | Wild animal AI: idle/eat/walk/gallop, flight bursts, death and meat yield |
| `scripts/animal_manager.gd` | Animal spawning/respawn, hunt reservations, human-threat queries |
| `scripts/cold_storage.gd` | Buildable 100-wood + 1M cold storage, 500 meat capacity, save data |
| `scripts/build_catalog.gd` | Pure data for the four build-dock categories and ten item definitions |
| `scripts/build_icon.gd` | Procedural vector icons for the build dock (no texture assets) |
| `scripts/build_menu.gd` | Bottom build dock: tabs, cards, animations, state-provider `Callable`, action signals |
| `scripts/helicopter.gd` | Player helicopter: pad parking, split rotors, spool, arcade flight, landing, save data |
| `scripts/tank.gd` | Player Karrar tank: terrain-following drive, animated turret/gun/wheels, damped chase camera, 125 mm shells, health/repair, exhaust/track dust/tree crush, save data |
| `scripts/net_session.gd` | ENet transport only: host/join/stop, connection signals, selected `local_site_id` (0 legacy, 1..5 LAN castle mode) |
| `scripts/net_sync.gd` | Co-op replication: transforms, heli pilot sync, NPC states, economy/build intents, host snapshots, LAN castle site registration/setup RPCs |
| `scripts/remote_soldier.gd` | The other player's replicated soldier body and rig |
| `scripts/player.gd` | Third-person soldier movement, closer interpolated camera, health and ladder climbing |
| `scripts/soldier_rig.gd` | Soldier model, head/camo, animation composition, lower-body lock for chop/repair |
| `scripts/face_rig.gd` | Procedural face on the scanned head: animated eyeballs, upper/lower eyelids, saccades, natural blinking/double blinks, eyelid follow and tiny head coordination (`head_face.gdshader`, `eye.gdshader`, `eyelid.gdshader`) |
| `scripts/backpack.gd` | Player's procedural backpack visual and load scaling |
| `scripts/laptop_ui.gd` | Website-style laptop, shop tabs, wallet, base construction page |
| `scripts/base_system.gd` | Base shell, house, patio, fire, benches, ladder/roof access, lockable door; delegates villagers |
| `scripts/villager_manager.gd` | Villager instances, seats, idle chatter, base-local routes, save data, avoidance |
| `scripts/npc_task_board.gd` | Reserves shared work targets; scores the nearest trees/warehouse sides by wall-aware walk length |
| `scripts/npc_path_service.gd` | Grid A* with relevant-wall bounds, same-side start/goal snapping, safe smoothing, route validation and travel cost |
| `scripts/villager_npc.gd` | Downloaded NPC model, work/rest shift state machine, walking, carrying, depositing, sitting, going inside |
| `scripts/npc_backpack.gd` | Large 3D NPC rucksack that grows with cargo |
| `scripts/npc_dialogue_controller.gd` | F dialogue panel, 1/2/3 command validation, distance close |
| `scripts/day_night_cycle.gd` | 24-hour clock, sun/moon, sky uniforms, ambient/fog/exposure, save data |
| `scripts/save_service.gd` | Builds and applies the save payload without owning scene nodes |
| `scripts/gun.gd` | ZPU-4 aiming, firing, heat, damage, repair |
| `scripts/aircraft.gd` | Enemy plane paths and attacks |
| `scripts/iron_mine.gd` | Iron nodes, placement, build/extract states, save data |
| `scripts/stone_mine_system.gd` | Advanced open-air quarry, player cutting bench, two NPC faces, build/save data |
| `scripts/terrain_fit.gd` | Shared terrain-conforming helpers: footprint min/max/base fit, foundation skirt/collider shaping, wall 1 m / 45 degree slope report and profile |
| `scripts/wall_definition.gd` | Three wall tiers, phase weights, worker/time/resource formulas |
| `scripts/wall_project.gd` | One modular wall project, horizontal layers, terrain-following block columns with foundation skirts, scaffold, colliders, health, save data |
| `scripts/wall_system.gd` | Two-click planning, slope/obstacle validation, terrain-conforming slice preview, projects, worker assignment and resource spending |
| `scripts/warehouse_system.gd` | Mosaic floors (terrain-fitted on highest ground + foundation skirt), grid snapping, 4x90 storage, free-capacity APIs |
| `scripts/fx.gd` | Explosions, smoke, dust, debris |
| `scripts/hud.gd` | Persian RTL HUD, clock, prompts, dialogue panel, pause/laptop/debug controls |
| `scripts/tactical_map.gd` | Top-right minimap and paused tactical map: terrain crop, icons, pan/zoom, markers |
| `scripts/sfx.gd` | Procedural/audio-file sound playback |
| `scripts/sky.gdshader` | Sky gradient, clouds, sun, moon, stars |

### Dependency direction

- Systems receive explicit dependencies in `setup(...)`; avoid autoloads for gameplay state.
- `base_system.gd` owns `VillagerManager`, which owns the four `VillagerNPC` nodes.
- `VillagerNPC` receives `world`, `warehouse`, `mine`, `base`, seat transform and model path;
  `BaseSystem.set_animal_manager()` / `set_cold_storage()` and `VillagerManager` propagate those
  two dependencies to every villager (including NPCs created later by `build()`).
- `NpcDialogueController` receives `hud`, `base`, `mine`, `stone_mine`, `player` and the animal
  manager; it must not reach into bullets, planes or the laptop.
- `AnimalManager` spawns/reserves animals and emits `animal_hunted(species, meat)`; it never owns
  money. `ColdStorageSystem` owns meat and emits `meat_changed(total)` for the HUD.
- `SaveService` reads/writes through public system APIs (`get_save_data`, `restore`). Add a
  new save field to the owning system, then one key in `SaveService.collect/apply`.
- `DayNightCycle` receives `Environment`, sky material, sun, moon, fill and rim from
  `main._build_environment()`. It does not create the environment itself.

## 4. GDScript conventions

- Use tabs and static typing for new code. `var x: float = ...`, `func f(a: int) -> void:`.
- When a dependency is intentionally untyped (to avoid circular preloads), annotate locals:
  `var patio_y: float = _base.site_position.y + PLATFORM_TOP`.
  Otherwise GDScript 4.7 fails with "Cannot infer the type ...".
- Prefer `const XScript := preload("res://scripts/x.gd")` in dependents over relying on
  `class_name` resolution. Headless runs can parse before the editor updates its global class
  cache, which caused `Identifier "SaveService" not declared` earlier.
- Use `process_mode = Node.PROCESS_MODE_PAUSABLE` for gameplay nodes and
  `PROCESS_MODE_ALWAYS` only for the root/UI that must survive pause.
- Use `_process` for timers/visuals, `_physics_process` only for bodies. NPCs are kinematic
  route walkers with an NPC/player/wall capsule; terrain height comes from `get_npc_ground_y`.
- Never compare floats exactly; use `absf(a - b) < epsilon` or `is_equal_approx`.
- Guard optional references (`if _hud != null`, `if is_instance_valid(npc)`).
- Keep Persian user-facing strings in UI/controller classes, not in low-level systems.
- Persian digits in HUD use `hud._fa(...)` or `hud.format_number(...)`.

## 5. Gameplay invariants (do not regress)

- Backpack caps: **90 wood / 10 iron / 20 stone**. Full wood blocks chopping, full iron blocks
  mining, full stone stops player cutting; NPC stone trips always carry exactly one block.
- Backpack visual grows with load and slows movement by **10% to 30%**.
- Player chop time: **4.2 s**; player mine tick: **8 s**.
- NPC work times: `CHOP_WORK_TIME = 21.0`, `MINE_WORK_TIME = 40.0`, `STONE_WORK_TIME = 40.0`
  (exactly 5x the player's 8 s stone cut).
- Stone quarry: cost **100 wood + 10 iron + 500,000 tomans**, 12 s build, requires the base,
  two NPC face slots; it may only be placed within 16 m of a stone outcrop. Stone is resource
  type **2** (sell 300,000 / buy 450,000).
- Wall: `RequiredWork = length × work_per_meter`; tier 1 is 2.5 worker-hours/m, a 10 m wall
  with five workers is 5 in-game hours. Capacity `ceil(length × 0.5)` (max 5 per 10 m).
  Walls consume stone progressively and pause on shortage.
- Terrain fitting: walls, warehouses, base, cold storage and both mines sit ON uneven ground.
  Structures sample their rotated footprint (`TerrainFitScript.footprint_info`), place their
  origin at `base_y = max terrain + 0.02`, and extend a foundation skirt/collider down to
  `min terrain - 0.35`. Old saves recompute the fitted Y on restore (base restore may lift a
  player saved inside the old, lower patio). NPCs on mine pads/terraces use
  `get_walk_height` via `VillagerManager.get_ground_y`.
- Wall terrain columns: each block column (~1.15 m) uses its own local max/min ground offset;
  blocks, top walkway, crenels, stairs, scaffold, pallets and segment colliders follow those
  offsets while still building layer by layer. A 1 m window along the wall line (0.25 m
  sampling) steeper than 45 degrees (rise > 1.0) rejects the plan with a Persian reason
  containing «۴۵» and colors that preview section red. Never remove this gate.
- Face animation: `SoldierRig` attaches `FaceRig` under `HumanHead`; `head_face.gdshader`
  discards the scanned painted eyes in object space, `face_rig.gd` animates two eye spheres and
  four eyelid caps with saccades, micro-saccades, random blinks/double blinks, eyelid follow and
  tiny head sway. It must stay pausable and seed per instance; keep `_test_face_animation` green.
- Map/menu/LAN invariants: `DesertWorld.SIZE = 4080`, inner camp floor `INNER_SIZE = 1360`, full
  map texture `SEGMENTS = 511` (`map_texture_size == SEGMENTS + 1`). All five `CASTLE_SITES`
  (IDs 1..5) are flat, ringed with boulders and **completely empty in single-player**. The menu
  decorative castle exists only during INTRO and is hidden on `_start_game()`; HUD is hidden in
  the menu and shown on game start. LAN castle mode uses site IDs 1..5; site ID 0 keeps the
  legacy co-op away-from-camp spawn and builds no castles. Host is authoritative for site
  assignment (reassign duplicate/invalid client IDs to the first free site). Session castles and
  their colliders are removed when a peer leaves or the session stops; they are never saved.
  Player/tank/helicopter/map limits were raised for the larger map (`Player.MAX_RADIUS = 2000`,
  `WORLD_LIMIT = 2000`, map `MAX_VIEW = 4400`); keep them in sync with `DesertWorld.SIZE`.

- NPC walk speed: `2.15`; NPCs do not use player movement speed.
- NPC run speed: **4.8** (`Man_Run`). Routes whose final point is farther than ~9 m run; patio/ramp/exit
  routes walk. Hunting always chases at run speed.
- Wild animals: **24 initial** (8 deer, 6 stag, 6 fox, 4 wolf), walk/run/idle/eat, 2.2 s flight
  bursts, 5.5 s recovery, respawn 45-90 s. Meat yield 4/6/2/3; no cash bounty.
- Cold storage: **100 wood + 1,000,000 tomans**, **8 s** build, **500 meat**, max one, requires the
  base and placement within 12-65 m of it. Hunting is blocked until it is built and has free space.
  Hunters carry `carry_type = 3` meat and deposit with `deposit_meat()`.
- Warehouse: **360 total**, four independent **90** quarters, one resource type per quarter.
  Players may only deposit into warehouses with F; direct withdrawal was removed. Construction
  costs consume the **combined warehouse + backpack pool**.
- Base cost: **100 wood + 2,000,000 tomans**; only one base; NPCs exist only after building.
- Shop: wood sell **100,000** / buy **150,000**; iron sell **500,000** / buy **700,000**.
  Selling 100 wood must pay exactly 10,000,000.
- Save file: `user://zpu4_save.json`; no saving during chop/repair/build/mine/mounted states.
- Starting wallet: 0; starting state INTRO; first confirm starts play.
- Day length: `1440 s` real = 24 in-game hours; start at **16:30**; clock pauses with pause.
- NPC work shift: **8 in-game hours** of chopping/mining, then **16 in-game hours** rest at base;
  valid assigned tasks auto-resume after rest.
- Door lock: only allowed when all four villagers are inside; locked door has a static collider
  and is reopened only from the Esc debug panel.
- Camera distance is **3.78** (sprint +0.34, FOV 56/60); `physics/common/physics_interpolation`
  is enabled so the camera uses `get_global_transform_interpolated()` while running.
- Ladder climbing travels a multi-point path with collisions disabled; never teleport the
  player directly to the roof.
- NPCs deposit until `warehouse_system.get_free_capacity(type) <= 0`, then return to the fire
  and sit. Wood loops repeat; iron loops carry one unit per trip.
- Shared targets are reserved through `NpcTaskBoard`: **1 NPC per tree**, **2 iron slots**,
  **2 stone quarry slots** and **4 warehouse deposit sides**. Never send two workers to the
  same tree or the same quarry face.
- NPCs have `collision_layer = 4`, `collision_mask = 14` (NPCs + player + walls) and the
  player mask is `13` (world + NPCs + walls). Built walls use layer **8** so villagers cannot
  pass through them while still ignoring terrain layer 1. Wall routes are detoured around wall
  ends by `WallSystem.detour_route()`.
- NPC cargo is visible only while carrying and hides on deposit/return/sit.

## 6. NPC work state machine

`VillagerNPC` states: `SITTING`, `STANDING`, `WALKING`, `CHOPPING`, `MINING`, `SIT_DOWN`,
`INSIDE`, `STONE_CUTTING`, `WALL_WORKING`, `WAITING`. Commands: `command_wood()`,
`command_iron()`, `command_stone()`, `command_return()`, `command_wall()`.

Flow:

1. Command validates warehouse free capacity (wood) or built mine (iron).
2. NPC stands, exits the patio via `VillagerManager.get_exit_route`, then routes outside via
   `get_route_outside`.
3. Wood: `NpcTaskBoard` reserves the nearest unclaimed tree (capacity 1), then the NPC stands
   1.5 m away and chops for 21 s, topples it, gains 28-42 wood.
   Iron: reserves one of two mine slots, walks to that slot, mines 40 s, gains 1 iron.
   Stone: reserves one of two quarry faces, cuts for 40 s, then carries exactly one stone block
   on its shoulder to the warehouse and repeats.
4. Carries cargo with `NpcBackpack`, reserves a warehouse deposit side through `NpcTaskBoard`,
   walks to that side and deposits with `deposit_resource`.
5. If cargo/warehouse capacity remains, repeats. If capacity is full, returns to the fire.
   If a tree/mine/quarry/warehouse slot is temporarily occupied, the NPC waits in place and
   retries instead of abandoning the task and walking to the fire.
6. Return route uses `get_return_route` and ends at the seat; NPC sits and hides cargo.
7. After **8 in-game hours** of actual work, the NPC finishes depositing, returns to the fire,
   rests for **16 in-game hours**, then resumes the assigned task if it is still valid.
8. `command_inside(true)` routes all villagers through the door to four interior spots.
   `BaseSystem.set_door_locked(true)` succeeds only when all are inside; the door blocker gets
   collision layer 1 and the pivot animates closed.
9. Wall workers are assigned from the wall panel. `WallSystem.assign_workers()` gives idle
   villagers reserved slots on alternating sides; `WallProject.tick()` counts only villagers in
   `WALL_WORKING` and advances the current horizontal layer.

Routes are waypoint arrays of `Vector3`. Before walking, `WallSystem.plan_npc_route()` runs the
A* predictor against built walls. `NpcPathService.predict()` (see `docs/NPC_PATHING.md`) expands
its grid to include relevant wall networks, snaps start/goal only to free cells reachable by a
clear 2D line, forbids corner cutting and validates the final route with `route_clear`.
`BaseSystem.set_wall_system()` wires `path_cost` into `NpcTaskBoard`, which picks the nearest
tree/warehouse side by real walk length and rejects walled-off targets (`INF`). Every frame
`VillagerNPC._move_along_route()` checks `is_npc_route_clear(global_position, _route)` before
moving: if a wall was finished across a cached route, the NPC holds and replans every 0.35 s
(never walking into the wall), then waits/retries or sidesteps if no safe route exists.
Avoidance from other NPCs is only applied when its probe point is wall-clear. Walking snaps to
`BaseSystem.get_npc_ground_y()` so NPCs do not collide with the patio, ramp or terrain.

Saved NPC data includes task, state, carry type/amount, target tree/warehouse. On restore,
`apply_save_data` rebuilds the task and route.

## 7. Day/night details

- `DAY_LENGTH_SECONDS = 1440.0`, `START_HOUR = 16.5`.
- Sun path: `theta = (hour - 6) / 24 * TAU`; sun direction uses
  `Vector3(cos(theta) * 0.82, sin(theta), 0.42).normalized()`.
- `day_amount` and `night_amount` drive sun/moon energy, sky colors, fog, exposure, clouds,
  stars and HUD mood.
- The sky shader receives `sun_dir`, `moon_dir`, `night_amount`, `zenith_color`,
  `mid_sky_color`, `horizon_color`, `sun_color`, `cloud_shadow`, `cloud_lit`.
- `DayNightCycle.clock_changed(hour, minute, day)` drives `hud.set_clock`.
- Time is saved under the `"time"` key. Loading an old save without it leaves the current
  time untouched.
- Keep night playable: moon energy ~0.3, ambient ~0.2, exposure ~1.18. Do not make it pitch
  black; the base fire and lamp emissives are the intended night landmarks.

## 8. UI conventions

- All HUD layout is RTL (`LAYOUT_DIRECTION_RTL`) and uses Vazirmatn.
- Reuse `_make_panel`, `_make_label`, `_make_button`; do not hand-roll styles.
- The top-right minimap (`TacticalMapScript`, mode 0) replaces the old gun/heat/player health
  bars. Keep the underlying damage/heat mechanics and the overheat warning; do not re-add bars.
- The Esc tactical map (`TacticalMapScript`, mode 1) supports drag-pan, wheel zoom, left-click
  markers, right-click removal and the «کل نقشه» / «مرکز روی سرباز» buttons. Markers are shared
  with the minimap through `GameHUD._map_markers` and are currently session-only.
- The Esc overlay is the **bottom build dock** (`BuildMenu`): a centred four-tab row and horizontally
  centred item cards, with a separate top utility bar for resume, wallet/resources, map, laptop,
  save/load, sound and debug. Do not re-add the old vertical pause card.
- Dock categories: **دیوار** (three wall tiers + management), **غذا** (cold storage),
  **معدن و انبار** (iron mine, stone mine, warehouse), **پایگاه** (base + laptop).
- `BuildMenu` is view-only: gameplay state arrives through `main.get_build_menu_state(item_id)` and
  actions leave as `build_action_requested`. Keep costs, gates and placement logic in `main.gd`.
- The map panel hides the build dock while open and restores it on close; the same applies to the
  wall, mine and laptop panels. Do not leave the dock half-visible behind a detail panel.
- The debug drawer lives under the top-bar gear button; keep speed, send-all-inside and door-lock
  controls working while the tree is paused.
- `F` near the parked helicopter mounts it with priority over NPC dialogue and warehouse deposit.
  Piloting blocks the normal `E`/`R`/`B`/`N`/`V`/`K` inputs in `main._unhandled_input`; `F`
  mid-air is a GTA-style bail (free-fall, `Space` opens the parachute, hard landings damage or
  kill), and the empty helicopter spins down pilotless (`helicopter.bail_out()`).
- The laptop is a separate full-screen UI; pause remains active while it is open.
- NPC dialogue uses the HUD panel (`show_npc_dialogue`, `set_npc_dialogue_body`,
  `hide_npc_dialogue`) and is controlled by `NpcDialogueController`. Key `5` sends a villager to
  hunt; it is rejected until the cold storage exists and has meat space.
- Wall projects are selected with the «پروژه‌ی بعدی» button; assignment auto-falls back to the
  first incomplete project if the selected one is complete.
- The minimap shows manual markers as numbered pins inside `MINIMAP_RANGE` and as direction-only
  edge arrows beyond it (GTA style). Both modes share `GameHUD._map_markers`.
- The Esc pause card no longer exists as a separate panel; the build dock is the pause UI.
- Prompts are short: `"F گفتگو و فرمان"`, `"E پیاده شدن"`, etc.
- Add a test assertion whenever you add a HUD field that gameplay depends on.
- The right resource panel is a Stronghold-style aggregate: small icon + total usable amount
  (warehouse + backpack). Score/kills are intentionally absent from it.

## 9. Save/load contract

`SaveService.VERSION` is 1. Payload keys:

```text
version, saved_at, player, resources, stats, gun, helicopter, tank, warehouses, mine, stone_mine, walls, cold_storage, base, time, trees, planes
```

- `can_save()` returns a Persian reason or `""`.
- `prepare()` closes dialogue, cancels transient actions, resets cameras, mouse mode and bullets.
- `apply()` restores player, resources, stats, gun, warehouses, mine, base/NPCs, time, trees,
  planes, then main calls `_set_paused(false)`.
- New persistent data must be added to the owning system and to both `collect` and `apply`.
- Cold storage is restored **before the base**, because villagers need it for hunt/deposit routes.
  Animals are not saved; they respawn fresh each run. NPC meat (`carry_type = 3`) is saved with the
  normal carry fields and is delivered after loading when the cold storage exists.
- Base save owns `door_locked`; NPC save owns `inside`, `assigned_task`, `work_left`, `rest_left`
  and `resting`. Resources include `stone`; the quarry is saved under `stone_mine`; wall projects
  are saved under `walls` (start/end, tier, progress, paid stone, workers, HP, pause state).
- Keep old saves working: use `data.get("key", default)` and tolerate missing arrays/dicts.
- Test save/load by mutating state after saving, reloading, then asserting the saved values.

## 10. Testing and QA workflow

1. Run both headless tests before and after a change.
2. For visual work, run a non-headless preview and inspect PNGs with the read tool.
3. Check for `SCRIPT ERROR`, shader compile errors, missing resources and parse failures.
4. Delete temporary `*.log`, `*.png`, `*.png.import` and `tools/preview_*` scripts before commit.
5. `git status --short -- .`; stage only project files and intentional assets.
6. Commit with a focused message (e.g. `Add natural day/night clock and extract NPC dialogue`).

Current automated coverage in `tests/test_warehouse.gd` includes warehouse grid/storage,
player backpack, shop, character visuals, procedural face animation (two eyeballs, four eyelids,
full blink/reopen, 30 s simulated saccades and natural blink count), warehouse/base terrain fitting
and foundation skirts, closer interpolated camera, smooth ladder path,
day/night sun/moon/clock, debug speed, base construction, four NPCs, all-inside routing,
door lock/unlock and persistence, eight-hour shift timing, distinct tree/warehouse claims,
NPC-only collision layers and per-NPC exit lanes, stone quarry construction/storage/hauling,
wall formulas/two-click planning/NPC assignment/horizontal layers/progressive collision/terrain-following columns and foundations/45 degree 1 m slope rejection and red preview section,
A* wall-avoiding villager routes (long walls, near-wall starts, U-shaped openings, enclosed
targets, stale-route rejection and live re-planning), the doubled map, the second castle clearing, the top-right
minimap and tactical map pan/zoom/markers, minimap edge arrows for out-of-range markers, and
save/load including time.

`tests/test_animals.gd` covers the 24-animal/4-species population, Gallop clips, `Man_Run`,
hunting being blocked without a cold storage, the 100-wood + 1M cold-storage build (with terrain
fitting/foundation assert), meat carry and deposit, and the absence of a cash bounty.

`tests/test_build_menu.gd` covers the four categories and ten items, replacing the old pause card,
tab switching, disabled-card reasons, enabled states after resources, base construction, wall /
cold-storage / iron / stone / warehouse placement routing, the map utility and resume.

`tests/test_helicopter.gd` covers the split-rotor model nodes, pad parking on the terrain, F
mount/camera takeover, rotor spool, takeoff, forward flight and yaw, refused mid-air exit,
landing and dismount, save round-trip (including hover/camera/light settings), save blocking
while piloted and F doing nothing far away, the steady seamless rotor loop, rotor blur/wash dust/
slipstream/landing light nodes, the HUD flight strip, hover assist, camera modes, ground effect,
translational lift, vortex-ring state, the low bail-out auto-land and hard-touchdown trauma.

`tests/test_tank.gd` covers the Karrar GLB and animated turret/gun/road-wheel parts, baked
collision removal, pad parking, F mount, tank health bar at 500 armour (and the absence of any
tank aiming marker/crosshair), driving/steering/braking and terrain following, turret traverse
and gun elevation, camera smoothing (including a 2 m terrain bump being filtered vertically),
one-shell fighter kills, barrel/hull recoil, muzzle light and fire-smoke emitter, upgraded
explosion with lingering `ImpactSmoke`, damage/smoke/enemy fire, destruction, R repair, save
round-trip, tree crushing and the tank audio streams.

`tests/test_castle_lan.gd` covers the Stronghold-style main menu, LAN panel and site-ID selection,
the 4080 m map and outer terrain strips/colliders, the five flat/empty/separated castle sites,
their emptiness in single-player, hiding the decorative menu castle and showing the HUD when a
game starts, building the host castle at the chosen site ID, its label/banner color/colliders and
spawn point, and cleanup on session end.

`tests/test_mp_castle_host.gd` + `tests/test_mp_castle_client.gd` are the two-process LAN castle
test (port 7782, root `MpCastleTest`): host starts at site 1, client requests the duplicate site
1, host reassigns site 2, both peers build both castles with correct labels/colors, and each
player spawns outside their own castle gate.

The co-op tests are two processes (`tests/test_mp_host.tscn` + `tests/test_mp_client.tscn`,
run together per `docs/MULTIPLAYER.md` section 6): hosting, joiner spawn away from camp,
movement replication both ways, shared-warehouse snapshot, joiner deposit into the host
warehouse and a joiner NPC command moving a host villager. Both test scene roots are named
`MpTest` on purpose so RPC node paths match.

## 11. Common pitfalls

- **Godot exits 0 even when scripts fail at runtime.** Always read logs for `SCRIPT ERROR`.
- **Type inference with untyped members** is the most common parse failure. Annotate locals.
- **`VillagerManager.clear()` nulls the house reference.** `build()` must call `_reset()`,
  not `clear()`, or NPCs get added to a null parent.
- **NPC movement is terrain-following.** Do not call `move_and_slide()` with a capsule; the
  patio/ramp route was tuned around direct height snapping.
- **Camera uses interpolated transforms.** Keep `physics/common/physics_interpolation=true`
  and `get_global_transform_interpolated()` in `player.gd`; reverting either brings back the
  running judder.
- **Climb disables collision temporarily.** Always finish or call `cancel_climb()` before save,
  mount, respawn or load, otherwise the player stays with collision layer 0.
- **Door lock is gated by `are_all_villagers_inside()`.** Restore uses `force=true` because the
  saved state was already validated. Do not remove that gate from normal gameplay.
- **Always release task-board claims** on task change, return, rest, inside, cancel and tree
  invalidation. A leaked claim permanently removes a tree/mine slot/warehouse side.
- **NPC collision uses layer 4 with mask 14.** Built walls are layer **8**; player mask is
  **13**. Do not put NPCs or walls on world layer 1 or patio/terrain routing will deadlock again.
- **Wall projects build by layer, not by column.** `WallProject._refresh_visuals()` must keep
  all lower layers complete before showing any higher layer. Do not replace this with scaling
  the whole wall.
- **Wall placement requires a valid preview and at least one stone.** Progress is paid in
  stone increments by `WallProject.tick()`; never pre-deduct the full cost twice.
- **Wall save/restore must run after the base restore**, because saved wall workers need NPCs.
  `SaveService.apply()` restores `walls` after `base`.
- **Keep near-camp terrain heights stable.** Existing saves store base, mine, warehouse and wall
  positions. Extra outer dune amplitude must fade in beyond ~160 m; the second castle pad is the
  only intentional flattening. `DesertWorld.get_second_castle_site()` returns its centre.
- **Terrain fitting is vertically integrated.** Structures use `TerrainFitScript` for origin Y and
  foundation depth (warehouse `TerrainFoundation` + `foundation_bottom` meta, mines/cold storage
  base, base platform/step skirts). Restore paths must recompute the fitted Y from terrain so old
  saves load cleanly; `WallProject.configure` derives column offsets/foundations from the world.
  Do not place walls at the old flat `height_at(start)` only — they must follow per-column terrain
  and reject any 1 m stretch steeper than 45 degrees.
- **Wall colliders extend below ground.** `_update_colliders` uses max column base + built height
  for the top and min column ground - 0.30 for the bottom; `_colliders[0].position.y > 0.1` is
  asserted by `test_wall_system`. Stairs/ramp and `get_face_position` include the local base
  offset. Wall preview slices reuse `_preview_slices` and color bad 45-degree ranges red.
- **Face shader/material gotchas.** `head_face.gdshader` needs the `obj_pos` varying from VERTEX
  and only discards inside the two eye ellipses; eye/eyelid shaders use object-space/gaze UV and
  sampled skin patch UV. Keep the eyelid radii slightly different to avoid closed-lid z-fighting.
  Face tests call `face.advance(dt)` directly after `set_process(false)` so timings must stay in
  `face_rig.gd` (saccade 45–90 ms, blink 2.1–5.4 s interval, ~11% double blinks).
- **NPC routes are validated live, not just when planned.** A wall finished mid-route must block
  the NPC's cached path: keep the per-frame `is_npc_route_clear()` check and the hold/replan
  branch in `VillagerNPC._move_along_route()`; never restore a direct `[target]` fallback when
  `plan_npc_route` returns empty. `NpcPathService._nearest_free_connected` must keep the 2D
  line-clear check so start/goal cells never snap across a wall. Target selection uses
  `NpcTaskBoard`'s route-cost provider (`INF` = unreachable) — keep it wired from
  `BaseSystem.set_wall_system()`.
- **Base routes can be blocked by player walls.** `BaseSystem.get_route_outside` must keep the
  direct-A* fallback when the base waypoints are clipped, `VillagerNPC._trim_route_to_clear`
  keeps exit movement alive, and `WallSystem._path_obstacles()` must include ground-level parked
  vehicles (not a roof-parked helicopter). `SaveService.apply` restores the helicopter/tank
  after `base` and `walls` so the heli landing probe lands on roofs instead of the base floor.
- **The minimap and tactical map are 2D overlays, not SubViewports.** `world.map_texture` is built
  from the terrain grid and `TacticalMap` crops it. Keep `v = (z + SIZE/2) / SIZE`; swapping the
  axes flips the map and its icons. Rebuild-test `_test_tactical_map` after icon changes.
- **Health bars were removed on purpose.** `set_gun_health()`, `set_heat()` and
  `set_player_health()` remain as gameplay hooks; `set_heat()` is what powers the overheat warning.
  Do not re-add the old left-side bars.
- **The build dock is view-only.** Prices, gates and the current placement state must come from
  `main.get_build_menu_state()`; do not duplicate costs in `build_menu.gd` or the catalog.
- **Refresh the dock explicitly after world changes.** While the tree is paused, `BuildMenu._process`
  does not run, so call `hud.refresh_build_menu()` after building/spending or state changes.
- **Detail panels hide the dock.** `show_map_panel()`, `show_wall_panel()`, `_toggle_mine_panel(true)`
  and `open_laptop()` set the dock's main visibility to false; their close paths must restore it.
- **The helicopter model must keep split rotor nodes.** `models/helicopter/*.glb` needs `Body`,
  `MainRotor` and `TailRotor` nodes with pivots on their spin axes. If the model is replaced,
  re-check `MODEL_YAW_OFFSET`, `SKID_OFFSET`, the collider box and `MOUNT_RADIUS`.
- **Piloting is a mounted state.** `player.mounted` is true while flying, the soldier position is
  synced to the cockpit every physics frame, and saving stays blocked. A force-exit must always
  go through `helicopter.set_piloted(false)` so the camera and collider reset together.
- **The tank camera must not copy terrain pitch.** `PlayerTank._process` follows `_cam_follow`
  with a slow vertical filter, aims with `get_aim_direction_stable()` (yaw/turret/elevation only)
  and never uses hull pitch/roll or recoil; `_apply_camera_obstruction()` is the Spring-Arm.
  Do not replace this with `look_at(tank.global_position)` or a stiff spring — that reintroduces
  the terrain-bump shake and the "bolted to the back" feel.
- **Tank model parts are animated in model space.** `tank.gd` rotates `_turret_parts` around
  `TURRET_PIVOT`/`GUN_PIVOT` and the GLB's own baked collider is deleted; keep the name-based
  classification lists in sync if the model is replaced. The 125 mm shell must use
  `apply_hit(point, SHELL_DAMAGE_SCALE)` so one direct hit destroys a fighter.
- **Tank tree crushing is proximity-based.** `_crush_trees_ahead()` checks standing trees in the
  hull footprint and calls `world.topple_tree`; walls are still handled by the NPC path service,
  not by the tank collider (disabled while driving). Do not re-enable the collider while driving.
- **Co-op replication is host-authoritative for shared state.** `NetSync` owns every `rpc_*`;
  `main.gd` only sends intents. The joiner's planes/NPC AI stay frozen locally and are driven by
  host packets — do not unfreeze them on the client or both simulations will fight.
- **RPC node paths must match on both peers.** Both sides run the same `main.tscn`, and the MP
  test scenes deliberately share the root name `MpTest`; renaming one side breaks every RPC with
  "Failed to get path from RPC" even though the connection succeeds.
- **Helicopter flight strip / feel.** While piloting, `GameHUD.set_heli_flight()` (driven from
  `main._update_gameplay_ui`) shows health, speed, clearance, vertical speed and assist states;
  do not re-add a generic health bar for the soldier/gun. Damage also uses smoke/fire particles,
  toasts and prompt percentages. Zero health starts the spin-descent (`crashing` block in
  `helicopter.gd`); the wreck is only repaired on foot with `R` (`REPAIR_TIME = 15 s`). The
  rotor sound is the project-generated steady loop `audio/helicopter_rotor_steady.wav` — keep it
  continuous in cruise (volume/pitch only follow spool, damped, plus a whisper of speed); never
  swap back to the old fly-by recording, whose loop swells. Flight extras: `V` hover assist,
  `X` chase/close/cinematic cameras, `L` landing light, ground effect + translational lift,
  vortex-ring state at slow steep descents, rotor blur disc, wash dust and boost slipstream.
  A low slow bail-out (`<=12 m`, `<3 m/s`) auto-lands the empty heli intact; otherwise it wrecks.
  Hard touchdowns (`touchdown` signal) report via toast and damage above ~8 m/s; the chase
  camera itself applies no shake offset and no banking roll in climb/descent/acceleration —
  keep it that way (a previous per-frame roll multiply accumulated into severe horizon shake).
- **Parachute opening.** `Space` in free-fall deploys a pilot chute that inflates the canopy over
  `CHUTE_OPENING_TIME = 0.45 s` (`player._chute_open_progress/_chute_drag`); sink only settles to
  `CHUTE_SINK_SPEED` after inflation, steering is weak until open, and the flare near the ground
  drops sink to ~3.3 m/s. Keep the opening shock and the 12-panel canopy/skirt in sync when
  retuning. `fall_damage_for()` thresholds (11/22/34 m/s) are tested — change them together.
- **Positional audio needs strong falloff.** Enemy shots use square attenuation with a small
  `unit_size` in `Sfx._play_3d`; do not raise their unit size back to the old blanket 34 m,
  which made distant fire sound like it was at the listener.
- **Grass is baked, not MultiMesh.** In this Godot build `MultiMesh` instance buffers read back
  as identity here (verified with a probe), so `world.gd` bakes tufts into one static
  `ArrayMesh` instead. Re-test with a screenshot before switching back.
- **Terrain smoothing stays outside the camp.** Detail attenuation is scaled by
  `smoothstep(160, 520, r)` so saved camp heights do not move; the lake basin and mountain
  clusters live beyond 300 m from the origin.
- **Helicopter landing uses a downward raycast.** `_ground_y_at` in `helicopter.gd` probes
  terrain + structure tops (mask 9) so the heli can sit on roofs, floors, walls and mesas.
  The chase camera is GTA/COD-style damped: mouse input feeds `_cam_yaw_target`/
  `_cam_pitch_target`, the orbit/heading/focus angles ease toward them, position rides a
  critically damped spring (`_cam_velocity`), orientation is `Basis.slerp` toward the
  smoothed focus (never raw `look_at` on the physics-stepped transform — that was the
  visible shake), and `_clamp_camera_position()` raycasts focus→camera (mask 9) so the
  camera pulls in instantly instead of clipping terrain/structures.
- **Cold storage must be restored before the base.** Villagers need it for `command_hunt()` and
  `_go_cold_storage()` while `BaseSystem.restore()` applies NPC tasks. `SaveService.apply()` restores
  `cold_storage` before `base`.
- **Always release the animal claim** through `_release_claims()`/`_release_hunt_claim()` on task
  change, return, rest, inside, death and load. A leaked `hunter_id` removes an animal from hunting.
- **Hunting pays meat, not cash.** `AnimalManager.animal_hunted` carries the meat amount; money is
  never added in `_on_animal_hunted()`. `ColdStorageSystem.deposit_meat()` only accepts meat when
  the building is `built`.
- **Animal models face +Z** and use layer 16 with mask 8 (walls). Do not put them on the NPC/player
  layers; hunting is distance/attack based, not physical collision.
- **Don't reorder base build steps.** The manager needs `_house` added to the tree before
  `setup(...)`/`build()` so global seat transforms are correct.
- **Day/night pause state** is controlled by `day_night.paused` and `_set_paused`; keep them in
  sync when adding new pause paths.
- **Shader uniforms** must exist in `sky.gdshader` before `set_shader_parameter`; a typo
  silently does nothing.
- **Git root is home.** A bare `git add .` stages personal files. Scope paths.
- **Do not delete `.uid` or `.import` files that belong to committed assets.** Project-local
  `.uid` files for committed scripts are expected; import caches are generated.

## 12. Assets and licensing

- `models/Soldier_human.glb`: modified Mixamo/three.js Vanguard body (head geometry removed).
- `models/human_head.glb`: Grab3D Human Head, CC0 1.0.
- `models/soldier_camo.png`: recolored from the soldier texture atlas.
- `models/npc/villager_Male_*.glb`: Quaternius Animated Men, CC0 1.0; see
  `models/npc/LICENSE.txt`. Models are scaled to ~1.84 m at `MODEL_SCALE = 0.38`.
- `models/animals/*.gltf`: Quaternius Ultimate Animated Animals (deer, stag, fox, wolf), CC0 1.0;
  see `models/animals/LICENSE.txt`. They face +Z and are scaled per species in `AnimalManager.SPECIES`.
- `models/helicopter/military_helicopter.glb`: Mint "Military Transport Helicopter" from the local
  `F:\3dmodels` library, CC0 1.0. Rotors were split into `Body`/`MainRotor`/`TailRotor` nodes in
  Blender 5.2 before import; see `docs/HELICOPTER.md` for the exact rules. Do not overwrite the
  library source in `F:\3dmodels` — derive exports into the project instead.
- `models/castle/desert_castle.glb`: original project asset generated with Sculta-Pipe from the
  source `models/castle/desert_castle.sculta` (no third-party geometry/textures). Gate faces
  Godot `+Z`, ~37 x 37 m footprint, 15 named mesh parts. Godot imports it with the committed
  `.glb.import`. The menu background, crest and heraldry are original procedural code
  (`menu_art.gd`), not assets from Stronghold Crusader.
- Audio belongs to the original React project unless noted. Do not add assets with unclear
  licenses; record attribution in README and next to the asset.

## 13. Known follow-ups

- Fine-tune seated pose/bench alignment for the downloaded NPC rigs (visual only).
- Add a permanent NPC work integration test (wood deposit + iron deposit + return/sit).
- Wall system: connect enemy damage, gradual tier upgrade and dedicated top-of-wall navmesh;
  current API/health/save foundation is ready but not wired to ground enemies.
- Consider sleep/skip-time and night gameplay effects (enemy behavior, NPC schedules).
- More economy sinks for iron and warehouse upgrades.
- Food/meat consumption, selling or cooking; the cold storage currently only accumulates meat.
- Animal audio, predator behavior, taming and saved animal populations.
- Multi-slot saves and graphics/audio settings persistence.
