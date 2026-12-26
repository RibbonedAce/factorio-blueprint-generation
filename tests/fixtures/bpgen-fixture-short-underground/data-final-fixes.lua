-- tests/fixtures/bpgen-fixture-short-underground/data-final-fixes.lua
-- Underground belts that reach 3 tiles, from one end to the other, in every tier: a game where the belts the weave and the fourth belt of the spidertron
-- cross are out of reach, so those designs have to be refused with a message.

for _, belt in pairs(data.raw["underground-belt"]) do
  belt.max_distance = 3
end
