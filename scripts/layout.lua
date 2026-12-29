-- scripts/layout.lua
-- Turns "N machines" into the list of blueprint entities. Pure: it only builds
-- tables (it reads the constant table `defines`, but never the game world).
-- Positions are written as TILES (see scripts/core/grid.lua): the top-left tile an
-- entity covers, with y growing down the page.
--
-- The layout is one column of machines, drawn here as it looks from above
-- (north is up, belts run down, except the one between two columns: see below). A
-- machine is 2 or 3 tiles wide and tall; this
-- is a 2x2 furnace with one inserter on each side:
--
--   x:   0       1      2 3      4       5
--      input  input   machine  output  output
--      belt  inserter (2x2)  inserter  belt
--
--        v      >      [F F]      >       v      <- top row of machine 1: its inserters
--        v      P      [F F]      P       v      <- bottom row of machine 1 (P = pole)
--        v             [F F]              v      <- top row of machine 2
--        v      >      [F F]      >       v      <- bottom row of machine 2: its inserters
--
-- The input belt ends at the last input inserter; the output belt runs the full
-- height, so the products can carry on downstream. Inserters move the input
-- from the belt into the machine, and the product from the machine onto the
-- output belt. A machine may need several inserters on a side, one under the
-- next. Poles supply the inserters and the machine and are wired together: the medium electric pole once it is
-- unlocked, else the small one (see `parts.chosen_or_weakest` in scripts/generator/parts.lua); the game says how far each powers (`layout.pole_reach`).
--
-- The machines go in twos: the inserters of the first machine of a pair (the first, third, ... machine) stand in its
-- top rows, those of the second (the second, fourth, ...) in its bottom rows, as drawn above, so that the second
-- machine of a pair and the first of the next have theirs together. A machine without a partner, the last of an odd
-- number, is like the first (in a column of five, machines 1 and 5 look alike). The long-handed inserters follow the
-- pattern too: under the plain ones in the first machine of a pair and above them in the second (`Builder:plain_input_top`).
-- It is the same on every belt, the one
-- between two columns too (see `Builder:inserter_top`), so that the inserters of two columns that share a belt agree.
--
-- While a side has a free tile beside the machine (fewer inserters than rows), the poles go there: under the
-- inserters of a machine whose inserters are in its top rows, above those of one whose inserters are in its bottom
-- rows. The machines go from the top down, each with a pole unless a pole above it reaches its inserters, which a
-- small pole does for two rows each way and a medium pole for three (see `Builder:side_pole_plan`). When the pole reaches
-- the input inserters from the output side (a medium pole does for a 2x2 machine: they are 3 tiles away), the poles stand
-- on the output side alone and power the input inserters, the machine and the output inserters, which takes half the
-- poles (`Shape.powered_from_output`). A belt that two columns share has inserters on both sides: when the poles beside the
-- output inserters of the first reach every input inserter of the next across it (two tiles for a plain belt, which a small
-- pole does, three for a winding belt, which a medium pole does), the next column has no input poles (`Builder:powered_across`).
-- When a side is full, no tile is free, so the
-- machines are separated by a row of poles instead (a "pole row"), with one more
-- row of poles above the first machine and below the last. A 3x3 machine with
-- three inserters in, two out, drawn the same way:
--
--        P      row 0: poles
--        >      [M M M]      >       v      <- rows 1 to 3: machine 1, three inserters
--        >      [M M M]      >       v         in, two out
--        >      [M M M]              v
--        P      row 4: poles, then machine 2 from row 5 ...
--
-- An inserter drops items on the far lane of a belt, so inserters on one side of a
-- plain belt fill only one of its two lanes. A 3x3 machine with two output
-- inserters (and no pole rows) gets a winding output belt instead, which lets
-- the inserters fill different lanes (v > < are belts running south, east, west). Two machines:
--
--   x:   0     1     2 3 4      5      6      7
--      input input  machine  output inner  outer
--      belt inserter (3x3)  inserter belt  belt
--
--                                           v      .    <- row -1: the inner belt starts, a tile behind the first curve
--        v     >    [M M M]     }      >      v    <- row 0: this inserter drops on the curve (>): the outer lane
--        v     >    [M M M]     }      >      v    <- row 1: this one on the stub (>), which side-loads the outer belt: the inner lane
--        v     P    [M M M]     P      .      v    <- row 2: poles; the belt goes on in the outer column
--        v     P    [M M M]     P      .      v    <- row 3: the second machine, whose inserters are in its bottom rows
--        v     >    [M M M]     }      >      v    <- row 4: this inserter drops on the stub: the inner lane
--        v     >    [M M M]     }      v      <    <- row 5: the outer belt turns west into the inner column, so that
--                                                      this inserter drops on the curve: the outer lane
--
-- The belt has a seam for every two inserters in adjacent rows, and one for an inserter alone (see
-- `Builder:add_winding_output_belt`, which asks scripts/layout/output_side.lua for the tiles: the chemical plants that make an item have their
-- output side drawn by it too); each machine's two inserters are one seam, so each machine fills both lanes.
-- A first stub with no belt behind the tile it feeds would bend into a curve, so the belt starts in the inner column a
-- tile higher. With one fast or bulk inserter on each machine (which moves what two plain ones do) the seams are made of the
-- inserters of the second machine of a pair and the first of the next, and the machines alternate lanes: the belt
-- hops back to the outer column between seams so that each seam starts from it. The belt needs the rows a 3x3
-- machine takes, so it only works for size 3, but for paired machines (`Shape.output_paired`), which wind it whatever
-- their size, whatever the inserter and whether or not the belt feeds another column.
--
-- Past what one belt takes, the last column, or one whose next column takes two, puts its product on two belts
-- (`Shape.output_split`): the pairs of machines go to
-- the two belts in turn, and the belts braid down the two columns of the winding belt, one passing under a pair of the other's
-- machines by underground belts (scripts/layout/split_belts.lua, with the picture). A column that eats that product and nothing else can
-- take both belts (`Shape.input_from_below`): under the braid the outer belt turns east and then north, the inner one goes round it
-- a row lower, and they run north up the west side of the next column (`Builder:add_transfer`), woven as the two input belts of a
-- column built wide are, mirrored from top to bottom (the picture is in `spec/layout/builder/belts/split_spec.lua`).
--
-- A machine that takes a fluid (an assembling machine 2 making concrete from water) has its fluid connection in the middle of
-- the side it faces, so the machines face west and the pipe comes in at the middle row of the input side, which leaves the top
-- and the bottom row for the inserters (`layout.max_fluid_inserters`). From the tile beside each machine an underground pipe goes
-- west, under the belts, to the tunnel column, and a trunk of pipes beside that column joins all of them; the top end of the
-- trunk goes on to a water inlet (see scripts/layout/rows.lua; a column beside the pipe of a block that makes its fluid has no
-- trunk, and draws from that pipe). From the machines west the columns are: the inserters, with the end of the underground
-- pipe that opens east in the middle row; the input belt; the tunnel column, with the end that opens west and the poles that power
-- the inserters, two tiles away; and the trunk. With two woven belts the trunk of belt b, beside the inner column, is between the
-- belt and the tunnel column and the poles stand in the inner column (see scripts/layout/weave.lua). The pictures are in
-- `spec/layout/builder/machines_fluid_spec.lua`. With one belt, `scripts/layout/input_side.lua` draws the pipes, the inserters and the poles of
-- that side, the code that draws the west side of the chemical plants that take an item too (the connection is data there: the middle row here).
--
-- A column of furnaces that has to make more than one lane of plates is built wide (the planner decides, see
-- `bpgen.StageRequest.wide`): the machines go in twos with one output inserter each, the belt winds, and the input side is
-- full, two plain inserters for every furnace, one for each of two input belts that are woven so that both reach them
-- (`Shape.second_input_belt` makes the column draw them). Belt a (the ore on one lane and the coal on the other) runs in the
-- column beside the inserters and goes under it for two rows, so that belt b (the ore on both lanes) can come into that
-- column for those two rows from the column beside it and go back; the inserters take from the tiles of the underground
-- belt (its entrance and its exit) and from the tiles of belt b. A pair of furnaces takes four rows, and each furnace gets
-- one inserter on each belt, in the mirror order for the second of the pair. The side is full, so the poles stand on the
-- output side (the free tile of each machine) and reach the input inserters from there, three tiles away, with a medium pole
-- (`Shape.powered_from_output`). Four furnaces on their own (( ) the entrance and the exit of an underground belt, } an
-- inserter, F a furnace, + a pole):
--
--                           v        <- row -1: the belt starts a tile behind the first curve
--        v (  }  [F F]  }   >  v     <- row 0: belt a goes under (entrance), belt b runs on; the first furnace takes belt a
--        > v  }  [F F]  +   .  v     <- row 1: belt b comes into the column of belt a, where the first furnace takes it
--        v <  }  [F F]  .   .  v     <- row 2: the second furnace takes belt b, which goes back to its own column
--        v )  }  [F F]  }   >  v     <- row 3: belt a comes up, where the second furnace takes it
--        v (  }  [F F]  }   v  <
--        > v  }  [F F]  +   >  v
--        v <  }  [F F]  .   .  v
--        v )  }  [F F]  }   >  v     <- an odd number of these furnaces ends in an exit two rows under the last inserter
--
-- The belt to the next column runs north or south as the plates need (see below): the north one is the south one reflected
-- (`Builder:add_winding_tile`) and starts a tile past its last row.
--
-- Machines of 3 x 3 that burn no fuel (the electric furnace) are mostly built wide with the output belt alone: the belt of ore stays the
-- one belt it was, with the ore on both lanes, one inserter on each side of a machine, poles on both sides, and the belt winds in twos as above
-- (`Shape.output_paired` without `second_input_belt`; the picture is in `spec/layout/builder/belts/paired_spec.lua`). Four of them (F),
-- the first machine's output inserter in its top row and the second's in its bottom row, so that the second's and the third's are in
-- adjacent rows, which is where the belt has a seam:
--
--        .  .  .  .  .  .  v  .      row -1: the belt starts a tile behind the first curve
--        v  }  F  F  F  }  >  v      row 0: the first machine's inserter drops on the curve
--        v  +  F  F  F  +  .  v
--        v  .  F  F  F  .  .  v
--        v  .  F  F  F  .  .  v
--        v  +  F  F  F  +  .  v
--        v  }  F  F  F  }  >  v      row 5: the second machine's inserter drops on the stub
--        v  }  F  F  F  }  v  <      row 6: the third machine's drops on the curve
--        v  .  F  F  F  .  >  v      and so on: the belt hops back to the outer column
--
-- Bricks eat two stone each, more than one belt of ore brings the winding belt, so such a column takes a second belt of ore, woven with
-- the first as the two input belts of burner furnaces are above (`Shape.second_input_belt`): each furnace has two input inserters, one
-- for each belt, in its top two rows or its bottom two (`Builder:plain_input_top`), and the free tile of its input side holds a pole. The
-- weave's four rows beside machines of three work because those two rows always fall in its rows 0 and 1 (an entrance of belt a, then
-- belt b) or 2 and 3 (belt b, then an exit of belt a). Four furnaces from column -1 (the pictures are in
-- `spec/layout/builder/belts/wide_fuelless_spec.lua`):
--
--        .  .  .  .  .  .  .  v  .      row -1
--        v  (  }  F  F  F  }  >  v      row 0: the first furnace takes belt a, whose entrance this is
--        >  v  }  F  F  F  +  .  v      row 1: belt b comes into the column of belt a, where the first furnace takes it
--        v  <  +  F  F  F  .  .  v      row 2: the free tile of the first furnace holds its pole
--        v  )  .  F  F  F  .  .  v      row 3: the second furnace starts
--        v  (  }  F  F  F  +  .  v      row 4: the second furnace takes belt a
--        >  v  }  F  F  F  }  >  v      row 5: and belt b
--
-- A column of steel furnaces after such a column (`Shape.fuel_belt`) takes its fuel on a belt of its own, woven the same
-- way with the belt of plates before it: the plates have both lanes of that belt (the iron furnaces wind it), so the fuel
-- cannot ride a lane of it. The fuel goes under in a new column beside the steel furnaces' inserters, and the winding belt's
-- outer column is the detour: it is straight in the rows 1 and 2 of every four (the output inserters of the iron furnaces
-- are in rows 0 and 3, where it winds), so it turns east into the column of the fuel in row 1 and back in row 2. The belt
-- of the plates runs south (the fuel comes down from the top), and iron and steel furnaces are as many (each eats what the
-- other makes: 18.75 plates a minute). The steel furnaces start one furnace lower than the iron furnaces, with the rows of the
-- weave kept to those of the winding belt (anchored to the first row of the chain, `Geometry.first_row`; the first
-- steel furnace stands in the rows 2 and 3 of the weave): a plate only goes the way the belt runs, and the inserter of a
-- steel furnace takes the plates from one tile, the detour, in its first or its second row, so that the plates of the lowest
-- iron furnace, which drop in the last row, would pass every inserter of the steel furnaces if they started as high.
-- Lower, the plates of every iron furnace pass the inserter of a steel furnace, and each steel furnace has the plates of at
-- least as many iron furnaces as there are steel furnaces up to it. The first four rows, from the inner and the outer column of the iron furnaces' winding belt on (S a steel
-- furnace, ( ) the entrance and the exit of the fuel's underground belt):
--
--        > v  (  .  [. .]  .   .  .     <- row 0: the fuel goes under (entrance), the plates run on
--        . >  v  .  [. .]  .   v  .     <- row 1: the plates turn east into the column of the fuel (the belt of the steel starts)
--        . v  <  }  [S S]  }   >  v     <- row 2: ... and come back, where the first steel furnace takes them
--        > v  )  }  [S S]  +   .  v     <- row 3: the fuel comes up, where the first steel furnace takes it
--
-- The belt of the steel runs north when the column after is the shorter one (it is, by far, for a steel furnace built
-- wide: it needs that rate), up to the first row of the chain, since the first inserters of the next column are above the
-- first steel furnace (`Builder:continue_belt_north`); a belt that runs south after a column that starts lower is refused.
--
-- A machine that keeps what it makes (the rocket silo, 9 x 9, whose parts only a rocket takes: `bpgen.Geometry.output_count` is 0) has no
-- output side: no output inserters, no poles and no belt east of the machines, and the column ends at them (`chain.lua` gives the rows
-- after it as an empty range). Its input side takes the three ingredients on two belts: woven (scripts/layout/weave.lua, `weave.plan` with a size of 9: the
-- pattern of three rows from the second row of each machine on, belt a plain in the other six), a plain inserter for each belt, with its poles in
-- the column of the inserters and bridge poles where two are further than a wire apart (`weave_poles.beside_machines`); or, for a column that
-- cannot weave, the original design, a plain and a long-handed inserter for each machine (belts a and b), whose poles beside the inserters power
-- the machine too. The machines go in twos, so the poles of the two machines of a pair stand 13 rows apart (a beacon between them has a pole of
-- its own, 8 rows from each), further than a wire reaches (7.5 for a small pole, 9 for a medium one), and `Builder:add_pole` puts poles between
-- them, evenly spaced in the column of the inserters, as few as it takes; machines of 3 x 3 never need one.
--
-- A chain puts one such column after another, left to right, from the raw items to
-- the final product. The output belt of a column is the input belt of the next, so
-- the first column's product goes straight into the second column's machines (here
-- furnaces making plates, then assemblers making gears from them):
--
--        v   >  [F F]  >  v  >  [A A A]  >  >  v
--        v   >  [F F]  >  v  >  [A A A]  >  v  <
--        ore             plates           gears
--
-- Only the last column's belt winds (but for columns of paired machines): the belt between two columns is a plain one,
-- so the plates travel on one lane (see "plain belt" above). The columns need not
-- have the same number of machines nor the same machine size, so the plate belt
-- runs as far down as either column needs. One wire joins the top poles of each
-- column to the next one, so a single connection to the power network powers all.
--
-- A plate only travels the way its belt runs, so it can only reach inserters further
-- along the belt than the one that dropped it. The columns all start on the same row,
-- and the belt between two columns runs north when the first column is the longer of the
-- two for the work they do, and south otherwise, so that every plate has an inserter of
-- the second column ahead of it. The lengths come from how many machines' worth of work
-- each column does (a fraction), not from how many machines the rate rounds up to, so
-- the belt runs the same way at 1 item a minute and at 100. Next to 2 assemblers (rows 0 to 4), 11 furnaces
-- (rows 0 to 21) would waste the plates of the 8 lowest furnaces on a southbound belt:
-- they flow south past the last assembler. On a northbound belt (^) they all pass the
-- assemblers' inserters, and the lowest assembler has the first pick (a smaller chain,
-- 4 furnaces and 1 assembler):
--
--        v   >  [F F]  >  ^  >  [A A A]      <- row 0: the belt ends here
--        v      [F F]     ^  >  [A A A]
--        v   >  [F F]  >  ^     [A A A]
--        v      [F F]     ^                  <- furnaces below the assembler:
--        v   >  [F F]  >  ^                     their plates still pass its inserters
--        v      [F F]     ^
--        v   >  [F F]  >  ^
--               [F F]     ^                  <- the belt starts here
--
-- This file holds the layout's public functions. The work is in the modules of scripts/layout/: limits (what a column can hold), builder (one
-- column while it is built), builder_belts and builder_machines (its methods that draw) and chain (the columns of a blueprint).

local limits = require("scripts.layout.limits")
local Builder = require("scripts.layout.builder")
local chain = require("scripts.layout.chain")

local layout = {}

layout.pole_reach = limits.pole_reach
layout.max_input_inserters = limits.max_input_inserters
layout.max_output_inserters = limits.max_output_inserters
layout.supports_machine_size = limits.supports_machine_size
layout.max_woven_inserters = limits.max_woven_inserters
layout.max_fluid_inserters = limits.max_fluid_inserters
layout.most_woven_belts = limits.most_woven_belts
layout.most_input_belts = limits.most_input_belts
layout.WEAVE_REACH = limits.WEAVE_REACH
layout.LONG_HANDED_BELTS = limits.LONG_HANDED_BELTS
layout.PIPE_COLUMNS = limits.PIPE_COLUMNS

---@diagnostic disable-next-line: duplicate-set-field -- the builder defines it (scripts/layout/builder/machines.lua) after this file has declared it
layout.connect_poles = Builder.connect_poles

layout.chain_block = chain.chain_block
layout.build_chain = chain.build_chain
layout.build = chain.build

return layout
