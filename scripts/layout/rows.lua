-- scripts/layout/rows.lua
-- Recipes with several made ingredients, laid out as a row of columns. Pure, like
-- scripts/layout.lua, which builds the columns of a chain; this module puts them side by side.
--
-- The point of the layout is that the recipe and the rate stretch the blueprint in different
-- directions: the recipe fixes the width (one column per step of the recipe tree), and the rate
-- only makes the columns taller (more machines in a column, never another column).
--
-- Every step is a column, built by `layout.chain_block` (a chain of stages fed raw items, or the
-- column of machines that eats what other columns make, the "final" column). The columns stand
-- left to right in the order of a walk of the recipe tree that visits the columns that make the
-- ingredients of a step before the step itself, the ingredients of belt a before those of belt b and
-- those of belt c.
-- Above them run the belts of raw items, one row each, from the west edge; the belt of the column
-- furthest east has the top row, so no belt crosses another. A product leaves its column at the
-- bottom, runs east along a row of its own (an "arc") and goes up into belt a, b or c of the
-- column that eats it, which run NORTH here. An arc runs under the columns it passes and deeper
-- than the arcs it would cross, which are the arcs of the columns east of its own. The circuit
-- (ii and cc are furnaces for iron and copper plates, O the cable assemblers, E the circuit
-- assemblers, } an inserter, + a pole, ^ v > belts), x from -1:
--
--      10123456789012345678901234
--   0 |>>>>>>>v...........^}EEE}v|     <- the belt of raw items for the copper furnaces, the top row
--   1 |>v.....v}cc}^}OOO}v^}EEE+v|     <- the one for the iron furnaces (the column furthest west)
--   2 |.v}ii}vv+cc+^+OOO}v^+EEE.v|
--   3 |.v+ii+vv}cc}^.OOO+v^}EEE}v|     <- belt a (column 18) runs north along the circuit assemblers
--   4 |.v}ii}vv.cc.^.....v^}EEE.v|
--   5 |...ii.vv}cc}^.....v^.EEE.v|
--   6 |......v.+cc+......>^......|     <- the cables turn east here and join belt a from the west
--   7 |......v>>>>>>>>>>>>^......|     <- the iron plates run along this row (the arc)
--   8 |......>>^.................|     <- and go through the lane gadget in rows 7 and 8
--
-- Two products on one belt need a lane each. The second joins from the west: a belt that feeds
-- the side of another puts everything on its near lane, the west one. The first would curve into
-- the belt and keep both lanes, so it goes through the lane gadget: its belt goes one row past
-- its arc, east for two tiles and north into the side of the arc, which has a stub belt behind it
-- so that it stays straight. The side-load puts everything on the south lane, and the turn of the
-- arc into belt a (east to north) makes that the east lane.
--
-- A column starts in the row under the belts of raw items that pass over it, and an arc may run
-- in the free space under a column shorter than the ones it passes. A final column starts one row
-- lower than that: its belts run north, and the end of a belt that points into the side of
-- another belt feeds it, which would put its ingredients on the belt of raw items above it.
--
-- A final column that eats more than two ingredients takes from two or three belts, woven so that every machine's plain
-- inserters take from all of them (scripts/layout/weave.lua): belt a is the inner column, next to the inserters, belt b comes up two
-- columns west of it and belt c four (the column between is the taps, with the poles). Each belt comes up from the arc of its
-- first product to the tile under the first tile of the weave, which the block says (`bpgen.Block.trunk_rows`).
-- Where the blueprint cannot weave belts (the splitters and underground belts are not researched), it takes from two belts at
-- the most: belt b comes up in the column west of belt a, and the long-handed inserters of the column reach it over belt a. It
-- comes up to the first of them (`bpgen.Block.long_rows`).
--
-- A final column that takes a fluid (concrete eats water) has two columns for its pipes west of everything else of it: the
-- trunk of pipes (a pipe takes it on to a pump in the corner where the belts come in, where the player brings the fluid; one
-- pump for all the columns that take a fluid, with an underground pipe under the belts that run over a column) and
-- the column where the underground pipes that go under the belts to the machines start (see scripts/layout.lua). Its machines take one inserter from the belt or, for
-- more than two items, one from each of two woven belts, with belt b in the column beside the inner one.
--
-- A final column that takes a fluid that machines make (the petroleum gas of a barrel, from refineries) has the block that makes it as the column right
-- west of its pipes, with no arc, and there is no pump to bring the fluid (a block that makes a fluid is a column of its own: see
-- `bpgen.Column.supplier_column`). Where the pipe the fluid leaves by is the last column of the block, the underground pipes of the final column draw
-- straight from it, and it has no trunk of pipes: the pipe goes on down beside them, with pumps facing down where the run of pipes would be longer
-- than a pipeline may be (see rows/trunk_pumps.lua). Past a pole of the block east of its pipe (the chain of the
-- sulfuric acid), the pipe is joined to the trunk of the final column along a row both reach (see rows/pipes_and_poles.lua).
--
-- A raw item that goes with a made one (wood next to cables) has no machines: its column is two
-- wide, the belt and a spare column for the gadget of the arc before it, and its belt is the arc.
-- See .agents/row-layout-plan.md for the reasons and the measurements.
--
-- Two ways to bring in the raw items. `rows.build` is the original: a belt for every chain, with the
-- ore on one lane and the fuel on the other, as described above. `rows.build_pure` is the design that
-- takes one belt of each material, one item on both lanes (.agents/inputs-plan.md): the chains start
-- lower, under a band along the top (scripts/layout/inputs/inputs.lua) where scripts/layout/inputs/feeds.lua's trunks are made from
-- the belts that come in, with splitters and underground belts. It needs both of those researched.
--
-- This file holds the public functions. The work is in the modules of scripts/layout/rows/: column_tree (the columns and where they stand), arcs (the
-- belts between them), pipes_and_poles, and one for each way to bring in the raw items, mixed_belts and pure_belts.

local mixed_belts = require("scripts.layout.rows.mixed_belts")
local pure_belts = require("scripts.layout.rows.pure_belts")

local rows = {}

rows.build = mixed_belts.build
rows.build_pure = pure_belts.build_pure

return rows
