---
name: RTS Gap Analysis
overview: Gap analysis of RTS_Game_Plan.md against the current Godot prototype, listing missing systems and individual features, then an ordered task list with micro-tasks to finish the full plan.
todos:
  - id: task-1-data
    content: "Task 1: Data foundation, EventBus, JSON Resources, EntityManager"
    status: pending
  - id: task-2-map
    content: "Task 2: Map grid, resource nodes, match-scene integration, nav"
    status: pending
  - id: task-3-economy
    content: "Task 3: Real gather/deposit economy + spend costs"
    status: pending
  - id: task-4-construction
    content: "Task 4: Timed build/production queues, gather points, ghost validity"
    status: pending
  - id: task-5-selection
    content: "Task 5: Box/control-group selection and advanced commands"
    status: pending
  - id: task-6-combat
    content: "Task 6: Combat system, projectiles, death, stances"
    status: pending
  - id: task-7-roster
    content: "Task 7: Military/eco building & unit roster expansion"
    status: pending
  - id: task-8-fog
    content: "Task 8: Fog of war server + client + minimap"
    status: pending
  - id: task-9-winloss
    content: "Task 9: Win/loss conditions and end screens"
    status: pending
  - id: task-10-net
    content: "Task 10: Dedicated server-auth snapshots & validation"
    status: pending
  - id: task-11-tech
    content: "Task 11: Ages, research, tech effects, tech tree UI"
    status: pending
  - id: task-12-path
    content: "Task 12: AStarGrid2D pathfinding upgrade"
    status: pending
  - id: task-13-audio
    content: "Task 13: Audio system and VFX polish"
    status: pending
  - id: task-14-ai
    content: "Task 14: Placeholder AI, hotkeys, balance/stretch"
    status: pending
isProject: false
---

# RTS Plan Gap Analysis & Completion Tasks

The prototype under [`src/`](src/) is a playable move / build TH+house / train / LAN multiplayer loop. It is **ahead** of Phase 0–1 on camera, entities, and networking, but **missing** most of the AoE2-scale systems in the plan. Plan checkboxes are all unchecked and do not reflect current progress.

---

## What exists today (baseline)

| Area | Status |
|------|--------|
| Camera (WASD, edge scroll, zoom, rotate, FP) | Done |
| Units: villager + infantry, nav move | Done |
| Buildings: town hall + house, foundation → complete | Done |
| Tick command buffer (MOVE, PLACE_FOUNDATION, BUILD, TRAIN) | Done |
| Population cap from houses | Done |
| Resources (stocks + **passive** villager income) | Stub only |
| HUD top bar, selection panel, build/train, minimap | Partial |
| ENet 1v1 lobby + LAN discovery | Partial (listen-server, not dedicated auth) |
| Civ catalog (3 civs, different stats) | Data only |
| Terrain3D map ([`src/Maps/custom_map_1.tscn`](src/Maps/custom_map_1.tscn)) | Asset only, not in match scenes |

---

## Whole systems still to build

These are missing as coherent systems (not just a missing script):

1. **Architecture / data layer** — EventBus, JSON→Resource pipeline, composable components, entity manager as designed
2. **Dedicated server-authoritative networking** — headless server, state snapshots, client interpolation, validated RPCs for all commands
3. **Game world / map** — tile grid, procedural generation, resource node placement, nav rebake, match integration (Terrain3D or planned mesh)
4. **Real economy** — gather/carry/deposit loop, resource nodes, drop-off buildings, farms, build/train **costs**
5. **Combat** — attack loop, damage formula, projectiles, stances, death, attack-move
6. **Fog of war** — per-player tile visibility, server compute, client shader/hide enemies
7. **Technology / ages** — research queues, age-up, tech effects, tech tree UI
8. **Full content roster** — remaining units, buildings, upgrades per plan data tables
9. **Advanced pathfinding** — AStarGrid2D, group formations, threaded path requests (beyond NavigationAgent3D)
10. **Win / loss** — elimination checks, victory screen
11. **Audio** — AudioManager, buses, unit/UI/ambient sounds
12. **AI opponent** — placeholder build order / infinite resources skirmish bot
13. **Polish** — particles, hotkeys remap, map editor (stretch)

```mermaid
flowchart LR
  subgraph done [Partial_Done]
    Cam[Camera]
    Sel[SingleSelect]
    BuildBasic[TH_House]
    NetLan[LAN_Lobby]
  end
  subgraph missing [Must_Build]
    Econ[RealEconomy]
    Combat[Combat]
    Fog[FogOfWar]
    Tech[TechAges]
    Map[WorldMap]
    AuthNet[DedicatedAuthNet]
    Win[WinLoss]
  end
  done --> Econ
  Econ --> Combat
  Combat --> Fog
  Fog --> Tech
  Map --> Econ
  AuthNet --> Win
```

---

## Individual things still missing

Grouped by plan section:

### Architecture & data
- Autoloads: `EventBus`, `GameManager`, `NetworkManager` (plan shape), `ResourceCache`, `PlayerRegistry`, `FogManager`
- `UnitData` / `BuildingData` / `TechData` Resources + JSON loaders (`units.json`, `buildings.json`, `technologies.json`, `balance.json`)
- Component scenes: Health, Attack, Movement, Gather, Vision, Selection, Animation
- `entity_manager.gd`, system scripts under `scripts/systems/`

### Networking (beyond current lobby)
- Dedicated headless server + Dockerfile/export
- Snapshot protocol + delta compression
- Client position interpolation
- Full command RPCs: attack, gather, research, patrol, stop, gather point, delete
- Server-side validation (ownership, affordability, prereqs)
- Disconnect / rejoin; scale to 8 players

### World & map
- Tile grid (`grid_utils`), procedural `terrain_generator`
- Resource nodes: tree, gold/stone mines, berry bush, deer, fish
- Water, elevation/slow terrain
- Wire map into [`Main.tscn`](src/Main.tscn) / [`SinglePlayer.tscn`](src/SinglePlayer.tscn)
- Navmesh rebake on building place/destroy

### Units (content + behavior)
- Unit state machine (IDLE/MOVING/ATTACKING/GATHERING/RETURNING/BUILDING/DEAD)
- Full roster: militia line, spear line, archer/skirmisher, cavalry, siege
- Gather / repair / flee villager AI; gather-point auto-assign
- Formation movement; control groups; box/shift/double-click select

### Buildings (content + systems)
- Barracks, archery range, stable, blacksmith, university, lumber/mining camp, mill, farm, walls, watch tower, siege workshop
- Timed production queue (max 5); research component
- Multi-villager build progress with diminishing returns
- Building costs; garrison; tower attack

### Economy
- Carry caps, gather rates, drop-off routing
- Farms + reseed; depleting nodes
- Spend resources on train/build/research
- Remove or replace passive income stub in [`PlayerState.gd`](src/Data/PlayerState.gd)

### Combat
- Melee/ranged resolution; armor classes; bonus damage
- Projectiles (arrow, mangonel rock); splash
- Stances; death/corpse; garrison heal/attack bonus

### UI / input gaps
- Box select, control groups, attack-move (A+click), stop/hold/patrol/delete
- Command panel 3×3; production queue UI; tech tree panel
- Age/time display; win/loss screens
- Building ghost shader (green/red validity)

### Fog, tech, pathfinding, audio, AI
- Fog tile states + shader + hide enemies
- Ages Dark→Imperial + Phase-1 tech list through Castle/Imperial
- AStarGrid2D + separation + path cache/thread
- AudioManager + sound manifests + adaptive music stub
- Placeholder AI opponent

---

## Ordered completion tasks (with micro-tasks)

Order follows dependencies: foundation → economy → combat → full buildings → harden net → tech → polish. Adapt plan folder names to existing `src/` layout rather than a full restructure.

### Task 1 — Data foundation & EventBus
- Create `EventBus` autoload with plan signals
- Define `UnitData` / `BuildingData` / `TechData` Resource classes
- Add `data/units.json`, `buildings.json`, `balance.json` (minimal sets)
- Load via catalog or `data_manager`; migrate villager/infantry/TH/house off hardcode where practical
- Register entity IDs in a simple `EntityManager`

### Task 2 — Map & resource nodes
- Add tile/grid helpers; place trees, gold, stone, berries on match maps
- Resource node scenes + depletion counters
- Integrate playable map into Main/SinglePlayer (Terrain3D or flat grid first)
- Bake/update navigation for the playable area

### Task 3 — Real economy loop
- `GatherComponent` + villager states: walk → gather → return → deposit
- Drop-off: TC first; then lumber camp / mill / mining camp
- Wire deposit into `PlayerState`; stop passive income
- Enforce wood/food/gold/stone costs on train and build
- HUD rates reflect actual gather, not passive stub

### Task 4 — Construction & production hardening
- Timed build progress (multi-villager diminishing returns)
- Production queue with train time (not instant spawn)
- Gather point on buildings
- Building placement validation (footprint, resources, one-TH rules already exist — extend)
- Ghost validity feedback (shader or material)

### Task 5 — Selection & command UX
- Box select + shift-add + double-click same-type
- Control groups Ctrl+0–9 / 0–9
- Commands: stop, attack-move, repair; right-click context (enemy/resource/building)
- Formation offsets for multi-move

### Task 6 — Combat system
- `AttackComponent` + `combat_system` damage formula
- Right-click attack; chase when out of range
- Melee infantry fights; unit death + remove from pop
- Archer + arrow projectile; later mangonel splash
- Stances (aggressive / defensive / stand ground / no attack)

### Task 7 — Military & eco buildings roster
- Barracks → militia; Archery Range → archer; Stable → scout/knight (phased)
- Lumber camp, mill, mining camp, farm (+ reseed)
- Blacksmith (as research host); house/walls/tower as capacity allows
- Catalog entries + train lists + HUD buttons

### Task 8 — Fog of war
- Per-player tile fog on server tick from LOS
- Client fog texture/shader; hide enemy units when not VISIBLE
- Minimap fog overlay
- Sync fog diffs in multiplayer

### Task 9 — Win / loss
- Elimination: no TC and no villagers
- Standard victory when one player remains
- Victory/defeat UI screens; hook from sim tick

### Task 10 — Networking upgrade (server-auth)
- Separate authoritative sim path for host/dedicated
- State snapshots (units, buildings, resources) + client interpolation
- Validate all new commands server-side
- Headless `--server` entry + export preset; optional Docker
- Disconnect cleanup already partial — add pause/rejoin stub

### Task 11 — Technology & ages
- Research queue on TC/blacksmith/camps
- Loom + Feudal age-up; then Castle/Imperial and eco/military techs
- Apply effects to `PlayerTechState` multipliers
- `tech_tree_panel` UI (hotkey Y)

### Task 12 — Pathfinding upgrade
- AStarGrid2D aligned to tiles; update weights on build/destroy
- Optional thread queue + path cache
- Steering separation for clustered units

### Task 13 — Audio & VFX polish
- `AudioManager` + buses; select/move/attack/death variants
- Hit/build/gather particles; building damage visuals
- Adaptive music stub from local threat

### Task 14 — AI opponent & stretch
- Single-player bot: villager eco + barracks spam
- Hotkey remapping; map editor stretch goal
- Balance pass using `balance.json`

---

## Suggested milestone order (playable checkpoints)

1. After Tasks 2–3: **real eco skirmish** (gather wood/food, spend on villager)
2. After Tasks 4–6: **fight + build barracks → militia**
3. After Tasks 8–9: **fog + decisive matches**
4. After Task 10: **true 1v1 server-auth**
5. After Tasks 11–14: **full plan scope** (ages, audio, AI)

---

## Note on architecture drift

The live code does not match the plan’s `autoloads/` / `scenes/` / `scripts/systems/` layout. Completing the plan should **extend `src/`** with the missing systems rather than requiring a big-bang directory rename—unless you later want a dedicated restructure task.
