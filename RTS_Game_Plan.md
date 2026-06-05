# AoE2-Inspired RTS in Godot 4 — Complete Game Plan
> **Stack:** Godot 4.x · GDScript · 3D · Server-Authoritative Multiplayer · 1 Generic Civ · Modular Architecture

---

## Table of Contents
1. [Architecture Philosophy](#1-architecture-philosophy)
2. [Project Directory Structure](#2-project-directory-structure)
3. [Core Systems Overview](#3-core-systems-overview)
4. [Networking Architecture](#4-networking-architecture)
5. [Game World & Map](#5-game-world--map)
6. [Unit System](#6-unit-system)
7. [Building System](#7-building-system)
8. [Economy System](#8-economy-system)
9. [Combat System](#9-combat-system)
10. [Villager AI](#10-villager-ai)
11. [Player Input & Selection](#11-player-input--selection)
12. [HUD & UI](#12-hud--ui)
13. [Camera System](#13-camera-system)
14. [Fog of War](#14-fog-of-war)
15. [Technology / Research Tree](#15-technology--research-tree)
16. [Win / Loss Conditions](#16-win--loss-conditions)
17. [Pathfinding](#17-pathfinding)
18. [Audio System](#18-audio-system)
19. [All Scene Files (.tscn)](#19-all-scene-files-tscn)
20. [All Script Files (.gd)](#20-all-script-files-gd)
21. [All Resource Files (.tres / .res)](#21-all-resource-files-tres--res)
22. [Data Tables (JSON / CSV)](#22-data-tables-json--csv)
23. [Autoloads / Singletons](#23-autoloads--singletons)
24. [Server Binary](#24-server-binary)
25. [Phased Development Roadmap](#25-phased-development-roadmap)
26. [Technical Risks & Mitigations](#26-technical-risks--mitigations)

---

## 1. Architecture Philosophy

### Guiding Principles

| Principle | Implementation |
|-----------|---------------|
| **Data-driven** | Every unit, building, and tech is a `Resource` loaded from JSON. No hard-coded stats. |
| **Server-authoritative** | Simulation runs 100% on the dedicated server. Clients are dumb renderers + input senders. |
| **ECS-lite** | Use Godot nodes as entities, but all logic lives in composable component scripts attached as children. |
| **Decoupled signals** | Systems communicate via a global `EventBus` autoload. No direct cross-system calls except through well-defined interfaces. |
| **Scale-ready** | Every system is designed with "add a second civ" in mind — nothing is hardcoded to civ 0. |

### Server vs Client Responsibility Split

```
SERVER (headless Godot)
├── Full simulation tick (unit movement, combat, economy)
├── Pathfinding execution
├── Fog of War state per player
├── Win/loss detection
└── RPC broadcasts to clients

CLIENT
├── Rendering (meshes, particles, shaders)
├── Input capture → RPC to server
├── Interpolated unit positions
├── Local HUD / UI state
└── Audio
```

### Tick Model
- Server runs a fixed **200ms authoritative tick** (5 ticks/sec) for game state.
- Server runs a **physics tick at 60 Hz** for collision and short-distance movement smoothing.
- Clients interpolate visual positions between received state snapshots.
- All RPC calls are **unreliable for position updates**, **reliable for commands**.

---

## 2. Project Directory Structure

```
rts_game/
├── project.godot
├── export_presets.cfg
│
├── autoloads/                      # Singletons registered in Project Settings
│   ├── game_manager.gd
│   ├── event_bus.gd
│   ├── network_manager.gd
│   ├── resource_loader_cache.gd
│   ├── player_registry.gd
│   └── fog_of_war_manager.gd
│
├── scenes/
│   ├── main/
│   │   ├── main.tscn               # Entry point scene
│   │   └── main.gd
│   ├── world/
│   │   ├── game_world.tscn         # Root of in-game scene
│   │   ├── game_world.gd
│   │   ├── terrain/
│   │   │   ├── terrain_chunk.tscn
│   │   │   └── terrain_chunk.gd
│   │   └── water/
│   │       └── water_plane.tscn
│   ├── units/
│   │   ├── base_unit.tscn
│   │   ├── base_unit.gd
│   │   ├── villager/
│   │   │   ├── villager.tscn
│   │   │   └── villager.gd
│   │   ├── militia/
│   │   │   ├── militia.tscn
│   │   │   └── militia.gd
│   │   ├── archer/
│   │   │   ├── archer.tscn
│   │   │   └── archer.gd
│   │   ├── knight/
│   │   │   ├── knight.tscn
│   │   │   └── knight.gd
│   │   ├── siege/
│   │   │   ├── mangonel.tscn
│   │   │   └── mangonel.gd
│   │   └── components/             # Composable unit components
│   │       ├── health_component.tscn
│   │       ├── health_component.gd
│   │       ├── attack_component.tscn
│   │       ├── attack_component.gd
│   │       ├── movement_component.tscn
│   │       ├── movement_component.gd
│   │       ├── gather_component.tscn
│   │       ├── gather_component.gd
│   │       ├── vision_component.tscn
│   │       └── vision_component.gd
│   ├── buildings/
│   │   ├── base_building.tscn
│   │   ├── base_building.gd
│   │   ├── town_center/
│   │   │   ├── town_center.tscn
│   │   │   └── town_center.gd
│   │   ├── barracks/
│   │   │   ├── barracks.tscn
│   │   │   └── barracks.gd
│   │   ├── archery_range/
│   │   │   ├── archery_range.tscn
│   │   │   └── archery_range.gd
│   │   ├── stable/
│   │   │   ├── stable.tscn
│   │   │   └── stable.gd
│   │   ├── blacksmith/
│   │   │   ├── blacksmith.tscn
│   │   │   └── blacksmith.gd
│   │   ├── university/
│   │   │   ├── university.tscn
│   │   │   └── university.gd
│   │   ├── lumber_camp/
│   │   │   ├── lumber_camp.tscn
│   │   │   └── lumber_camp.gd
│   │   ├── mining_camp/
│   │   │   ├── mining_camp.tscn
│   │   │   └── mining_camp.gd
│   │   ├── mill/
│   │   │   ├── mill.tscn
│   │   │   └── mill.gd
│   │   ├── farm/
│   │   │   ├── farm.tscn
│   │   │   └── farm.gd
│   │   ├── house/
│   │   │   ├── house.tscn
│   │   │   └── house.gd
│   │   ├── wall/
│   │   │   ├── wall_segment.tscn
│   │   │   └── wall_segment.gd
│   │   ├── tower/
│   │   │   ├── watch_tower.tscn
│   │   │   └── watch_tower.gd
│   │   ├── siege_workshop/
│   │   │   ├── siege_workshop.tscn
│   │   │   └── siege_workshop.gd
│   │   └── components/
│   │       ├── production_queue_component.tscn
│   │       ├── production_queue_component.gd
│   │       ├── research_component.tscn
│   │       └── research_component.gd
│   ├── resources/                  # World resources (trees, mines, etc.)
│   │   ├── tree.tscn
│   │   ├── tree.gd
│   │   ├── gold_mine.tscn
│   │   ├── gold_mine.gd
│   │   ├── stone_mine.tscn
│   │   ├── stone_mine.gd
│   │   └── berry_bush.tscn
│   ├── projectiles/
│   │   ├── arrow.tscn
│   │   ├── arrow.gd
│   │   ├── bolt.tscn
│   │   └── mangonel_rock.tscn
│   ├── ui/
│   │   ├── hud.tscn
│   │   ├── hud.gd
│   │   ├── minimap.tscn
│   │   ├── minimap.gd
│   │   ├── selection_panel.tscn
│   │   ├── selection_panel.gd
│   │   ├── resource_bar.tscn
│   │   ├── resource_bar.gd
│   │   ├── command_panel.tscn
│   │   ├── command_panel.gd
│   │   ├── tech_tree_panel.tscn
│   │   ├── tech_tree_panel.gd
│   │   ├── production_queue_ui.tscn
│   │   ├── production_queue_ui.gd
│   │   ├── building_placement_ghost.tscn
│   │   ├── building_placement_ghost.gd
│   │   ├── lobby/
│   │   │   ├── lobby.tscn
│   │   │   └── lobby.gd
│   │   └── main_menu/
│   │       ├── main_menu.tscn
│   │       └── main_menu.gd
│   └── camera/
│       ├── rts_camera.tscn
│       └── rts_camera.gd
│
├── scripts/
│   ├── server/
│   │   ├── game_server.gd          # Dedicated server entry logic
│   │   ├── server_tick.gd          # Authoritative simulation tick
│   │   └── server_state_broadcaster.gd
│   ├── networking/
│   │   ├── rpc_definitions.gd      # All RPC function signatures (documentation)
│   │   ├── client_connection.gd
│   │   └── state_snapshot.gd       # Snapshot serialization/deserialization
│   ├── systems/
│   │   ├── pathfinding_system.gd   # AStarGrid3D wrapper
│   │   ├── combat_system.gd
│   │   ├── economy_system.gd
│   │   ├── construction_system.gd
│   │   ├── fog_system.gd
│   │   ├── tech_tree_system.gd
│   │   └── population_system.gd
│   ├── data/
│   │   ├── data_manager.gd         # Loads all JSON data tables
│   │   ├── unit_data.gd            # UnitData Resource class definition
│   │   ├── building_data.gd        # BuildingData Resource class definition
│   │   ├── tech_data.gd            # TechData Resource class definition
│   │   └── resource_data.gd        # ResourceNodeData class definition
│   └── utils/
│       ├── math_utils.gd
│       ├── grid_utils.gd
│       └── pool_manager.gd         # Object pooling (projectiles, particles)
│
├── resources/                      # Godot .tres / .res resources
│   ├── unit_data/
│   │   ├── villager.tres
│   │   ├── militia.tres
│   │   ├── man_at_arms.tres
│   │   ├── archer.tres
│   │   ├── crossbowman.tres
│   │   ├── knight.tres
│   │   └── mangonel.tres
│   ├── building_data/
│   │   ├── town_center.tres
│   │   ├── house.tres
│   │   ├── barracks.tres
│   │   └── ...
│   ├── tech_data/
│   │   ├── feudal_age.tres
│   │   ├── castle_age.tres
│   │   ├── imperial_age.tres
│   │   ├── loom.tres
│   │   ├── double_bit_axe.tres
│   │   └── ...
│   └── shaders/
│       ├── fog_of_war.gdshader
│       ├── unit_highlight.gdshader
│       ├── building_ghost.gdshader
│       └── terrain_blend.gdshader
│
├── data/                           # JSON data tables
│   ├── units.json
│   ├── buildings.json
│   ├── technologies.json
│   ├── civilizations.json
│   └── balance.json
│
├── assets/
│   ├── models/
│   │   ├── units/
│   │   ├── buildings/
│   │   ├── terrain/
│   │   └── props/
│   ├── textures/
│   ├── audio/
│   │   ├── units/
│   │   ├── ui/
│   │   └── ambient/
│   └── fonts/
│
└── server/                         # Standalone server project / export
    ├── server_main.gd
    └── Dockerfile
```

---

## 3. Core Systems Overview

```
┌─────────────────────────────────────────────────────────────┐
│                        SERVER                               │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐   │
│  │ Economy  │  │  Combat  │  │  Pathfind│  │   Fog    │   │
│  │ System   │  │  System  │  │  System  │  │  System  │   │
│  └────┬─────┘  └────┬─────┘  └────┬─────┘  └────┬─────┘   │
│       └─────────────┴─────────────┴──────────────┘         │
│                         EventBus                            │
│       ┌─────────────────────────────────────────┐          │
│       │           GameManager (tick loop)        │          │
│       └─────────────────────┬───────────────────┘          │
│                             │                               │
│            NetworkManager (ENet / WebSocket)                │
└─────────────────────────────┬───────────────────────────────┘
                              │  RPCs (state snapshots + events)
┌─────────────────────────────┴───────────────────────────────┐
│                        CLIENT                               │
│  ┌──────────┐  ┌──────────┐  ┌──────────┐  ┌──────────┐   │
│  │Rendering │  │   HUD    │  │  Camera  │  │  Input   │   │
│  │Interpolat│  │          │  │          │  │  Handler │   │
│  └──────────┘  └──────────┘  └──────────┘  └──────────┘   │
└─────────────────────────────────────────────────────────────┘
```

---

## 4. Networking Architecture

### Transport Layer
- **ENet** (Godot's built-in `ENetMultiplayerPeer`) — UDP, reliable/unreliable channels.
- Server listens on port `7777` (configurable via CLI arg `--port`).
- Max players: 8 (configurable).

### Connection Flow
```
Client                         Server
  │── connect_to_server() ────────▶│
  │◀── confirm_connection(peer_id)─│
  │── send_player_info(name, civ) ─▶│
  │◀── lobby_state_update() ───────│  (broadcast to all)
  │                                 │
  [All players ready]               │
  │◀── start_game(seed, config) ───│  (broadcast)
  │── load_world(seed) ────────────▶│  (client loads locally)
  │◀── initial_state_snapshot() ───│
  │── ready_ack() ─────────────────▶│
  │◀── [game ticks begin] ─────────│
```

### RPC Channel Architecture

| Channel | Type | Used For |
|---------|------|---------|
| 0 | Reliable ordered | Commands (build, attack, research) |
| 1 | Reliable ordered | Chat, lobby |
| 2 | Unreliable | Position/state snapshots (high frequency) |

### State Snapshot Protocol
Every 200ms the server sends each client a compressed state snapshot:

```gdscript
# state_snapshot.gd
class StateSnapshot:
    var tick: int
    var units: Array[UnitState]      # position, hp, animation_state, owner
    var buildings: Array[BuildingState]
    var resources: Dictionary        # per-player: {wood, food, gold, stone, pop, pop_cap}
    var fog_updates: Array[Vector2i] # tiles revealed/hidden since last snapshot
```

### Client Commands (Client → Server, Reliable)
```gdscript
# All validated server-side before execution
rpc("cmd_move", unit_ids: Array[int], target_pos: Vector3)
rpc("cmd_attack", unit_ids: Array[int], target_id: int)
rpc("cmd_gather", unit_ids: Array[int], resource_id: int)
rpc("cmd_build", villager_ids: Array[int], building_type: String, grid_pos: Vector2i)
rpc("cmd_train_unit", building_id: int, unit_type: String)
rpc("cmd_research", building_id: int, tech_id: String)
rpc("cmd_set_gather_point", building_id: int, pos: Vector3)
rpc("cmd_delete_unit", unit_id: int)
rpc("cmd_stop", unit_ids: Array[int])
rpc("cmd_patrol", unit_ids: Array[int], waypoints: Array[Vector3])
```

### Anti-Cheat / Validation
Server validates every command:
- Unit ownership check (does this player own these unit IDs?)
- Resource affordability before training/building
- Tech prerequisite check before research
- Population cap before training
- Build zone collision check

---

## 5. Game World & Map

### Map Representation
- Map is a **flat grid** of `N x N` tiles (default 240x240 = "Large" map, configurable).
- Each tile is `2.0` world units wide.
- Terrain is a `MeshInstance3D` with a custom terrain shader blending up to 4 texture layers.

### Tile Data Structure
```gdscript
# grid_utils.gd
class TileData:
    var type: TileType           # GRASS, DIRT, WATER, FOREST, SHALLOWS
    var elevation: float         # 0.0–5.0, affects movement speed
    var passable: bool
    var resource_node_id: int    # -1 if none
    var building_id: int         # -1 if none
    var navigation_region: int   # for NavMesh grouping
```

### Terrain Generation (Procedural)
`terrain_generator.gd`:
1. Generate base heightmap via **FastNoiseLite** (fractal brownian motion).
2. Flatten areas for starting positions (equidistant player spawns).
3. Place resource clusters (forest patches, mine nodes, berry bushes) using Poisson disk sampling.
4. Generate water bodies where elevation < threshold.
5. Seed is sent from server → clients reproduce identical map deterministically.

### Navigation Mesh
- Use **NavigationRegion3D** baked at map load time.
- Each tile's passability is baked into the nav mesh.
- When a building is placed, call `NavigationServer3D.bake_from_source_geometry_data()` to rebake the affected region.
- Forest tiles are passable at 50% speed (slow terrain modifier).

### Resource Nodes

| Node | Resource | Amount | Respawn |
|------|----------|--------|---------|
| Tree | Wood | 100 | No |
| Gold Mine | Gold | 800 | No |
| Stone Mine | Stone | 400 | No |
| Berry Bush | Food | 125 | No |
| Deer | Food | 140 | Moves (fleeing AI) |
| Farm | Food | 175/cycle | Yes (costs Wood) |
| Fish | Food | 200 | No |

---

## 6. Unit System

### Unit Class Hierarchy
```
BaseUnit (base_unit.gd)
├── Villager (villager.gd)         # Gathers + builds
├── MilitaryUnit (military_unit.gd)
│   ├── Infantry
│   │   ├── Militia → ManAtArms → LongSwordsman
│   │   └── Spearman → Pikeman
│   ├── Ranged
│   │   ├── Archer → Crossbowman
│   │   └── Skirmisher → EliteSkirmisher
│   ├── Cavalry
│   │   ├── ScoutCavalry → LightCavalry
│   │   └── Knight → Cavalier → Paladin
│   └── Siege
│       ├── Mangonel → Onager
│       ├── Scorpion → HeavyScorpion
│       └── BatteringRam → CappedRam
```

### UnitData Resource (data-driven)
```gdscript
# scripts/data/unit_data.gd
class_name UnitData extends Resource

@export var id: String
@export var display_name: String
@export var scene_path: String
@export var hp: int
@export var armor_melee: int
@export var armor_pierce: int
@export var attack_damage: int
@export var attack_type: AttackType        # MELEE, RANGED, SIEGE
@export var attack_range: float
@export var attack_speed: float            # attacks per second
@export var movement_speed: float
@export var line_of_sight: int             # in tiles
@export var train_time: float              # seconds
@export var cost: Dictionary               # {wood:0, food:50, gold:0, stone:0}
@export var population_cost: int
@export var required_age: AgeType
@export var required_building: String
@export var upgrades_to: String            # next unit in line, "" if terminal
@export var armor_class: Array[String]     # e.g. ["Infantry", "Foot Soldier"]
@export var bonus_damage: Dictionary       # {armor_class: damage}
```

### Unit State Machine
Each unit runs a **StateMachine** component with these states:

```
IDLE ──▶ MOVING ──▶ ATTACKING
  │          │           │
  ▼          ▼           ▼
GATHERING  FOLLOWING  DEAD
  │
  ▼
RETURNING (carrying resources back to drop-off)
  │
  ▼
BUILDING (villager only)
```

States are structs, not nodes. The state machine is a plain GDScript class for server-side efficiency.

### Unit Components (Node children of base_unit.tscn)

| Component | Responsibility |
|-----------|---------------|
| `HealthComponent` | HP, armor, death event |
| `AttackComponent` | Attack timer, target acquisition, projectile spawning |
| `MovementComponent` | Velocity, path following, arrival detection |
| `GatherComponent` | Resource type tracking, carry amount, drop-off logic |
| `VisionComponent` | LOS radius, fog-of-war tile reveal list |
| `SelectionComponent` | Highlight mesh, selection circle |
| `AnimationComponent` | CLIENT ONLY — drives AnimationTree |

### Damage Formula
```
final_damage = max(1, base_attack - target_armor[attack_type])
             + sum(bonus_damage[class] for class in target.armor_classes)
```

---

## 7. Building System

### BuildingData Resource
```gdscript
# scripts/data/building_data.gd
class_name BuildingData extends Resource

@export var id: String
@export var display_name: String
@export var scene_path: String
@export var size: Vector2i           # footprint in tiles (e.g. 4x4 for TC)
@export var hp: int
@export var armor_melee: int
@export var armor_pierce: int
@export var cost: Dictionary
@export var build_time: float        # seconds per villager; scales down with more builders
@export var population_provided: int
@export var garrison_capacity: int
@export var production_units: Array[String]   # unit IDs this building can train
@export var research_techs: Array[String]     # tech IDs researchable here
@export var required_age: AgeType
@export var required_buildings: Array[String] # prerequisites
@export var attack_range: float      # 0 = no attack (towers have this)
@export var line_of_sight: int
```

### Building Placement System
`construction_system.gd`:
1. Client requests placement via `cmd_build` RPC.
2. Server validates:
   - All tiles in footprint are passable and unoccupied.
   - Player has resources.
   - Player has tech prerequisites.
3. Server creates "foundation" entity (0% progress, blocks tiles).
4. Assigned villagers pathfind to foundation and start building.
5. Each villager tick increments `build_progress`. Multiple villagers scale via `1 / (1 + 0.5 * (n-1))` diminishing returns.
6. At 100%, foundation becomes fully functional building.

### Production Queue
- Each production building has a queue of max 5 items.
- Each item has a `remaining_time: float`.
- On tick, decrement head of queue. On completion, spawn unit at gather point or building exit.
- Research queue is separate (max 1 item at a time per building).

---

## 8. Economy System

### Resources
```gdscript
# economy_system.gd
enum ResourceType { WOOD, FOOD, GOLD, STONE }

class PlayerEconomy:
    var wood: float
    var food: float
    var gold: float
    var stone: float
    var population: int
    var population_cap: int        # = 5 per House, 5 per TC, max 200
```

### Gathering Rates (base, before upgrades)

| Resource | Rate | Carry Cap | Drop-off Building |
|----------|------|-----------|-------------------|
| Wood | 25/min | 10 | Lumber Camp, TC |
| Food (berries) | 18/min | 10 | Mill, TC |
| Food (farm) | 22/min | 10 | Mill, TC |
| Food (hunt) | 33/min | 35 | TC, Mill |
| Gold | 30/min | 10 | Mining Camp, TC |
| Stone | 27/min | 10 | Mining Camp, TC |

### Gather Loop (per villager, server tick)
```
1. Villager at resource → increment carry_amount at gather_rate * delta
2. carry_amount >= carry_cap → switch to RETURNING state
3. Pathfind to nearest valid drop-off for that resource type
4. Arrive at drop-off → add carry_amount to player.economy[resource]
5. Emit EventBus.resource_deposited(player_id, resource_type, amount)
6. Switch back to GATHERING state, pathfind back to resource
7. If resource depleted → find nearest of same type → or go IDLE
```

### Farm System
- Farm is a building placed on flat ground (2x2 tiles).
- Has a `food_remaining` counter initialized from BuildingData.
- Villager auto-assigned to farm gathers until `food_remaining == 0`.
- Farm auto-queues re-seeding if `auto_reseed` is enabled (costs Wood).
- Player must have a Mill to improve farm gather rate.

### Trade (stub for future)
- Market building defined in data but trade route logic stubbed out.
- `market_stub.gd` emits a warning if interacted with.

### Technology Upgrades to Economy
All upgrade bonuses are stored in `PlayerTechState` and applied as multipliers:
```gdscript
# Example: Double-Bit Axe
wood_gather_rate_multiplier *= 1.15
```

---

## 9. Combat System

### Attack Resolution (server-side, `combat_system.gd`)
```
Every unit tick:
  if unit.state == ATTACKING:
    if target out of range: switch to MOVING (chase)
    if attack_timer >= attack_speed:
      resolve_attack(attacker, target)
      reset attack_timer

resolve_attack(attacker, target):
  if attacker.attack_type == RANGED:
    spawn_projectile(attacker.position, target)
  else:
    apply_damage(target, calculate_damage(attacker, target))

calculate_damage(a, t):
  dmg = max(1, a.data.attack_damage - t.armor[a.data.attack_type])
  for cls in t.data.armor_classes:
    dmg += a.data.bonus_damage.get(cls, 0)
  return dmg
```

### Projectile System
- Projectiles are lightweight server-side entities (not full nodes).
- `ProjectileState { id, owner_id, target_id, position, speed, damage }`.
- Server tracks them in a `Dictionary` by ID.
- Each tick, projectile moves toward target. On arrival, applies damage.
- Client receives projectile spawn/destroy events and renders visually.

### Unit Targeting AI (simple, placeholder)
- **Aggressive stance**: auto-attack any enemy in LOS.
- **Defensive stance**: attack enemies that enter attack range only.
- **Stand ground**: attack enemies in range, don't chase.
- **No attack**: never auto-attack.
- Stance stored per unit in `UnitState`.

### Garrison System
- Units can garrison inside Towers, Town Centers, and Castles (future).
- Garrisoned units provide +1 attack to the building per unit.
- Units heal at 1 HP/sec while garrisoned.

---

## 10. Villager AI

### Villager State Machine (Extended)
```
IDLE
  │── assigned to resource ──▶ GATHER_WALK (pathfind to resource)
  │                                    │
  │                              GATHERING (at resource)
  │                                    │ carry_cap reached
  │                              RETURNING (pathfind to drop-off)
  │                                    │ arrived
  │                              DEPOSITING ──▶ back to GATHER_WALK
  │
  │── assigned to build ──▶ BUILD_WALK ──▶ BUILDING ──▶ IDLE
  │
  │── assigned to repair ──▶ REPAIR_WALK ──▶ REPAIRING ──▶ IDLE
  │
  └── attacked ──▶ FLEE (run away from attacker, then IDLE)
```

### Auto-Assign Logic
When a new villager is trained from Town Center:
1. If gather point is set → walk to gather point.
2. At gather point, scan for nearest unoccupied resource.
3. Auto-assign to that resource.

### Building Repair
- Villager can repair any owned building.
- Costs Wood at a rate proportional to missing HP.
- Repair rate: 20 HP/min (upgradeable).

---

## 11. Player Input & Selection

### Input Handler (`hud.gd` + `rts_camera.gd`)

#### Selection
- **Left click**: select single unit/building under cursor.
- **Left drag**: rubber-band multi-select (box select).
- **Shift + click/drag**: add to selection.
- **Double-click**: select all units of same type on screen.
- **Ctrl + 0-9**: assign control group.
- **0-9**: recall control group.

#### Selection Implementation
```gdscript
# hud.gd
func _do_box_selection(rect: Rect2) -> void:
    selected_units.clear()
    for unit in get_tree().get_nodes_in_group("selectable"):
        var screen_pos = camera.unproject_position(unit.global_position)
        if rect.has_point(screen_pos) and unit.owner_id == local_player_id:
            selected_units.append(unit)
    emit_signal("selection_changed", selected_units)
```

#### Commands
- **Right click on ground**: move command.
- **Right click on enemy**: attack command.
- **Right click on resource**: gather command.
- **Right click on own building**: garrison / set gather point.
- **Right click on damaged building (villager selected)**: repair command.
- **A + left click**: attack-move command.
- **H**: hold position.
- **S**: stop.
- **P**: patrol.
- **Delete**: delete selected units.

#### Formation Movement
When moving multiple units:
1. Compute bounding box of selected units.
2. Compute target positions in a grid/column formation around the target point.
3. Issue individual move commands to each unit with offset positions.
4. Units maintain relative formation during movement.

---

## 12. HUD & UI

### HUD Layout (inspired by AoE2 DE)
```
┌──────────────────────────────────────────────┐
│  [Resources: W:150 F:200 G:75 S:0]  [Age]   │ ← resource_bar.tscn
│  [Pop: 12/50]    [Time: 12:34]   [Menu]      │
├──────────────────────────────────────────────┤
│                                              │
│             GAME WORLD (3D VIEW)             │
│                                              │
├───────────────┬──────────────────────────────┤
│  [MINIMAP]    │   [SELECTION PANEL]          │ ← bottom bar
│  minimap.tscn │   selection_panel.tscn       │
│               │   [COMMAND PANEL]            │
│               │   command_panel.tscn         │
└───────────────┴──────────────────────────────┘
```

### Selection Panel
- Shows up to 40 unit portraits in a grid.
- Single unit: large portrait + HP bar + name + current action.
- Building selected: shows production queue (up to 5 icons with progress bar).
- Mixed selection: grid of portraits grouped by type.

### Command Panel (3x3 grid of buttons)
Buttons shown depend on selection:
- **Villager selected**: Build (opens building submenu), Gather, Stop, Delete
- **Military selected**: Attack Move, Stop, Patrol, Hold, Stance buttons, Delete
- **Barracks selected**: Train Militia, Train Spearman, Research buttons
- **Town Center selected**: Train Villager, Research Loom, Set Age-Up, Garrison

### Tech Tree Panel
- Opens on button press (dedicated hotkey `Y`).
- Full tree rendered as a `GraphNode`-style layout in a `ScrollContainer`.
- Researched techs highlighted. Available techs are clickable.
- Shows cost, time, and description on hover.

### Minimap
- `SubViewport` renders a top-down orthographic view of the full map.
- Terrain colors, unit dots (colored by player), and building outlines drawn.
- Fog of war applied as a darkened overlay.
- Click/drag on minimap moves camera.

---

## 13. Camera System

### `rts_camera.gd`
Attached to a `Node3D` with a `Camera3D` child angled at ~55° downward.

```gdscript
# Controls
# WASD / Arrow keys    → pan
# Mouse edge scroll    → pan (when cursor near screen edge)
# Middle mouse drag    → pan
# Scroll wheel        → zoom (change camera arm length)
# Q / E               → rotate camera (yaw)
# Home                → snap to selected unit / town center
# Numpad + Minimap click → jump to position

# Zoom limits: min_zoom = 5.0, max_zoom = 60.0
# Pan speed scales with zoom level (faster when zoomed out)
```

### Terrain Occlusion
Use `RayCast3D` on camera to detect if terrain blocks view. Fade units behind terrain using `unit_highlight.gdshader` opacity parameter.

---

## 14. Fog of War

### Architecture
- Map divided into tiles. Each tile has a visibility state per player:
  - `UNEXPLORED` (black)
  - `EXPLORED` (dark, shows terrain but no units)
  - `VISIBLE` (fully lit, shows all)

### Computation (Server-side)
```gdscript
# fog_system.gd
# Every tick:
func update_fog(player_id: int) -> void:
    # Mark all currently-visible tiles as EXPLORED (not VISIBLE)
    # Then re-compute VISIBLE from all owned units/buildings
    for entity in player_entities[player_id]:
        var tiles = get_tiles_in_radius(entity.grid_pos, entity.data.line_of_sight)
        for tile in tiles:
            fog_map[player_id][tile] = FogState.VISIBLE
```

### Client Rendering
- `fog_of_war.gdshader` applied to a full-screen quad (or terrain overlay mesh).
- Fog texture is a `ImageTexture` updated each frame from the server's fog state diff.
- UNEXPLORED = black, EXPLORED = 50% dark, VISIBLE = transparent.
- Enemy units in EXPLORED or UNEXPLORED tiles are hidden from the scene tree.

---

## 15. Technology / Research Tree

### Age System
```
Dark Age (start)
    └── Feudal Age (requires: 500 Food + 2 specific buildings)
            └── Castle Age (requires: 800 Food + 200 Gold + 2 specific buildings)
                    └── Imperial Age (requires: 1000 Food + 800 Gold)
```

Age-up is triggered from Town Center. During advancement (60–160 sec), all buildings continue functioning.

### TechData Resource
```gdscript
class_name TechData extends Resource
@export var id: String
@export var display_name: String
@export var description: String
@export var icon: Texture2D
@export var cost: Dictionary
@export var research_time: float
@export var required_age: AgeType
@export var required_building: String
@export var effects: Array[Dictionary]    # [{type: "gather_rate", resource: "wood", multiplier: 1.15}]
@export var prerequisite_techs: Array[String]
```

### Effect Application (`tech_tree_system.gd`)
When a tech is researched, iterate its `effects` array and apply to `PlayerTechState`:
```gdscript
func apply_tech_effects(player_id: int, tech: TechData) -> void:
    for effect in tech.effects:
        match effect.type:
            "gather_rate":    player_state.gather_multipliers[effect.resource] *= effect.multiplier
            "unit_hp":        player_state.unit_hp_bonus[effect.unit] += effect.amount
            "unit_attack":    player_state.unit_attack_bonus[effect.unit] += effect.amount
            "unit_speed":     player_state.unit_speed_multipliers[effect.unit] *= effect.multiplier
            "armor":          player_state.unit_armor_bonus[effect.unit][effect.armor_type] += effect.amount
            "building_hp":    player_state.building_hp_bonus[effect.building] += effect.amount
            "pop_cap":        player_state.bonus_pop_cap += effect.amount
```

### Tech List (Phase 1 scope)

**Dark Age**
- Loom (TC) — Villager +1/+2 armor, +15 HP

**Feudal Age**
- Double-Bit Axe (Lumber Camp) — Wood +15%
- Horse Collar (Mill) — Farm +15%
- Fletching (Blacksmith) — Archer +1 attack, +1 range
- Forging (Blacksmith) — Infantry/Cavalry +1 attack
- Scale Barding Armor — Cavalry armor
- Scale Mail Armor — Infantry armor
- Padded Archer Armor — Archer armor

**Castle Age** (12+ techs covering all unit lines)

**Imperial Age** (10+ techs, elite upgrades)

---

## 16. Win / Loss Conditions

### Standard Victory
- All enemy Town Centers and Castles destroyed AND all enemy units dead.
- Checked at end of each server tick.

### Wonder Victory (future stub)
- First player to complete a Wonder and survive 200 game-minutes wins.

### Regicide (future stub)
- Kill the enemy King unit.

### Loss Conditions
- No Town Center remaining AND no villagers remaining.
- OR all military units dead and no production buildings remaining (optional variant).

### Implementation (`game_manager.gd`)
```gdscript
func check_victory_conditions() -> void:
    for player_id in active_players:
        if is_player_eliminated(player_id):
            emit_signal("player_eliminated", player_id)
            active_players.erase(player_id)
    if active_players.size() == 1:
        emit_signal("game_over", active_players[0])  # winner

func is_player_eliminated(player_id: int) -> bool:
    var has_tc = entity_manager.get_buildings_of_type(player_id, "town_center").size() > 0
    var has_villagers = entity_manager.get_units_of_type(player_id, "villager").size() > 0
    return not has_tc and not has_villagers
```

---

## 17. Pathfinding

### System
- **`AStarGrid2D`** (Godot built-in) as the primary pathfinding grid (tile-based).
- Grid matches map tile grid (240x240).
- Tile weight = 1.0 for open ground, 2.0 for shallow water / slow terrain, `INF` for impassable.
- Grid updated incrementally when buildings are placed/destroyed (only affected tiles re-evaluated).

### Path Following
- Units receive a `PackedVector3Array` path.
- `MovementComponent` pops waypoints and uses `move_and_slide`-style velocity integration.
- Units use **steering separation** to avoid overlapping with adjacent units (simple boid-style repulsion within ~1.5 tile radius).

### Flocking for Groups
When >4 units are issued the same move command:
1. Compute a path for the "centroid" of the group.
2. Each unit follows an offset version of the path.
3. Stagger start times by 100ms per unit to avoid simultaneous pathfinding spikes.

### Performance
- Pathfinding runs on a **background thread** (GDScript `Thread`).
- Path requests are queued with priority (closer units first).
- Cache recent paths: if same start/end tile pair requested within 500ms, return cached result.
- Max 20 path computations per server tick.

---

## 18. Audio System

### Architecture
- `AudioManager` autoload manages pooled `AudioStreamPlayer3D` nodes.
- Every unit type has a `sound_manifest.json` entry with:
  - `select` (1-4 variants)
  - `move` (1-4 variants)
  - `attack` (1-2 variants)
  - `death` (1 variant)
  - `idle_chatter` (optional, low-volume ambient)
- Sounds randomly pick from variants to avoid repetition.
- Client-only (server never plays audio).

### Audio Buses
```
Master
├── SFX          (unit sounds, combat, gathering)
├── Music        (adaptive in-game music)
├── UI           (button clicks, alerts)
└── Ambient      (wind, birds, water)
```

### Adaptive Music (stub)
- Tracks: Exploration theme, Combat theme, Victory sting, Defeat sting.
- Transition based on a "threat level" float: nearby enemy units increases it.

---

## 19. All Scene Files (.tscn)

| Scene | Root Node | Purpose |
|-------|-----------|---------|
| `main.tscn` | Node | Entry, loads menu or server |
| `main_menu.tscn` | Control | Main menu |
| `lobby.tscn` | Control | Pre-game lobby |
| `game_world.tscn` | Node3D | Root in-game scene |
| `terrain_chunk.tscn` | MeshInstance3D | Single terrain tile chunk |
| `water_plane.tscn` | MeshInstance3D | Water surface |
| `base_unit.tscn` | CharacterBody3D | Unit base (all units inherit) |
| `villager.tscn` | CharacterBody3D | Villager |
| `militia.tscn` | CharacterBody3D | Militia |
| `archer.tscn` | CharacterBody3D | Archer |
| `knight.tscn` | CharacterBody3D | Knight |
| `mangonel.tscn` | CharacterBody3D | Mangonel |
| `health_component.tscn` | Node | HP logic |
| `attack_component.tscn` | Node | Combat logic |
| `movement_component.tscn` | Node | Navigation/movement |
| `gather_component.tscn` | Node | Resource gathering |
| `vision_component.tscn` | Node | LOS/fog |
| `base_building.tscn` | StaticBody3D | Building base |
| `town_center.tscn` | StaticBody3D | Town Center |
| `barracks.tscn` | StaticBody3D | Barracks |
| `archery_range.tscn` | StaticBody3D | Archery Range |
| `stable.tscn` | StaticBody3D | Stable |
| `blacksmith.tscn` | StaticBody3D | Blacksmith |
| `university.tscn` | StaticBody3D | University |
| `lumber_camp.tscn` | StaticBody3D | Lumber Camp |
| `mining_camp.tscn` | StaticBody3D | Mining Camp |
| `mill.tscn` | StaticBody3D | Mill |
| `farm.tscn` | StaticBody3D | Farm |
| `house.tscn` | StaticBody3D | House |
| `wall_segment.tscn` | StaticBody3D | Wall piece |
| `watch_tower.tscn` | StaticBody3D | Watch Tower |
| `siege_workshop.tscn` | StaticBody3D | Siege Workshop |
| `production_queue_component.tscn` | Node | Production queue |
| `research_component.tscn` | Node | Research queue |
| `tree.tscn` | StaticBody3D | Tree resource node |
| `gold_mine.tscn` | StaticBody3D | Gold mine |
| `stone_mine.tscn` | StaticBody3D | Stone mine |
| `berry_bush.tscn` | StaticBody3D | Berry bush |
| `arrow.tscn` | Node3D | Arrow projectile |
| `mangonel_rock.tscn` | Node3D | Siege projectile |
| `hud.tscn` | CanvasLayer | Full HUD container |
| `minimap.tscn` | SubViewportContainer | Minimap |
| `selection_panel.tscn` | Control | Unit info panel |
| `resource_bar.tscn` | Control | Top resource display |
| `command_panel.tscn` | Control | Action buttons |
| `tech_tree_panel.tscn` | Control | Tech tree popup |
| `building_placement_ghost.tscn` | Node3D | Translucent build preview |
| `rts_camera.tscn` | Node3D | Camera rig |

---

## 20. All Script Files (.gd)

### Autoloads
| Script | Responsibility |
|--------|---------------|
| `game_manager.gd` | Tick loop, entity registry, win condition |
| `event_bus.gd` | Global signal hub |
| `network_manager.gd` | ENet peer, connect/disconnect, RPC routing |
| `resource_loader_cache.gd` | Preloads and caches all Resources |
| `player_registry.gd` | Player IDs, names, civs, teams, eliminated state |
| `fog_of_war_manager.gd` | Per-player fog state, texture update |

### Systems
| Script | Responsibility |
|--------|---------------|
| `pathfinding_system.gd` | AStarGrid2D wrapper, threaded path requests |
| `combat_system.gd` | Attack resolution, projectile ticks |
| `economy_system.gd` | Resource totals, gather rate application |
| `construction_system.gd` | Foundation creation, build progress |
| `fog_system.gd` | Tile visibility computation per player |
| `tech_tree_system.gd` | Tech state, research completion, effect application |
| `population_system.gd` | Pop cap computation, enforcement |
| `terrain_generator.gd` | Procedural map generation |
| `entity_manager.gd` | All unit/building CRUD, ID assignment |

### Networking
| Script | Responsibility |
|--------|---------------|
| `game_server.gd` | Headless server init, player management |
| `server_tick.gd` | Authoritative simulation loop |
| `server_state_broadcaster.gd` | Serializes + sends snapshots |
| `client_connection.gd` | Client-side network state machine |
| `state_snapshot.gd` | Snapshot serialization with delta compression |

### Data
| Script | Responsibility |
|--------|---------------|
| `data_manager.gd` | Loads JSON → Resource instances |
| `unit_data.gd` | UnitData Resource class |
| `building_data.gd` | BuildingData Resource class |
| `tech_data.gd` | TechData Resource class |

### Units & Components
| Script | Responsibility |
|--------|---------------|
| `base_unit.gd` | Entity ID, owner, team, state machine tick |
| `villager.gd` | Villager-specific gather/build behavior |
| `militia.gd` | Militia-specific combat overrides |
| `archer.gd` | Ranged attack hooks |
| `knight.gd` | Cavalry bonus damage |
| `mangonel.gd` | Siege splash damage |
| `health_component.gd` | HP, armor, take_damage(), death signal |
| `attack_component.gd` | Attack timer, target locking |
| `movement_component.gd` | Path execution, velocity |
| `gather_component.gd` | Gather state, carry amount |
| `vision_component.gd` | Fog tile set computation |

### Buildings
| Script | Responsibility |
|--------|---------------|
| `base_building.gd` | HP, owner, placed state |
| `town_center.gd` | Age-up logic, drop-off |
| `barracks.gd` | Infantry production |
| `farm.gd` | food_remaining, auto-reseed |
| `production_queue_component.gd` | Queue management, unit spawn |
| `research_component.gd` | Tech queue, completion callback |

### UI
| Script | Responsibility |
|--------|---------------|
| `hud.gd` | Input routing, selection logic, command dispatch |
| `minimap.gd` | Viewport rendering, click-to-move |
| `selection_panel.gd` | Updates portrait grid |
| `resource_bar.gd` | Polls PlayerEconomy each frame |
| `command_panel.gd` | Dynamic button generation based on selection |
| `tech_tree_panel.gd` | Tech node layout, click research |
| `building_placement_ghost.gd` | Valid/invalid tile highlighting |
| `main_menu.gd` | Host/join flow |
| `lobby.gd` | Player list, ready state, start |

### Utils
| Script | Responsibility |
|--------|---------------|
| `math_utils.gd` | Formation positions, angle helpers |
| `grid_utils.gd` | World ↔ grid coordinate conversion |
| `pool_manager.gd` | Object pooling for projectiles/particles |
| `rts_camera.gd` | Pan, zoom, rotate, snap |

---

## 21. All Resource Files (.tres / .res)

### Unit Resources
```
resources/unit_data/
├── villager.tres
├── militia.tres
├── man_at_arms.tres
├── long_swordsman.tres
├── spearman.tres
├── pikeman.tres
├── archer.tres
├── crossbowman.tres
├── skirmisher.tres
├── elite_skirmisher.tres
├── scout_cavalry.tres
├── light_cavalry.tres
├── knight.tres
├── cavalier.tres
├── mangonel.tres
├── onager.tres
├── scorpion.tres
└── battering_ram.tres
```

### Building Resources
```
resources/building_data/
├── town_center.tres
├── house.tres
├── barracks.tres
├── archery_range.tres
├── stable.tres
├── blacksmith.tres
├── university.tres
├── lumber_camp.tres
├── mining_camp.tres
├── mill.tres
├── farm.tres
├── wall.tres
├── watch_tower.tres
└── siege_workshop.tres
```

### Tech Resources
```
resources/tech_data/
├── ages/
│   ├── feudal_age.tres
│   ├── castle_age.tres
│   └── imperial_age.tres
├── economy/
│   ├── loom.tres
│   ├── double_bit_axe.tres
│   ├── bow_saw.tres
│   ├── two_man_saw.tres
│   ├── horse_collar.tres
│   ├── heavy_plow.tres
│   ├── crop_rotation.tres
│   ├── gold_mining.tres
│   ├── gold_shaft_mining.tres
│   ├── stone_mining.tres
│   └── stone_shaft_mining.tres
├── military/
│   ├── forging.tres
│   ├── iron_casting.tres
│   ├── blast_furnace.tres
│   ├── fletching.tres
│   ├── bodkin_arrow.tres
│   ├── bracer.tres
│   ├── scale_mail_armor.tres
│   ├── chain_mail_armor.tres
│   ├── plate_mail_armor.tres
│   ├── scale_barding_armor.tres
│   ├── chain_barding_armor.tres
│   └── plate_barding_armor.tres
└── unit_upgrades/
    ├── man_at_arms.tres
    ├── long_swordsman.tres
    ├── pikeman.tres
    ├── crossbowman.tres
    └── cavalier.tres
```

### Shaders
```
resources/shaders/
├── fog_of_war.gdshader         # Full-screen fog overlay
├── unit_highlight.gdshader     # Selection glow, enemy red outline
├── building_ghost.gdshader     # Green/red placement preview
└── terrain_blend.gdshader      # 4-layer texture splatmap
```

---

## 22. Data Tables (JSON)

### `data/units.json` (excerpt)
```json
{
  "villager": {
    "id": "villager",
    "display_name": "Villager",
    "hp": 25,
    "armor_melee": 0,
    "armor_pierce": 0,
    "attack_damage": 3,
    "attack_type": "MELEE",
    "attack_range": 0.5,
    "attack_speed": 2.0,
    "movement_speed": 3.5,
    "line_of_sight": 4,
    "train_time": 25,
    "cost": {"wood": 0, "food": 50, "gold": 0, "stone": 0},
    "population_cost": 1,
    "required_age": "DARK",
    "required_building": "town_center",
    "armor_classes": ["Villager"],
    "bonus_damage": {}
  },
  "militia": { ... },
  "archer": { ... }
}
```

### `data/buildings.json` (excerpt)
```json
{
  "town_center": {
    "id": "town_center",
    "display_name": "Town Center",
    "size": [4, 4],
    "hp": 2400,
    "armor_melee": 3,
    "armor_pierce": 5,
    "cost": {"wood": 275, "food": 0, "gold": 0, "stone": 100},
    "build_time": 150,
    "population_provided": 5,
    "garrison_capacity": 15,
    "production_units": ["villager"],
    "research_techs": ["loom", "feudal_age", "castle_age", "imperial_age"],
    "required_age": "DARK",
    "attack_range": 0
  }
}
```

### `data/technologies.json` (excerpt)
```json
{
  "loom": {
    "id": "loom",
    "display_name": "Loom",
    "description": "Villagers gain +1/+2 armor and +15 HP.",
    "cost": {"wood": 0, "food": 0, "gold": 50, "stone": 0},
    "research_time": 25,
    "required_age": "DARK",
    "required_building": "town_center",
    "effects": [
      {"type": "unit_hp", "unit": "villager", "amount": 15},
      {"type": "armor", "unit": "villager", "armor_type": "melee", "amount": 1},
      {"type": "armor", "unit": "villager", "armor_type": "pierce", "amount": 2}
    ]
  }
}
```

### `data/balance.json`
```json
{
  "map_defaults": {
    "starting_wood": 200,
    "starting_food": 200,
    "starting_gold": 100,
    "starting_stone": 200,
    "starting_villagers": 3
  },
  "population": {
    "cap_per_house": 5,
    "cap_per_tc": 5,
    "absolute_max": 200
  },
  "server": {
    "tick_rate_ms": 200,
    "max_players": 8,
    "port": 7777
  }
}
```

---

## 23. Autoloads / Singletons

Register all in `Project → Project Settings → Autoload`:

| Name | Path | Notes |
|------|------|-------|
| `GameManager` | `autoloads/game_manager.gd` | Only active server-side |
| `EventBus` | `autoloads/event_bus.gd` | Both server + client |
| `NetworkManager` | `autoloads/network_manager.gd` | Both |
| `ResourceCache` | `autoloads/resource_loader_cache.gd` | Both |
| `PlayerRegistry` | `autoloads/player_registry.gd` | Both |
| `FogManager` | `autoloads/fog_of_war_manager.gd` | Both (server computes, client renders) |

### `event_bus.gd` Signals (key ones)
```gdscript
signal unit_spawned(unit_id: int, owner_id: int, unit_type: String, position: Vector3)
signal unit_died(unit_id: int, killer_id: int)
signal building_placed(building_id: int, owner_id: int, building_type: String)
signal building_destroyed(building_id: int)
signal resource_deposited(player_id: int, resource_type: int, amount: float)
signal resource_node_depleted(node_id: int)
signal tech_researched(player_id: int, tech_id: String)
signal age_advanced(player_id: int, new_age: int)
signal player_eliminated(player_id: int)
signal game_over(winner_id: int)
signal selection_changed(selected_units: Array)
signal command_issued(command: Dictionary)
```

---

## 24. Server Binary

### Dedicated Server Setup
```gdscript
# server/server_main.gd  (loaded as main scene when --headless + --server flags passed)
extends Node

func _ready() -> void:
    var port = int(OS.get_cmdline_option("--port", "7777"))
    var max_players = int(OS.get_cmdline_option("--max-players", "8"))
    NetworkManager.start_server(port, max_players)
    print("[SERVER] Started on port %d, max %d players" % [port, max_players])
```

### Launch Commands
```bash
# Start dedicated server (headless)
./rts_game.x86_64 --headless --server --port 7777

# Connect as client
./rts_game.x86_64 --connect 127.0.0.1:7777

# Docker
docker run -p 7777:7777/udp rts-server:latest
```

### Dockerfile
```dockerfile
FROM ubuntu:22.04
COPY rts_game.x86_64 /app/
COPY rts_game.pck /app/
WORKDIR /app
EXPOSE 7777/udp
CMD ["./rts_game.x86_64", "--headless", "--server", "--port", "7777"]
```

### Server Exports
In `export_presets.cfg`:
- Create a **Linux/X11** export preset named `Server`.
- Enable `Export PCK/Zip` only (no display needed).
- Add `--headless` to the export command.

---

## 25. Phased Development Roadmap

### Phase 0 — Foundation (2–3 weeks)
**Goal: Godot project compiles, basic scene loads, camera works.**
- [ ] Set up project structure and all folder paths
- [ ] Create all autoload stubs (empty scripts registered)
- [ ] Implement `rts_camera.gd` (pan, zoom, rotate)
- [ ] Procedural terrain generation (heightmap + texture splatmap)
- [ ] Tile grid system (`grid_utils.gd`)
- [ ] Basic resource node placement (trees, mines)
- [ ] `data_manager.gd` loading `units.json` and `buildings.json`

**Deliverable:** Fly over a generated map.

---

### Phase 1 — Core Entity System (3–4 weeks)
**Goal: Spawn units, select them, move them around.**
- [ ] `entity_manager.gd` — spawn/despawn, ID assignment
- [ ] `base_unit.tscn` with placeholder mesh
- [ ] `movement_component.gd` with `AStarGrid2D` pathfinding
- [ ] `health_component.gd`
- [ ] `vision_component.gd`
- [ ] Box selection in `hud.gd`
- [ ] Right-click move command
- [ ] Control groups (Ctrl+0-9)
- [ ] `base_building.tscn` with placeholder mesh
- [ ] Fog of war (server compute + client render)

**Deliverable:** Select units, right-click to move, fog of war active.

---

### Phase 2 — Economy (3–4 weeks)
**Goal: Full AoE2 resource loop working.**
- [ ] `economy_system.gd` — resource accounting
- [ ] `gather_component.gd` — gather/carry/return loop
- [ ] Villager state machine (GATHER_WALK → GATHERING → RETURNING → DEPOSITING)
- [ ] Drop-off buildings (TC, Lumber Camp, Mill, Mining Camp)
- [ ] Farm system (`farm.gd`, food_remaining, reseed)
- [ ] `production_queue_component.gd` — train villagers from TC
- [ ] `population_system.gd` — House pop cap
- [ ] `resource_bar.tscn` updating live
- [ ] `selection_panel.tscn` showing unit info

**Deliverable:** Working early-game economy loop. Villagers gather wood/food/gold/stone.

---

### Phase 3 — Combat (3–4 weeks)
**Goal: Units fight each other.**
- [ ] `attack_component.gd` — attack timer, target selection
- [ ] `combat_system.gd` — damage formula, armor classes
- [ ] Melee attack resolution
- [ ] `arrow.tscn` projectile system
- [ ] `archer.gd` ranged attacks
- [ ] Unit death + corpse fade
- [ ] Attack-move command
- [ ] Stances (aggressive, defensive, stand ground)
- [ ] `mangonel.gd` splash damage

**Deliverable:** Skirmish between two manually-spawned armies.

---

### Phase 4 — Building Construction (2–3 weeks)
**Goal: Full build + production loop.**
- [ ] `construction_system.gd` — foundations, build progress
- [ ] `building_placement_ghost.tscn` — green/red preview
- [ ] `cmd_build` RPC validated server-side
- [ ] Villager build behavior
- [ ] Train units from Barracks, Archery Range, Stable
- [ ] Gather point system
- [ ] `command_panel.gd` — dynamic buttons per selection

**Deliverable:** Full villager → build barracks → train militia loop.

---

### Phase 5 — Networking (4–5 weeks)
**Goal: Two players on same machine, then different machines.**
- [ ] `network_manager.gd` ENet server/client
- [ ] Lobby scene (`lobby.tscn`)
- [ ] `state_snapshot.gd` serialization
- [ ] Server authoritative tick (`server_tick.gd`)
- [ ] Client interpolation of unit positions
- [ ] All commands as validated RPCs
- [ ] Fog of war per-player over network
- [ ] Player elimination and victory detection
- [ ] Disconnect handling (pause game, rejoin logic)

**Deliverable:** Full 1v1 multiplayer game from lobby to victory screen.

---

### Phase 6 — Technology Tree (2–3 weeks)
**Goal: All Dark + Feudal + Castle age techs working.**
- [ ] `tech_tree_system.gd`
- [ ] Age advancement from TC
- [ ] All economy techs (lumber, mill, mining upgrades)
- [ ] All blacksmith upgrades
- [ ] Unit upgrade chain (Militia → Man-at-Arms → Long Swordsman)
- [ ] `tech_tree_panel.tscn` — full visual tech tree

**Deliverable:** Full technology progression from Dark to Imperial.

---

### Phase 7 — Polish & Balance (ongoing)
- [ ] Audio system + unit voice lines
- [ ] Particle effects (combat hits, building fire, resource gather)
- [ ] Minimap with all entity dots
- [ ] Formation movement
- [ ] Hotkey remapping
- [ ] Placeholder AI opponent (infinite resources, basic build order)
- [ ] Win/loss screens
- [ ] Map editor (stretch goal)

---

## 26. Technical Risks & Mitigations

| Risk | Severity | Mitigation |
|------|----------|-----------|
| **Pathfinding perf at 200+ units** | High | Thread pathfinding, batch requests, 20/tick limit, path caching |
| **Network state divergence** | High | Pure server-auth; clients never simulate independently |
| **Snapshot bandwidth (8 players × 200 units)** | High | Delta compression — only send changed entities; use PackedByteArray for RPC |
| **AStarGrid2D dynamic rebaking** | Medium | Only rebake affected 5x5 region around placed building |
| **GDScript perf for 200-unit tick** | Medium | Profile first. Move hot paths (combat, path-follow) to a GDExtension (C++) if needed |
| **3D unit collision with terrain** | Medium | Keep units on a flat nav mesh; use raycasts for terrain height sampling only |
| **Fog of war texture upload per frame** | Medium | Only update dirty tiles; use `Image.set_pixel()` on diff, not full redraw |
| **Farm + gather-point complexity** | Low-Med | Strict state machine; farms are just resource nodes with a special gather component |
| **Multiplayer cheat prevention** | Medium | All resource/pop checks server-side; clients only send intent |
| **Godot 4 multiplayer API instability** | Low | Pin to a specific Godot 4.x stable release; avoid 4.0.x |

---

## Quick Reference: Key Formulas

```
# Combat
final_damage = max(1, base_attack - armor[attack_type]) + sum(bonus_vs_armor_class)

# Build speed (multiple villagers)
build_rate = base_rate / (1 + 0.5 * (num_villagers - 1))

# Population cap
pop_cap = min(200, 5 * num_town_centers + 5 * num_houses + bonus_pop)

# Age-up time (constant per age, modified by future civs)
feudal_time   = 130 seconds
castle_time   = 160 seconds
imperial_time = 190 seconds

# Resource gather (per villager per second)
actual_rate = base_rate * gather_multiplier[resource] / 60.0

# Projectile arrival time
travel_time = distance(attacker, target) / projectile_speed
```

---

*Generated for: Godot 4.x · GDScript · 3D · Server-Authoritative · 1 Generic Civ · Full AoE2 Economy · Modular Architecture*
