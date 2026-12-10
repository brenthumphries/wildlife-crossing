# Wildlife Crossing — game/ Scoped Instructions

> Extends `../CLAUDE.md`. Never contradicts it. Read the root file first.

## What lives here

Everything Godot touches: the project file, all scenes, scripts, assets, data
files, and tests. When working in this directory, treat it as the Godot project
root.

---

## Directory layout

```
game/
├── project.godot          # Godot project settings
├── assets/
│   ├── audio/             # .ogg, .wav — music and SFX
│   ├── fonts/             # .ttf, .otf, bitmap fonts
│   ├── sprites/           # Individual sprite sheets per entity/character
│   └── tilesets/          # Tileset images and .tres resource files
├── data/                  # Static game data as .json (species, biomes, etc.)
├── scenes/
│   ├── ui/                # HUD, menus, overlays — PascalCase.tscn
│   └── world/             # World tiles, entities, habitat zones — PascalCase.tscn
├── scripts/
│   ├── minigames/         # Pure-logic minigame models (no rendering, no autoloads); their overlays live in ui/
│   ├── systems/           # Core simulation systems (one .gd per system)
│   └── ui/                # UI controllers and screen managers
└── tests/                 # GUT test files — <system_name>_test.gd
```

---

## GDScript conventions (extends root)

- Every `.gd` file opens with a `## one-line description` docstring.
- `class_name` declaration on the second line for any reusable class.
- Signal declarations come before `@export` variables, which come before
  regular variables.
- Use `@export` for designer-tunable values; never hardcode them inline.
- Prefer `await` over callbacks for sequenced async logic.
- No `print()` statements in committed code — use a `Debug` autoload with
  configurable verbosity levels instead.

### Signal naming

Signals are named in past tense: `habitat_created`, `animal_spawned`,
`season_changed`. Handlers are named `_on_<emitter>_<signal>`.

### Autoloads (singletons)

Declare in `project.godot`. Keep the list minimal — add a new autoload only
when a system truly needs global access.

| Autoload name     | Purpose                                      |
|-------------------|----------------------------------------------|
| `GameState`       | Current save state, active biome, time       |
| `EventBus`        | Global signal relay for cross-system events  |
| `Debug`           | Configurable logging (verbose, info, warn)   |
| `SpeciesRegistry` | Loaded species data from `data/`             |

---

## Scene conventions

- One root node per scene; use descriptive node names in PascalCase.
- Scenes own their own child nodes — don't reach up the tree with `get_parent()`.
- Connect signals in `_ready()`, not in the editor, so the connection is
  always visible in code.
- UI scenes inherit from a `BaseScreen` scene where possible.
- The world is drawn in 3D ([ADR 0023](../docs/adr/0023-3d-presentation-layer.md)); the
  UI is 2D `Control` nodes on `CanvasLayer`s. World entities are not per-entity 2D
  scenes: `WorldRenderer3D` draws terrain as `MultiMeshInstance3D`s of Blender-made glTF
  models and animals as camera-facing billboard sprites (`AgentBillboards`, one
  `MultiMesh` per species). **Simulated animals have no physics bodies** — movement is
  tick-based A* with render interpolation ([ADR 0015](../docs/adr/0015-ecosystem-overpass-fallback-animal-scene.md)).
  The 2D `scenes/world/Animal.tscn` that ADR 0015 describes is no longer used.

---

## Systems

These are the core simulation systems planned or in progress. Each lives in
`scripts/systems/` as a single `.gd` file and gets a matching test in `tests/`.

| System file              | Responsibility                                      |
|--------------------------|-----------------------------------------------------|
| `habitat_manager.gd`     | Zone placement, habitat type assignment, adjacency  |
| `species_manager.gd`     | Animal spawning, needs satisfaction, population     |
| `season_manager.gd`      | Season cycle, weather, environmental modifiers      |
| `infrastructure_manager.gd` | Roads, corridors, crossings, connectivity graph  |
| `save_manager.gd`        | Serialise/deserialise `GameState` to disk           |
| `connectivity_graph.gd`  | Patch-adjacency graph; cached connectivity for overlay, habitat quality, and trust metrics |
| `population_model.gd`    | Per-patch counts, trend, viability, and recovery events (monthly step) |
| `economy_manager.gd`     | Budget, spends, monthly donation income, fundraising trickle |
| `information_manager.gd` | Information purchases and permanent reveal state    |
| `permissions_manager.gd` | Per-entity trust scores, relationship stages, sub-area unlocks |
| `time_controller.gd`     | Time speed (pause/1×/2×/4×) and simulation-tick scaling |
| `milestone_tracker.gd`   | Corridor milestones and the Continental Connection capstone |
| `narrative_manager.gd`   | Unlock beats, land acknowledgment, entity/community content |

Add a row here whenever a new system is created. The full script map (including
non-system scripts like `world_data.gd`, `hex_grid.gd`, and `pathfinding.gd`) is
in `docs/architecture.md` §1.

> A food-web / resource-flow / biodiversity-score system (`ecosystem_manager`) is
> **deferred post-v1** — out of P0/P1/P2 scope and not in the architecture; v1
> viability is handled by `population_model` + `habitat_manager`
> ([ADR 0015](../docs/adr/0015-ecosystem-overpass-fallback-animal-scene.md)).

---

## Data files (`data/`)

Static reference data is stored as JSON and loaded by autoloads at startup.
Schema changes require updating the loader in `SpeciesRegistry` (or the
relevant manager) and bumping the data version key in the file.

The normative schema for every file below is `docs/data-schemas.md`.

| File                       | Contents                                            |
|----------------------------|-----------------------------------------------------|
| `tiles.json`               | Tile registry: terrain id, biome, danger flags, suitability |
| `species_stats.json`       | Per-species needs, range, behaviour flags (single array) |
| `biome_groups.json`        | Canonical biomes + compatible-biome groups + terrain aliases |
| `sub_areas.json`           | The 12 sub-areas: metadata, tile counts, controlling entity |
| `entities.json`            | The nine governing entities and their trust metrics |
| `segments.json`            | Dangerous-tile segments within sub-areas            |
| `infrastructure.json`      | Crossing types, costs, connectivity bonuses         |
| `milestones.json`          | Corridor milestones and the capstone                |
| `hints.json`               | First-time hint text, one per game event (HintCoach) |
| `world/<sub_area>.json`    | Per-coordinate tile-id grid + origin (the authored map) |

> `biome_definitions.json` was retired by
> [ADR 0007](../docs/adr/0007-patch-derivation-biome-compatibility.md) in favour of
> `biome_groups.json`; biome data is a string field on tiles plus the group table,
> not a separate definitions file.

---

## Testing

- Framework: **GUT** (Godot Unit Testing). Install as a plugin via the Asset
  Library or by placing the `addons/gut/` folder in `game/`.
- Test files live in `game/tests/` and are named `<system>_test.gd`.
- Every new system file needs at least one corresponding test file before it is
  considered "done".
- Tests must not depend on scene tree or autoloads where possible — test logic
  in isolation by instantiating classes directly.
- Run all tests via the GUT panel in the Godot editor, or via `gut_cmdln.gd`
  in CI.
- Setup, run commands, the `.gutconfig.json` discovery fix, and common pitfalls
  are documented in [`docs/testing-setup.md`](../docs/testing-setup.md).

### Test file template

```gdscript
## Tests for <SystemName>.
extends GutTest

var _subject: SystemName

func before_each() -> void:
    _subject = SystemName.new()

func after_each() -> void:
    _subject.free()

func test_example() -> void:
    assert_eq(_subject.some_value, expected_value)
```

---

## Asset pipeline

- **3D models**: built in Blender **by script**, never by hand, then exported as
  glTF (`.glb`) to `assets/models/`. The generating scripts and `.blend` files live
  in `assets/source/blender/` (which holds a `.gdignore`; a `.blend` the importer
  can see aborts the import scan). `python3 tools/blender_export.py` rebuilds every
  model and `--check` proves the output is unchanged. Rules (palette, hex geometry,
  triangle budgets, vertex colour) are in `art-direction` §11. Do not commit
  binaries you didn't generate yourself.
- **Sprites**: the eight species are billboard sprite sheets rendered from Blender
  models by `python3 tools/species_sprites.py` (64 px cells, 8 directions; see
  `art-direction` §5). UI art and portraits are PNGs.
- **Hex geometry**: pointy-top, **2.0 world units flat-to-flat** (about 1 km),
  origin at the centre of the top surface, 0.25 units per `elevation` step
  ([ADR 0023](../docs/adr/0023-3d-presentation-layer.md) decision 5). The old 32×32 px
  tile box and Aseprite `_src/` rule described the 2D view and no longer apply.
- **Audio**: all music as `.ogg` (looping), SFX as `.wav`. Keep file sizes
  small — compress in the Godot import settings.

---

## What to do when uncertain

- If a new system would create a new autoload, discuss it first.
- If a scene structure diverges from the conventions above, flag it.
- If a data schema change would break existing save files, design a migration
  path before touching the schema.
