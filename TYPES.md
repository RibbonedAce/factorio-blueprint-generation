# Types and how they fit together

The mod passes a lot of small tables between modules. This file draws them so you do not have to read every `---@class`. The declarations themselves stay the source of truth: `scripts/types.lua` for types that cross modules, and the module that owns a type for the rest (the last section lists where). The diagrams leave the `bpgen.` prefix off the names.

There are four views, from the widest to the narrowest. Start with the first.

1. **Data flow**: which module hands which type to which. Answers "where does this table come from and where does it go?"
2. **Module dependencies**: who `require`s whom.
3. **Class diagrams**, one per area: what a type is made of and how types contain or extend each other.
4. **Where each type is defined.**

A single class diagram of everything would have about 70 boxes and no readable layout, which is why the class diagrams are split by area.

How to read the class diagrams: `A *-- B` means A is made of B (it holds one or a list of them); `A o-- A` means a tree (a stage holds its supplier stages); `A --|> B` means A has all the fields of B plus its own; `A ..> B` means A is read or turned into B by some function; `A --> B` is a plain reference. Only the fields that carry meaning are listed, and the types in `types.lua` have the rest.

## 1. Data flow

```mermaid
flowchart LR
  player([player]) -->|"recipe, rate"| gui["gui.lua"]
  gui -->|"recipe, rate, force"| generator["generator.lua"]
  prototypes[("game prototypes")] -->|"recipes, machines, belt speed"| generator

  generator -->|"RecipeLookup"| chain["planner/chain.lua"]
  chain -->|"ChainStage tree"| generator
  generator -->|"TreeRequest: StageTree of StageRequest"| planner["planner.lua"]
  planner -->|"PlanTree of Plan"| generator

  generator -->|"StageLayout tree with Feed, PlantsBlock, SharedNames, InputOptions"| rows["layout/rows.lua"]
  rows -->|"StageLayout, Names"| layout["layout.lua"]
  layout -->|"Block"| rows
  rows -->|"FeedLeaf list, lane size"| feeds["layout/inputs/feeds.lua"]
  feeds -->|"FeedPlan"| rows
  rows -->|"FeedPlan, SharedNames, reach"| inputs["layout/inputs/inputs.lua"]
  inputs -->|"NewEntity list, Supply list, row where each belt ends"| rows
  rows -->|"pole groups, PoleBridge"| poles["layout/finishing/poles.lua"]
  poles -->|"wires on poles, bridge poles"| rows
  rows -->|"Entity list, Supply list"| generator
  generator -->|"Entity list, Supply list, StageLayout, Job"| finishing["generator/finishing.lua"]
  finishing -->|"Entity list, Supply list, LabelOptions"| labels["layout/finishing/labels.lua"]
  labels -->|"display panels added to the Entity list"| finishing
  finishing -->|"Entity list, LightOptions"| lights["layout/finishing/lights.lua"]
  lights -->|"lamps added to the Entity list"| finishing
  finishing -->|"panels and lamps added to the Entity list"| generator
  rows -->|"EntryStart list, EntryOptions"| corner_entries["layout/inputs/corner_entries.lua"]
  corner_entries -->|"pipes (some underground) added to the Entity list, the entries"| rows

  generator -->|"FluidRowRequest"| planner
  planner -->|"FluidRowPlan"| generator
  generator -->|"FluidRowBuild: FluidBox list, FluidRows, SharedNames"| fluid_row["layout/plants/fluid_row.lua"]
  fluid_row -->|"Entity list"| generator
  generator -->|"CrackingRequest"| planner
  planner -->|"CrackingPlan"| generator
  generator -->|"CrackingBuild"| cracking["layout/oil/cracking.lua"]
  cracking -->|"Entity list, where the fluids come in, pole groups"| generator
  cracking -->|"LeftoverBuild"| leftovers["layout/oil/leftovers.lua"]
  leftovers -->|"OutputSideRequest"| output_side["layout/output_side.lua"]
  leftovers -->|"plants, output side, unloaders added to the Entity list; pole groups"| cracking
  generator -->|"CentrifugeRequest"| planner
  planner -->|"CentrifugePlan"| generator
  generator -->|"CentrifugesBuild"| centrifuges["layout/uranium/centrifuges.lua"]
  centrifuges -->|"OutputSideRequest, with the item each output inserter is set to"| output_side
  output_side -->|"inserters, poles, winding belt added to the Entity list"| centrifuges
  centrifuges -->|"EntryStart"| corner_entries
  corner_entries -->|"the entry of the ore belt added to the Entity list"| centrifuges
  centrifuges -->|"PairsRequest, when the column has pairs that make more of the product"| kovarex["layout/uranium/kovarex.lua"]
  kovarex -->|"pairs of machines, their inserters, red and green wires and poles added to the Entity list; the poles"| centrifuges
  centrifuges -->|"Entity list, where the ore comes in"| generator
  generator -->|"FluidPlantRequest"| planner
  planner -->|"FluidPlantPlan"| generator
  generator -->|"EntryStart list"| corner_entries["layout/inputs/corner_entries.lua"]
  corner_entries -->|"pipes added to the Entity list, the entries"| generator
  generator -->|"FluidPlantBuild: two FluidRowBuild's worth of machines, inserter, belt"| fluid_plant["layout/plants/fluid_plant.lua"]
  fluid_plant -->|"OutputSideRequest"| output_side["layout/output_side.lua"]
  output_side -->|"inserters, poles, belt added to the Entity list; the column the belt ends in"| fluid_plant
  fluid_plant -->|"InputSideRequest"| input_side["layout/input_side.lua"]
  input_side -->|"underground pipes, inserters, poles added to the Entity list; the poles"| fluid_plant
  layout -->|"InputSideRequest"| input_side
  input_side -->|"underground pipes, inserters, poles added to the Entity list"| layout
  fluid_plant -->|"Entity list"| generator
  generator -->|"ItemFluidPlantsRequest"| planner
  planner -->|"ItemFluidPlantsPlan"| generator
  generator -->|"ItemFluidChainBuild: FluidPlantBuild, BeltsBlock, ItemFluidPlantsBuild, BandRequest"| item_fluid_chain["layout/plants/item_fluid_chain.lua"]
  item_fluid_chain -->|"EntryStart list, InputOptions, SharedNames"| shared_band["layout/inputs/shared_band.lua"]
  shared_band -->|"BandLeaf list as FeedLeaf"| feeds["layout/inputs/feeds.lua"]
  shared_band -->|"SharedBand: moved starts, Supply list"| item_fluid_chain
  item_fluid_chain -->|"ItemFluidChain: Entity list, entries"| generator
  generator -->|"NestedChainBuild: two BeltsBlocks, ItemFluidChainBlock, ItemFluidPlantsBuild, BandRequest"| item_fluid_chain
  item_fluid_chain -->|"NestedChain: Entity list, entries"| generator

  generator -->|"what fluid_plant, item_fluid_chain, fluid_row or centrifuges built, the fluid of each pipe, the feed of each belt, sizes"| plants_block["layout/plants/plants_block.lua"]
  plants_block -->|"PlantsBlock"| generator
  generator -->|"PlannedStage tree"| accounting["generator/accounting.lua"]
  accounting -->|"RawAmount list, StageSummary list, the Demand of each PlannedStage"| generator
  generator -->|"a machine prototype, its size"| fluid_boxes["generator/game/fluid_boxes.lua"]
  fluid_boxes -->|"FluidBox list"| generator
  generator -->|"a raw item, the belt, its Feed"| belts_blocks["generator/belts/belts_blocks.lua"]
  belts_blocks -->|"BeltsBlock"| generator

  generator -->|"RawAmount, StageSummary, belts"| messages["messages.lua"]
  messages -->|"LocalisedString, description"| generator
  generator -->|"Generated"| gui
  gui -->|"blueprint on the cursor"| player
```

The generator is the only module that reads the game's prototypes; everything to its right is pure.

## 2. Module dependencies

```mermaid
flowchart TD
  control["control.lua"] --> gui["gui.lua"]
  gui --> generator
  gui --> config
  gui --> messages
  generator --> job_reader["generator/job_reader"]
  generator --> dispatch["generator/dispatch"]
  generator --> kinds_belts["generator/kinds/belts"] & kinds_fluid_row["generator/kinds/fluid_row"] & kinds_fluid_plant["generator/kinds/fluid_plant"]
  generator --> kinds_item_fluid_chain["generator/kinds/item_fluid_chain"] & kinds_nested_chain["generator/kinds/nested_chain"]
  generator --> kinds_cracking["generator/kinds/cracking"] & kinds_centrifuges["generator/kinds/centrifuges"]
  kinds_centrifuges --> centrifuges & constants & finishing & game_data & kovarex & layout & messages & module_data & planner & kinds_fluid_plant
  centrifuges --> constants & corner_entries & entity_list & grid & kovarex & layout & output_side & poles
  kovarex --> entity_list & grid
  kinds_cracking --> config & corner_entries & cracking & finishing & game_data & grid & inputs & layout & messages & module_data & planner & poles & recipe_tree & kinds_fluid_row & kinds_fluid_plant
  cracking --> constants & entity_list & grid & layout & leftovers
  leftovers --> entity_list & grid & output_side
  stage_checks["generator/stage_checks"] --> chain & constants & game_data & input_side & layout & messages & split_belts["layout/split_belts.lua"]
  kinds_belts --> accounting & dispatch & finishing & job_reader & layout & messages & planner & recipe_tree & rows & stage_checks
  kinds_fluid_row --> config & corner_entries & finishing & fluid_row & game_data & grid & inputs & layout & messages & planner & plants_block & poles & recipe_tree
  kinds_fluid_plant --> config & constants & finishing & fluid_plant & fluid_row & game_data & layout & messages & output_side & planner & plants_block & recipe_tree & kinds_fluid_row
  kinds_item_fluid_chain --> accounting & belts_blocks & config & constants & finishing & fluid_row & game_data & inputs & item_fluid_chain & item_fluid_plants
  kinds_item_fluid_chain --> job_reader & layout & messages & planner & plants_block & recipe_tree & rows & stage_checks & kinds_belts & kinds_fluid_plant & kinds_fluid_row
  kinds_nested_chain --> accounting & constants & finishing & inputs & item_fluid_chain & job_reader & messages & planner & plants_block & recipe_tree & stage_checks
  kinds_nested_chain --> kinds_belts & kinds_fluid_plant & kinds_fluid_row & kinds_item_fluid_chain
  game_data["generator/game/game_data"] --> config
  game_data --> fluid_boxes["generator/game/fluid_boxes"]
  game_data --> inputs
  game_data --> messages
  game_data --> planner
  recipe_tree["generator/recipes/tree"] --> chain
  recipe_tree --> config
  recipe_tree --> game_data
  recipe_tree --> recipes
  generator --> pump_limit["generator/game/pump_limit"]
  pump_limit --> constants
  pump_limit --> dispatch
  pump_limit --> job_reader
  recipe_tree --> module_data["generator/game/module_data"]
  recipe_tree --> messages
  module_data --> config
  module_data --> planner
  kinds_belts --> module_data
  kinds_fluid_row --> module_data
  kinds_fluid_plant --> module_data
  kinds_item_fluid_chain --> module_data
  job_reader --> accounting
  job_reader --> config
  job_reader --> game_data
  job_reader --> messages
  job_reader --> planner
  job_reader --> recipe_tree
  accounting["generator/accounting"] --> planner
  finishing["generator/finishing"] --> inputs
  finishing --> labels
  finishing --> lights
  plants_block --> grid
  belts_blocks["generator/belts/belts_blocks"] --> entity_list
  belts_blocks --> grid
  item_fluid_chain --> item_fluid_plants
  item_fluid_chain --> fluid_plant
  item_fluid_chain --> corner_entries
  item_fluid_chain --> shared_band
  shared_band --> feeds
  shared_band --> inputs
  shared_band --> entity_list
  item_fluid_chain --> poles
  item_fluid_chain --> grid
  item_fluid_plants --> fluid_plant
  item_fluid_plants --> layout
  item_fluid_plants --> output_side
  item_fluid_plants --> input_side
  item_fluid_plants --> grid
  fluid_plant --> corner_entries
  fluid_plant --> fluid_row
  fluid_plant --> poles
  fluid_plant --> layout
  fluid_plant --> output_side
  fluid_plant --> input_side
  fluid_plant --> grid
  generator --> recipes
  gui --> recipes
  fluid_row --> layout
  fluid_row --> grid
  labels --> lights
  labels --> grid
  generator --> messages
  messages --> constants
  lights --> constants
  lights --> grid
  rows --> mixed_belts["layout/rows/mixed_belts"]
  rows --> pure_belts["layout/rows/pure_belts"]
  mixed_belts --> column_tree["layout/rows/column_tree"]
  mixed_belts --> arcs["layout/rows/arcs"]
  mixed_belts --> pipes_and_poles["layout/rows/pipes_and_poles"]
  mixed_belts --> constants
  pure_belts --> column_tree
  pure_belts --> arcs
  pure_belts --> pipes_and_poles
  pure_belts --> entity_list
  pure_belts --> feeds
  pure_belts --> inputs
  column_tree --> grid
  column_tree --> layout
  column_tree --> weave
  arcs --> entity_list
  arcs --> grid
  pipes_and_poles --> column_tree
  pipes_and_poles --> constants
  pipes_and_poles --> corner_entries
  pipes_and_poles --> entity_list
  pipes_and_poles --> grid
  pipes_and_poles --> inputs
  pipes_and_poles --> layout
  pipes_and_poles --> poles
  pipes_and_poles --> trunk_pumps["layout/rows/trunk_pumps"]
  trunk_pumps --> grid
  poles --> layout
  poles --> grid
  layout --> limits["layout/limits"]
  layout --> builder["layout/builder"]
  layout --> layout_chain["layout/chain"]
  limits --> constants
  limits --> input_side
  limits --> weave
  builder --> limits
  builder --> entity_list
  builder --> input_side
  builder --> output_side
  builder --> split_belts["layout/split_belts.lua"]
  builder --> weave
  builder_belts["layout/builder/belts"] --> builder
  builder_belts --> grid
  builder_belts --> output_side
  builder_belts --> split_belts
  builder_machines["layout/builder/machines"] --> builder
  builder_machines --> grid
  builder_machines --> input_side
  builder_machines --> output_side
  builder_machines --> split_belts
  split_belts --> constants
  split_belts --> output_side
  layout_chain --> builder
  layout_chain --> builder_belts
  layout_chain --> builder_machines
  layout_chain --> constants
  layout_chain --> split_belts
  output_side --> constants
  output_side --> grid
  input_side --> output_side
  input_side --> weave
  input_side --> grid
  weave --> weave_poles["layout/weave/poles.lua"]
  planner --> throughput["planner/throughput"]
  planner --> belt_lanes["planner/belts/belt_lanes"]
  planner --> fluid_blocks["planner/fluids/fluid_blocks"]
  planner --> item_fluid_blocks["planner/fluids/item_fluid_blocks"]
  planner --> planner_cracking["planner/fluids/cracking"]
  planner_cracking --> constants & modules & throughput & fluid_blocks & fluid_shared
  planner --> planner_centrifuges["planner/uranium/centrifuges"]
  planner_centrifuges --> constants & throughput & planner_kovarex["planner/uranium/kovarex"]
  planner_kovarex --> constants
  fluid_blocks --> fluid_shared["planner/fluids/fluid_shared"]
  item_fluid_blocks --> fluid_shared
  item_fluid_blocks --> throughput
  item_fluid_blocks --> inserter_flow
  item_fluid_blocks --> constants
  fluid_shared --> throughput
  fluid_shared --> modules
  planner --> stage_tree["planner/stage_tree"]
  planner --> chain_requests["planner/chain_requests"]
  chain_requests --> stage_tree
  inserter_flow["planner/belts/inserter_flow"] --> throughput
  belt_lanes --> throughput
  belt_lanes --> inserter_flow
  fluid_blocks --> throughput
  fluid_blocks --> inserter_flow
  stage_tree --> throughput
  stage_tree --> inserter_flow
  stage_tree --> belt_lanes
  stage_tree --> plain_stages["planner/plain_stages"]
  stage_tree --> lone_machine["planner/lone_machine"]
  lone_machine --> belt_lanes
  lone_machine --> inserter_flow
  plain_stages --> constants
  planner --> modules["planner/modules"]
  lone_machine --> modules
  stage_tree --> modules
  modules --> constants
  throughput --> constants
  inserter_flow --> constants
  belt_lanes --> constants
  fluid_blocks --> constants
  stage_tree --> constants
  feeds --> constants
  inputs --> grid
```

`chain`, `messages`, `weave_poles`, `config`, `grid` and `constants` require nothing: they work on plain tables; `feeds` needs only `constants`, and `weave` only `weave_poles`. `scripts/planner.lua` holds the planner's public functions and the other modules require only it; the modules of `scripts/planner/` do the work and need only `constants` and each other. `scripts/layout.lua` likewise holds the layout's public functions, with the work in `scripts/layout/`. In the data flow of section 1, `generator` is `scripts/generator.lua` with `scripts/generator/`; it fills the table of `generator/dispatch` with the kinds, so that a kind can ask for a part of any kind without requiring it. `types.lua` is never required; it only feeds the editor.

## 3. Class diagrams

### 3a. From the recipe to the plan (generator, chain, planner)

```mermaid
classDiagram
  direction LR

  class Production {
    machine
    fuel
  }
  class ChainStage {
    item
    raw_item
    coproducts
  }
  class StageData {
    item
    machine
    machine_speed
    slower_speeds
    modules
    machine_size
    fluid_input
    fixed_recipe
    fuel_use
    plants
    fluid_supplier
    coproducts
  }
  class StepModules {
    slots
    productivity
    speed
    efficiency
  }
  StageData *-- StepModules : modules
  class EnergySource {
    kind
  }
  class Recipe {
    name
    energy
  }
  class RecipeItem {
    name
    amount
  }

  Production *-- Recipe : recipe
  Recipe *-- RecipeItem : ingredients, fluids and products
  ChainStage --|> Production
  ChainStage o-- ChainStage : suppliers
  ChainStage ..> StageData : read_stage adds game numbers
  StageData o-- StageData : suppliers
  StageData *-- Recipe
  StageData *-- EnergySource

  class StageRequest {
    product
    machine_speed
    slower_speeds
    fuel
    wide
    block
  }
  class BlockRequest {
    max_output
    also
  }
  class BlockCoproduct {
    name
    per_product
  }
  StageRequest *-- BlockRequest : block, a part made apart
  BlockRequest *-- BlockCoproduct : also, the items it makes with its product
  class InserterLimits {
    items_per_minute
    long_items_per_minute
    fast_items_per_minute
    bulk_items_per_minute
    max_input
    max_woven_input
    most_belts
    max_output
    machine_size
  }
  class StageTree
  class TreeRequest {
    rate_per_minute
    lane_items_per_minute
    most_per_minute
    second_belts
    double_lanes
  }
  class ChainRequest
  class PlanRequest

  StageRequest *-- Recipe
  StageRequest *-- InserterLimits : inserters
  PlanRequest --|> StageRequest
  ChainRequest o-- StageRequest : stages
  StageTree *-- StageRequest : stage
  StageTree o-- StageTree : suppliers
  TreeRequest *-- StageTree : root
  StageData ..> StageRequest : stage_request

  class Plan {
    machines
    load
    output_per_minute
    lanes
    input_inserters
    input_tier
    long_inserters
    belt_inserters
    output_inserters
    output_tier
    wide
    paired
    speed_modules
  }
  class PlanInput {
    name
    per_minute
  }
  class Belts {
    a
    b
    c
  }
  class PlanTree
  class PlannedStage {
    block
    fluid_block
  }
  class PlannedBlock {
    output
    raws
    fluids
    summaries
    excess
    enriched
    build
  }
  class PairsToSeed {
    pairs
    item
    seed
    stock
  }
  class Demand {
    name
    amount
    is_fuel
    is_fluid
  }
  class Job {
    item_name
    rate_per_minute
    belt_speed
    long_inserter
    fast_inserter
    bulk_inserter
    lamp_supply_distance
  }
  class InputOptions {
    lane_items_per_minute
    underground_reach
  }

  Plan *-- PlanInput : inputs
  Plan *-- Belts : belts
  PlanTree *-- Plan
  PlanTree o-- PlanTree : suppliers
  PlannedStage *-- StageData : stage
  PlannedStage *-- Plan : plan
  PlannedStage *-- Demand : demand
  PlannedStage o-- PlannedStage : suppliers
  PlannedStage *-- PlannedBlock : block, a step made in plants
  PlannedStage *-- PlannedBlock : fluid_block, the part that makes the fluid the step takes
  PlannedBlock o-- PairsToSeed : enriched, the pairs of machines of the part that the player starts by hand
  Job *-- StageData : root
  Job *-- InputOptions : inputs, only for the new design
  TreeRequest ..> PlanTree : planner.plan_tree
  PlanTree ..> PlannedStage : planned_tree
```

### 3b. What the layout is told, and what it builds (layout, rows, generator)

```mermaid
classDiagram
  direction LR

  class StageLayout {
    machine_count
    load
    machine
    belt
    second_belt
    recipe
    plants
    fluid_supplier
    inlet_fluid
  }
  class PlantsBlock {
    entities
    pole_groups
    product
    width
    height
    starts
    sizes
  }
  class BlockProduct {
    column
    first_row
    last_row
    fluid
  }
  class Shape {
    machine_size
    input_inserters
    input_tier
    long_inserters
    input_belts
    output_inserters
    output_tier
    output_paired
    powered_from_output
    second_input_belt
    fuel_belt
    fluid_input
  }
  class RawSupplier {
    raw_item
  }
  class Feed
  class FeedItem {
    name
    amount
  }

  StageLayout *-- Shape
  StageLayout o-- StageLayout : suppliers
  StageLayout o-- RawSupplier : suppliers
  StageLayout *-- Feed : feed, only a stage fed raw items
  StageLayout *-- Feed : second_feed, only a stage built wide, what its second input belt carries
  StageLayout *-- Feed : fuel_feed, only a stage that burns fuel from the belt before it
  StageLayout *-- PlantsBlock : plants, a step made in plants such as plastic bar, the block is its column and its product leaves by a belt
  StageLayout *-- PlantsBlock : fluid_supplier, the block that makes the fluid the step takes, such as petroleum gas, and its product leaves by a pipe
  RawSupplier *-- Feed
  Feed *-- FeedItem : items

  class SharedNames {
    belt
    inserter
    pole
    pole_supply_distance
    pole_wire_distance
    long_inserter
    fast_inserter
    bulk_inserter
    lamp
    panel
    pipe
    pipe_to_ground
    pipeline_tiles
    splitter
    underground
  }
  class Names {
    machine
    recipe
  }
  Names --|> SharedNames

  class Block {
    product_column
    height
    long_rows
    trunk_rows
  }
  class FuelFeed {
    belt_column
    row
    woven
  }
  class RawBelt {
    column
    row
  }
  class NewEntity {
    name
    direction
    recipe
    type
    mirror
  }
  class Entity {
    entity_number
  }
  class Position {
    x
    y
  }
  class Tile {
    x
    y
  }
  class Generated {
    description
    message
  }

  Entity --|> NewEntity
  NewEntity *-- Position
  Entity ..> Tile : grid.top_left_tile
  Block *-- Entity : entities and poles
  Block *-- RawBelt : raw_belts
  Block *-- FuelFeed : fuel_feeds
  FuelFeed --> StageLayout : stage
  RawBelt --> StageLayout : stage
  RawBelt --> RawSupplier : stage
  Generated *-- Entity : entities
  StageLayout ..> Block : layout.chain_block

  class Builder
  class Geometry {
    size
    input_belt_column
    machine_column
    output_belt_column
    output_winds
    has_pole_rows
  }
  class Place {
    origin
    first_row
    feeds_next
  }
  class Poles
  class SharedBelt {
    end_row
    direction
  }

  Builder *-- Geometry
  Builder *-- Names
  Builder *-- Poles
  Builder *-- SharedBelt
  Builder *-- Entity : entities
  Poles o-- Entity : input and output
  Place ..> Geometry : geometry_of
  Shape ..> Geometry : geometry_of
```

`Builder`, `Geometry`, `Place`, `Poles` and `SharedBelt` live inside `layout/builder.lua`: one `Builder` lays out one column, and the rows (`layout/rows.lua`) call it once per column.

### 3c. The columns, and the belts that come in (rows, feeds, inputs, poles)

```mermaid
classDiagram
  direction LR

  class Column {
    kind
    belt
    starts
    sizes
    plants_leaves
    supplier_column
    index
    x0
    x_source
    top
    bottom
    drop_x
    wide_input
    woven
    belts_used
    has_belt_b
    x_b
    x_c
  }
  class Arc {
    head
    gadget
    rows
    row
  }
  class RawRun {
    x
    row
  }
  class Trunk {
    x
    pipe_first
    first
    last
    pumps
  }

  Column o-- Column : children
  Column --> Column : supplier_column, the block that makes the fluid a final column takes, right west of its pipes, with no arc
  Column o-- FeedLeaf : plants_leaves, the belts of raw items of a block made apart
  Column --> Column : parent
  Column *-- Arc : arc
  Column --> Block : block
  Column o-- StageLayout : stages
  Column o-- FeedLeaf : fuel_leaves
  Column --> FeedLeaf : second_leaf, a chain built wide
  Column --> Feed : feed, a chain or a raw column
  RawRun --> Column

  class FeedLeaf {
    index
    drop_x
    second_of
  }
  class Trunk {
    items
    mixed
    demand
    first
    last
    number
    row
    east
  }
  class Feeder {
    role
    flow
    row
  }
  class PureBelt {
    item
    bus
    column
    entry
    last
  }
  class FeedPlan

  FeedLeaf <|.. Column : a leaf column plays this role
  FeedLeaf *-- Feed
  FeedLeaf --> Column : owner, for the fuel of a stage in a chain
  FeedLeaf --> FuelFeed : fuel
  Trunk o-- FeedLeaf : leaves
  Feeder --> Trunk
  PureBelt o-- Feeder : feeders
  FeedPlan *-- Trunk : trunks
  FeedPlan *-- PureBelt : belts and buses

  class Band
  class Supply {
    x
    y
    item
  }

  Band ..> FeedPlan : inputs.lay
  Band o-- NewEntity : entities
  Band o-- Supply : supplies

  class PolePair {
    distance
  }
  class PoleBridge {
    taken
    pole
    wire_distance
  }

  PolePair --> Entity : from and to
  PoleBridge o-- Entity : entities
```

The order of the work in `rows.build_pure` is: columns are made (`Column`), the leaves are handed to `feeds.plan` (`FeedPlan`), the columns are placed after the band, `inputs.lay` draws the band (`Band`) and says where each leaf's belt ends, the columns get their rows from that, and `poles.join` wires the poles with a `PoleBridge` for the gaps.

### 3d. A row of machines that make a fluid, plants that make an item from it, a chain of them, and cracked oil (generator, planner, fluid_row, fluid_plant, item_fluid_plants, item_fluid_chain, cracking)

A fluid that is made from a fluid (petroleum gas from crude oil in the oil refinery) has no belts and no inserters: the generator reads where the pipes of the machine connect from the game (`FluidBox`), the planner says how many machines the rate needs, and `fluid_row` draws the row. A fluid that the other products of a recipe are cracked into (the petroleum gas of advanced oil processing) is a column of the machines of that recipe and a column for each recipe that cracks one of its products: `planner.plan_cracking` says how many machines each column takes, and `cracking` draws them. Light and heavy oil also have plants of a leftover, which turn what is left after the cracking into an item (solid fuel): `leftovers` draws them with their output side and the chests that take the item. The box of the source's fluid that the blueprint makes picks the layout (`cracking.LAYOUTS`). A recipe that takes one of those fluids (lubricant, `config.cracked_fluids`) adds its plants to that layout as its consumer, at the east end. As the part that makes the fluid of a step on belts (a barrel of an oil, `config.oil_fluids`), the layout sends its fluid out by a pipe at its east end and is a `PlantsBlock`.

```mermaid
classDiagram
  direction LR

  class FluidBox {
    production_type
    tiles
  }
  class FluidRows {
    inputs
    outputs
  }
  class FluidRowRequest {
    product
    machine_speed
    rate_per_minute
    machines_that_fit
  }
  class FluidRowPlan {
    machines
    output_per_minute
    per_machine
    speed_modules
  }
  class FluidRowBuild {
    machine
    recipe
    size
    count
    pipe
    pole
  }

  class CrackingStep {
    recipe
    machine_speed
    slower_speeds
    machines_that_fit
    crafts_fed
  }
  class CrackingRequest {
    product
    rate_per_minute
    belt_items_per_minute
  }
  class SteamRequest {
    fluid
    water
    fuel
    per_minute
    fuel_per_unit
  }
  class CrackingColumn {
    machines
    speed_modules
  }
  class CrackingPlan {
    output_per_minute
    taken
  }
  class BoilersPlan {
    machines
    steam_per_minute
  }
  class CrackingMachines {
    machine
    recipe
    count
    modules
  }
  class CrackingBuild {
    product_box
    beside_rows
    pipe
    pipe_to_ground
    pole
    pole_wire_distance
  }
  class LiquefactionBuild {
    boilers
    fuel_inserter
    coal_inserter
    belt
    splitter
    underground
  }
  class BoilerData {
    machine
    fluid
    water
    fuel
    per_minute
    fuel_per_unit
    fits
  }
  class LeftoverRequest {
    product
    output_inserters_max
    inserter_items_per_minute
    lane_items_per_minute
    unload_items_per_minute
  }
  class LeftoverPlan {
    output_inserters
    output_tier
    output_winds
    per_minute
    unloaders
  }
  class LeftoverBuild {
    belt
    inserter
    inserters
    winds
    unloaders
    unloader
    chest
  }

  class InserterRates {
    plain
    fast
    bulk
  }
  class CentrifugeRequest {
    recipe
    product
    machine_speed
    rate_per_minute
    other_taken_per_product
    lane_items_per_minute
    unload_items_per_minute
    enrichment
  }
  class EnrichmentRequest {
    recipe
    machine_speed
  }
  class PairRates {
    gain
    eaten
    batch
    stock
    seed
    limit
    tier
    link_tier
  }
  class CentrifugePlan {
    machines
    output_per_minute
    other_per_minute
    ore_per_minute
    input_tier
    filter_tier
    unloaders
    pairs
    pair_tier
    link_tier
    stock
    seed
    limit
  }
  class CentrifugesBuild {
    machine
    recipe
    count
    product
    other
    modules
    input_inserter
    filter_inserter
    unloader
    unloaders
    chest
    product_only
    enrichment
  }
  class PairsBuild {
    count
    recipe
    modules
    inserter
    link_inserter
    stock
    limit
  }
  class PairsRequest {
    count
    first_row
    machine
    recipe
    modules
    inserter
    link_inserter
    product
    other
    stock
    limit
    columns
    pole
    pole_reach
    pole_wire_distance
  }

  class FluidPlantRequest {
    product
    machine_speed
    maker_speed
    maker_fluid
    maker_most
    rate_per_minute
    makers_that_fit
    plants_that_fit
    lane_items_per_minute
    inserter_items_per_minute
    input_inserter_items_per_minute
    item_belt_items_per_minute
  }
  class FluidPlantPlan {
    plants
    makers
    output_per_minute
    fluid_per_minute
    source_per_minute
    supplied
    items
    speed_modules
    maker_speed_modules
    input_tier
    output_tier
  }
  class MakerSupply {
    output
  }
  class FluidPlantBuild {
    inserter
    belt
    pipe_to_ground
    underground_reach
    item_input
  }

  class ItemFluidPlantsRequest {
    product
    machine_speed
    rate_per_minute
    inserter_rotation_speed
    inserter_stack_size
    belt_speed
    plants_that_fit
  }
  class ItemFluidPlantsPlan {
    plants
    crafts_each
    per_plant
    output_per_minute
    items
    fluids
    speed_modules
    input_tier
    output_tier
  }
  class ItemFluidPlantsBuild {
    inserter
    belt
    pipe
    pipe_to_ground
    pole
    underground_reach
  }
  class ItemFluidPlantsBlock {
    columns
    groups
    last_row
    output_exit_row
  }
  class BeltsBlock {
    entities
    poles
    product
    raw
  }
  class ItemFluidChainBuild {
    shared_fluid
    band
    size_of
  }
  class BandRequest {
    names
    options
  }
  class BandLeaf {
    start
  }
  class SharedBand {
    starts
    supplies
    dx
    dy
  }
  class ItemFluidChain {
    entities
    inlets
    places
  }

  ItemFluidPlantsRequest *-- Recipe : recipe
  ItemFluidPlantsRequest ..> ItemFluidPlantsPlan : planner.plan_item_fluid_plants
  ItemFluidPlantsBuild ..> ItemFluidPlantsBlock : item_fluid_plants.build
  ItemFluidChainBuild *-- FluidPlantBuild : plants_part
  ItemFluidChainBuild *-- BeltsBlock : belts_part
  ItemFluidChainBuild *-- ItemFluidPlantsBuild : final_plants
  ItemFluidChainBuild *-- BandRequest : band
  BandRequest *-- InputOptions : options
  BandRequest *-- SharedNames : names
  BandLeaf --|> FeedLeaf
  BandLeaf *-- EntryStart : start
  EntryStart *-- Feed : feed
  SharedBand *-- EntryStart : starts
  SharedBand *-- Supply : supplies
  ItemFluidChainBuild ..> ItemFluidChain : item_fluid_chain.build
  class NestedChainBlock {
    entities
    starts
    groups
    places
    final
  }
  NestedChainBlock *-- ItemFluidPlantsBlock : final
  PlantsBlock o-- EntryStart : starts
  ItemFluidChainBlock ..> PlantsBlock : plants_block.of_chain
  NestedChainBlock ..> PlantsBlock : plants_block.of_nested
  FluidRowBuild ..> PlantsBlock : plants_block.of_fluid_row, once turned
  FluidRowRequest *-- Recipe : recipe
  FluidPlantRequest *-- Recipe : recipe and maker_recipe
  FluidPlantRequest ..> FluidPlantPlan : planner.plan_fluid_plant
  FluidPlantRequest ..> MakerSupply : maker_supply, for a maker that is a block
  MakerSupply *-- PlannedBlock : block
  FluidPlantPlan o-- PlannedBlock : maker_block
  FluidPlantBuild *-- FluidRowBuild : makers
  FluidPlantBuild o-- PlantsBlock : maker_block
  FluidPlantBuild ..> Entity : fluid_plant.build
  FluidRowRequest ..> FluidRowPlan : planner.plan_fluid_row
  FluidBox ..> FluidRows : fluid_row.rows_of
  FluidRowBuild o-- FluidBox : boxes
  FluidRowBuild *-- FluidRows : rows
  FluidRowBuild ..> Entity : fluid_row.build
  CrackingRequest *-- CrackingStep : source and steps
  CrackingStep *-- Recipe : recipe
  CrackingRequest ..> CrackingPlan : planner.plan_cracking
  CrackingPlan *-- CrackingColumn : source and steps
  CrackingBuild *-- CrackingMachines : source and steps
  CrackingBuild ..> Entity : cracking.build
  CrackingBuild ..> BlockProduct : cracking.build, with outlet
  PlantsBlock *-- BlockProduct : product
  LeftoverRequest --|> CrackingStep
  CrackingRequest o-- LeftoverRequest : leftover
  LeftoverPlan --|> CrackingColumn
  CrackingPlan o-- LeftoverPlan : leftover
  LeftoverBuild --|> CrackingMachines
  CrackingBuild o-- LeftoverBuild : leftover
  CrackingBuild o-- CrackingMachines : consumer
  CrackingRequest o-- SteamRequest : steam, of coal liquefaction
  CrackingPlan o-- BoilersPlan : boilers
  CrackingBuild o-- LiquefactionBuild : liquefaction
  SteamRequest ..> BoilersPlan : planner.plan_cracking
  BoilerData ..> SteamRequest : the kind of cracking reads its numbers
  CentrifugeRequest *-- Recipe : recipe
  CentrifugeRequest *-- InserterRates : inserters and filtering
  CentrifugeRequest ..> CentrifugePlan : planner.plan_centrifuges
  CentrifugeRequest o-- EnrichmentRequest : enrichment
  EnrichmentRequest ..> PairRates : planner/kovarex.rates_of
  CentrifugesBuild ..> Entity : centrifuges.build
  CentrifugesBuild ..> PlantsBlock : plants_block.of_centrifuges, once built as a block
  CentrifugesBuild o-- PairsBuild : enrichment
  PairsBuild ..> PairsRequest : the request of kovarex.add, made by centrifuges.build_block
  PairsRequest ..> Entity : kovarex.add
```

## 4. Where each type is defined

| Where | Types |
|---|---|
| `scripts/types.lua` (cross module) | SharedNames, Names, MachineChoice, BeltTier, ProductChoice, Production, ChainStage, RecipeItem, Recipe, InserterLimits, StageRequest, BlockRequest, BlockCoproduct, ChainRequest, StageTree, TreeRequest, PlanTree, PlanRequest, PlanInput, Belts, Plan, Position, Tile, Wire, Shape, StageLayout, RawSupplier, Feed, FeedItem, BlockOptions, Block, FuelFeed, RawBelt, WeaveTile, WeavePlan, RawAmount, StageSummary, NewEntity, InsertPlan, Entity, InputOptions, LightOptions, LabelOptions, Supply, PoleBridge, FeedLeaf, Trunk, Feeder, PureBelt, FeedPlan, MachineColumn, BeltTile, WindingRequest, OutputSideRequest, InputSideRequest, FluidBox, FluidRows, FluidRowRequest, FluidRowPlan, FluidRowBuild, FluidPlantRequest, FluidPlantPlan, FluidPlantBuild, InserterRates, CentrifugeRequest, EnrichmentRequest, PairRates, CentrifugePlan, CrackingStep, SteamRequest, CrackingRequest, LeftoverRequest, CrackingColumn, LeftoverPlan, BoilersPlan, CrackingPlan, CrackingMachines, LeftoverBuild, LiquefactionBuild, CrackingBuild, MakerSupply, BlockProduct, ItemFluidPlantsRequest, HandInserter, ItemFluidPlantsPlan, ItemFluidPlantsBuild, ItemFluidPlantsBlock, BeltsBlock, BandRequest, ItemFluidChainBuild, ItemFluidChainPlaces, ItemFluidChainBlock, ItemFluidChain, NestedChainBuild, NestedChainPlaces, NestedChainBlock, NestedChain, PlantsBlock, Generated; the aliases ChainReason, RecipeLookup, PlanReason |
| `scripts/core/config.lua` | Config, CrackingRecipes |
| `scripts/generator/dispatch.lua` | Kind, PairsToSeed, PlannedBlock |
| `scripts/generator/kinds/belts.lua` | PlannedStage |
| `scripts/generator/kinds/item_fluid_chain.lua` | ChainLimit, ItemFluidChainPlans |
| `scripts/generator/kinds/nested_chain.lua` | NestedChainPlans, NestedPart |
| `scripts/generator/game/game_data.lua` | EnergySource, InserterData |
| `scripts/generator/game/steam_data.lua` | BoilerData |
| `scripts/generator/game/fluid_boxes.lua` | MachineTiles |
| `scripts/generator/game/module_data.lua` | Module, AvailableModules |
| `scripts/planner/modules.lua` | StepModules, FilledModules |
| `scripts/generator/recipes/tree.lua` | Candidate, StageData |
| `scripts/generator/job_reader.lua` | Job |
| `scripts/generator/arrangements.lua` | Arrangement, ChainParts, NestedParts, MadeFluid |
| `scripts/generator/accounting.lua` | Demand, DemandTotals |
| `scripts/planner/belts/inserter_flow.lua` | InputInserters, MachineRates |
| `scripts/planner/stage_tree.lua` | StageContext, Sizes |
| `scripts/planner/belts/double_lanes.lua` | DoubledLanes |
| `scripts/planner/plain_stages.lua` | PlainTools |
| `scripts/planner/fluids/cracking.lua` | CrackingFlows |
| `scripts/layout/uranium/centrifuges.lua` | CentrifugesBuild, PairsBuild, ColumnTail |
| `scripts/layout/uranium/kovarex.lua` | PairsColumns, PairsRequest |
| `scripts/layout/oil/cracking.lua` | CrackingShape |
| `scripts/layout/oil/liquefaction.lua` | LiquefactionFrame |
| `scripts/layout/oil/cracking/pipes.lua` | CrackingDraw |
| `scripts/layout/oil/leftovers.lua` | LeftoverPlace |
| `scripts/planner/chain.lua` | MadeIngredient |
| `scripts/layout/builder.lua` | Geometry, Place, Poles, SharedBelt, Builder |
| `scripts/layout/rows/column_tree.lua` | Column |
| `scripts/layout/rows/arcs.lua` | Arc |
| `scripts/layout/rows/mixed_belts.lua` | RawRun |
| `scripts/layout/rows/pipes_and_poles.lua` | Trunk |
| `scripts/layout/inputs/inputs.lua` | Band |
| `scripts/layout/finishing/poles.lua` | PolePair |
| `scripts/layout/output_side.lua` | WindingTiles |
| `scripts/layout/split_belts.lua` | SplitPair |
| `scripts/layout/inputs/corner_entries.lua` | EntryStart, EntryOptions, Entry |
| `scripts/layout/rows/pipe_spread.lua` | PipeTile |
| `scripts/layout/inputs/shared_band.lua` | BandLeaf, SharedBand |
