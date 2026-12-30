# Terrain

How the battlefield skyline is generated and kept fair. Balance values live in
[BALANCE.md](BALANCE.md#battlefield-arenaconfig); the rules of play are in [GAME_PLAN.md](GAME_PLAN.md#battlefield); the
map's look is in [MAPS.md](MAPS.md).

## Goal

- Every match gets one distinct, readable landform in a soft cartoon style that matches the image backdrops: rolling
  hills, broad mounds, valleys, plateaus with eased shoulders, dunes, bowls and mountains.
- Every curve is smooth (raised-cosine bumps, smoothstep ramps, eased noise); nothing is a spike or a sheer cliff.
- Every seat a tank can spawn on is fair, flat footing.
- Ground can have caves, tunnels, overhangs, arches and floating islands, Worms-style: each column holds its rock as
  a list of solid spans (`TerrainShapes/TerrainLand`), attached to the match's heights table. `heights[column]` is
  always the top of that rock, so code that only needs the skyline reads heights; shells hit through
  `Terrain.IsSolid`, tanks drive with `Terrain.Reach` (a step up no higher than their climb, with room for the hull
  over it) and settle with `Terrain.GroundBelow`. Copy a match's ground with `Terrain.Clone`, never `table.clone`,
  or the copy loses its caves. The tutorial's drawn ground and the lobby range have no land and behave as before.
- The ground is columns of 0.5 studs, so slopes and craters read smooth rather than blocky: 1200 (600 studs) for up
  to 4 tanks, 200 more per extra tank up to 2000 (a 4v4) (`ArenaConfig.Size`, `Terrain.ColumnsFor`). The width of a match is
  always `#heights`, so code reads it with `Terrain.Width(heights)`, never from the config.

## Pipeline

`Terrain.Generate(seed, tankCount)` runs once per match on the server (`ArenaService`), using only `Random.new(seed)`;
clients receive the heights in `ArenaState`. `Terrain.Landform(seed)` returns the landform id without building
anything, and `Terrain.FromPoints` builds the first match's drawn ground.

1. Pick a landform by weight from `ArenaConfig.Landforms` (the first draw from the seed). A map wider than the base is
   split into one stretch per `Size.SegmentStuds`; each gets its own landform (never the one next to it), built on
   its own stretch and cross-faded into its neighbours over `Size.Blend` studs.
2. Build it with `TerrainShapes/TerrainProfiles`, from the primitives in `TerrainShapes/TerrainSculpt`: `Hill` (a
   raised-cosine bump or, with a negative height, a dip), `Plateau` (a lift with smoothstep shoulders), `Ramp` (an eased
   rise from one level to another), `Waves` (sine dunes) and eased value `Noise`.
3. Mirror it half the time.
4. Soft-clamp to `TerrainFloor`..`TerrainCeiling` (heights ease in over `TerrainKnee`, so hill tops stay round), then
   add `Roughness` (eased noise, no kinks).
5. Level the spawn pads, round the whole surface over `SurfaceSmoothing` studs (three box blurs), cap lone columns
   (`NeedleStep`), then clamp again.
6. **Off for now** (`ArenaConfig.Land.Enabled` is false): the map stays a plain height map with no land attached,
   so there are no caves or overhangs and blasts dig craters. When on: turn it into rock (`TerrainLand.Build`, tuned
   by `ArenaConfig.Land` and each map style's `land` overrides): a
   density sampled every `Cell` studs is solid below that ground, bent sideways by warped noise (`Warp`, overhangs and
   arches) and lumped (`Overhang`); spaghetti tunnels open along the zero line of a second noise, squashed flat into
   galleries (`Tunnels`), and cheese pockets where a third is high (`Pockets`), both only under `Roof.Cover` studs of
   solid ground; flattened lumpy blobs can float above (`Islands`, HILLY only). The bottom
   `Bedrock` studs are always solid. Spawn pads ease back to plain solid ground over `PadBlend`. Each column's
   outline is found where the density crosses zero; slivers, hairline cracks and loose crumbs (`MinThickness`,
   `MinGap`, `MinChunk`) are tidied away.

Blasts cut a clean circle out of the rock, so a shot into a hillside leaves a hole and a cave roof can be blown open;
only a crater in the skyline gets its rim softened. A blast sends the changed columns' rock with its heights, and
the client patches its copy. `GroundView` draws the rock standing on the floor as before, with cave floors drawn as
bare dug ground; everything above a gap (cave roofs, overhangs, islands) is drawn by `Arena/View/GroundRock` as mesh
in the ground's own dirt colour, in chunks rebuilt when a blast touches them, with grass only along the skyline. A
cave with no way out to the sky gets a dark back wall behind the tanks; once a blast breaches it, the backdrop shows
through like any open air.

`Hill` never gets steeper than `ArenaConfig.HillMaxSlope` (1.3): a bump too narrow for its height is widened instead.
Plateau shoulders follow the same cap. A pad cut into a hillside eases back out over a blend that widens until it is no
steeper than the cap, up to half the way to the next pad.

## Landforms

| Id | Weight | Shape |
|---|---|---|
| RollingHills | 14 | Three to five evenly spread rounded hills of mixed width and height |
| BigHill | 10 | One broad mound near the middle (peak 90-124 studs), plus one or two small bumps |
| TwinHills | 10 | Two big rounded hills around a third and two thirds of the way across, with a dip between |
| Valley | 10 | High ground with one wide U-shaped valley through the middle |
| Plateau | 4 | A raised table between two inner gaps with eased shoulders and a small bump on top |
| Dunes | 11 | Two overlapping sine waves: long swells with a shorter ripple |
| Slope | 4 | Low ground easing up to high ground across the middle, with a small hill on the low side |
| Bowl | 7 | High ground with a wide round bowl in the middle and small lips at its rims |
| Mountains | 8 | Two or three towering peaks (104-140 studs) spread across the map; most shots must be lobbed high over a summit |
| Canyon | 7 | High ground split by a deep, narrow gorge with small lips on its rims; the bottom has to lob everything up and out |
| Peaks | 6 | One or two very tall summits (112-132 studs over low ground) with a shoulder bump; only a high lob clears them |
| Mesas | 7 | Two or three flat-topped tables with steep walls: cover to hide behind and perches to shoot from |
| Terraces | 5 | The ground climbs in two to four broad steps, so one side looks down on the other |

Every profile randomises positions, heights, widths and phases, so two matches of the same landform differ. Every
distance and height a profile draws is multiplied by `ArenaConfig.LandformScale` (2), so the shapes fill a 600-stud
stretch.

## Fairness

- **Spawn pads.** `Terrain.SpawnSlots(count)` mirrors `ArenaService`'s spawn spread (`SpawnInset`). Every slot for the
  match's tank count gets a pad of `SpawnPadHalfWidth` studs each side: a straight line fitted to the ground under it
  with the lean capped at `SpawnPadMaxTilt`, eased back to the landform over at least `SpawnPadBlend` studs. Pads closer
  than two blends merge. If `ArenaService` changes how it places tanks, `SpawnSlots` must change with it.
- **Height band.** Generated ground stays in 14..184 (`TerrainFloor`..`TerrainCeiling`), inside `MinHeight` /
  `MaxHeight` (0..220), leaving room to dig, room for Sprout Scout mounds, and sky above the tallest hill for the
  camera.
- **No needles.** A single column may not rise or drop more than `NeedleStep` (2) studs past both neighbours.
- **Craters.** `Terrain.Carve` removes a circle, then softens the rim (`CraterSoften`, `CraterSoftenPasses`): a column
  may only drop toward the mean of its neighbours, so sheer walls become bowl shoulders. It runs on the server only;
  clients receive the new heights.
- **Driving.** `TankConfig.MaxSlope` is 6 (about 80 degrees), well above `HillMaxSlope`, so every hill can be driven;
  only a near-vertical crater wall blocks a tank.

## Check

Run in a Studio play session on the server (edit mode caches old module versions), with the real `Terrain` and
`Ballistics` modules. It asserts:

- 1200 columns, and every height inside `TerrainFloor`..`TerrainCeiling`, over many seeds;
- no step steeper than 0.5 per stud within ±8 studs of any spawn slot for 1 to 4 players;
- no needles;
- for 2, 3 and 4 players, every ordered pair of seats can be hit with `Ballistics.Simulate`, no wind, at 92 power or
  less (also run for two players on Mountains, BigHill, RollingHills and TwinHills seeds).

The last recorded run predates the current landform weights and the Mountains landform; re-run it after any change to
`ArenaConfig`'s terrain keys and record the landform shares and the steepest step per landform here. Steepest values
above 1.3 come from pads squeezed between neighbours, where the eased blend has no room to widen.
