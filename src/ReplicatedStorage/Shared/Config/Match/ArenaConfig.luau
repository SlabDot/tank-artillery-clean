--!strict

local ArenaConfig = {}

-- The arena is a strip of terrain columns in the X/Y plane at Z = 0. All positions in the
-- simulation are arena-local studs: x runs 0 -> Width from the left edge, y is height above FloorY.
ArenaConfig.Columns = 1200
ArenaConfig.ColumnWidth = 0.5
ArenaConfig.Depth = 10
-- The client draws the arena (ground, tanks, shells, effects, backdrop and camera alike) at this fraction of its
-- simulated size, so the picture is unchanged but the farthest backdrop sits about 100 studs from the camera: low
-- graphics levels stop drawing anything past about 300. Gameplay always runs at full size.
ArenaConfig.ViewScale = 1 / 32
-- 0 lets blasts dig right through the map: below TankConfig.Fall.OutStuds is the void.
ArenaConfig.MinHeight = 0
ArenaConfig.MaxHeight = 220
-- Generated ground stays inside this band: room below for craters, room above for mounds and the camera.
ArenaConfig.TerrainFloor = 14
ArenaConfig.TerrainCeiling = 184
-- Heights ease into the floor and ceiling over this many studs instead of being cut flat.
ArenaConfig.TerrainKnee = 24
-- The finished ground is rounded over about this many studs, so pads, ramps and hills flow into each other.
ArenaConfig.SurfaceSmoothing = 5
-- One landform is picked per match by weight. The array order is part of the seed -> map mapping.
ArenaConfig.Landforms = {
	{ id = "RollingHills", weight = 14 },
	{ id = "BigHill", weight = 10 },
	{ id = "TwinHills", weight = 10 },
	{ id = "Valley", weight = 10 },
	{ id = "Plateau", weight = 4 },
	{ id = "Dunes", weight = 11 },
	{ id = "Slope", weight = 4 },
	{ id = "Bowl", weight = 7 },
	{ id = "Mountains", weight = 8 },
	{ id = "Canyon", weight = 7 },
	{ id = "Peaks", weight = 6 },
	{ id = "Mesas", weight = 7 },
	{ id = "Terraces", weight = 5 },
}
-- Every landform's hills, dips and waves are drawn this many times their designed size, so the shapes keep their
-- look on the wider map while tanks stay the same size.
ArenaConfig.LandformScale = 2
-- Past BaseTanks every extra tank widens the map by ColumnsPerExtraTank (a 4v4 is 1000 studs, the widest). A widened map
-- is stitched from one landform per SegmentStuds, cross-faded over Blend studs each side, and every tank gets
-- FuelPerExtraWidth more fuel for each base map width added.
ArenaConfig.Size = {
	BaseTanks = 4,
	ColumnsPerExtraTank = 200,
	MaxColumns = 2000,
	SegmentStuds = 400,
	Blend = 90,
	FuelPerExtraWidth = 0.5,
}

export type LandParams = {
	-- False keeps the map a plain height map: no caves, overhangs or islands, and blasts dig craters.
	Enabled: boolean,
	-- Studs between density samples; the rock's outline is interpolated between them.
	Cell: number,
	-- How far (studs) the ground is bent sideways, and over how many studs the bend changes: overhangs and arches.
	Warp: number,
	WarpScale: number,
	-- Lumps added to the rock's edge, in studs, and their size.
	Overhang: number,
	OverhangScale: number,
	-- Spaghetti tunnels follow the noise's zero line: Width is the share of the noise kept open (0 for none), Scale
	-- their wiggle in studs, Squash > 1 flattens them into galleries.
	Tunnels: { Width: number, Scale: number, Squash: number },
	-- Cheese pockets open where the noise is above Threshold (1 for none).
	Pockets: { Threshold: number, Scale: number },
	-- Tunnels and pockets keep Cover studs of solid roof under the ground, fading in over Fade studs, so they never
	-- slit the hills open from above.
	Roof: { Cover: number, Fade: number },
	-- One floating island per PerStuds of map (0 for none), Radius studs tall, Stretch times as wide, Lift studs over
	-- the ground.
	Islands: { PerStuds: number, Radius: { number }, Stretch: number, Lift: { number } },
	-- Rock thinner than MinThickness goes, cracks narrower than MinGap close, loose chunks under MinChunk square
	-- studs are dropped.
	MinThickness: number,
	MinGap: number,
	MinChunk: number,
	-- Spawn pads keep plain solid ground, eased into the caves over PadBlend studs; islands stay PadClear away.
	PadBlend: number,
	PadClear: number,
	-- Solid rock always fills the bottom this many studs, so nothing starts over the void.
	Bedrock: number,
}

export type MapStyle = {
	id: string,
	name: string,
	-- One line on the vote screen saying how it plays.
	blurb: string,
	-- Landform ids this style draws from (their usual weights); nil means all of them.
	landforms: { string }?,
	roughness: number?,
	roughnessSpacing: number?,
	smoothing: number?,
	-- Overrides for ArenaConfig.Land: how wild the caves, overhangs and islands get.
	land: { [string]: any }?,
}

ArenaConfig.Land = {
	Enabled = false,
	Cell = 2,
	Warp = 14,
	WarpScale = 90,
	Overhang = 6,
	OverhangScale = 40,
	Tunnels = { Width = 0.045, Scale = 120, Squash = 2.6 },
	Pockets = { Threshold = 0.36, Scale = 55 },
	Roof = { Cover = 12, Fade = 10 },
	Islands = { PerStuds = 0, Radius = { 12, 18 }, Stretch = 2.4, Lift = { 45, 70 } },
	MinThickness = 4,
	MinGap = 3.5,
	MinChunk = 250,
	PadBlend = 14,
	PadClear = 50,
	Bedrock = 10,
} :: LandParams

-- Terrain types players vote between after a round on a match server (the map art stays random); the first is the
-- default.
ArenaConfig.MapStyles = {
	{
		id = "Classic",
		name = "CLASSIC",
		blurb = "Rolling hills with a few caves",
		land = {
			Warp = 8,
			Overhang = 4,
			Tunnels = { Width = 0.035, Scale = 120, Squash = 2.8 },
			Pockets = { Threshold = 0.42, Scale = 55 },
		},
	},
	{
		id = "Mountains",
		name = "HILLY",
		blurb = "Cliffs, overhangs and caves",
		land = {
			Warp = 24,
			Overhang = 8,
			Tunnels = { Width = 0.055, Scale = 120, Squash = 2.2 },
			Islands = { PerStuds = 500, Radius = { 14, 20 }, Stretch = 2.4, Lift = { 50, 75 } },
		},
		landforms = { "BigHill", "TwinHills", "Mountains", "Canyon", "Peaks", "Mesas" },
		roughness = 2,
	},
	{
		id = "Spiky",
		name = "SPIKY",
		blurb = "Sharp jagged ground",
		landforms = { "RollingHills", "Dunes", "Mountains" },
		roughness = 14,
		roughnessSpacing = 9,
		smoothing = 1,
	},
} :: { MapStyle }
-- Rounded hills and dips never get steeper than this; a bump too narrow for its height is widened instead.
ArenaConfig.HillMaxSlope = 1.3
-- Every map is nudged into shape after its landform: hills and dips are stretched until the ground spans at least
-- Relief.Min studs from lowest to highest, and the whole map is shifted so its average height sits between MeanLow
-- and MeanHigh, leaving sky to lob through.
ArenaConfig.Relief = { Min = 60, MeanLow = 55, MeanHigh = 105 }
-- One small feature (a knoll, dip, ridge or shelf) per Features.PerStuds of map, dropped between spawns, so no
-- stretch of ground is dull; Detail is a fine bumpiness over everything.
ArenaConfig.Features = {
	PerStuds = 220,
	Knoll = { halfWidth = { 18, 30 }, height = { 10, 20 } },
	Dip = { halfWidth = { 16, 26 }, height = { 8, 16 } },
	Ridge = { halfWidth = { 10, 16 }, height = { 16, 28 } },
	Shelf = { halfWidth = { 14, 24 }, height = { 10, 16 } },
}
ArenaConfig.Detail = { Amplitude = 2.5, Spacing = 18 }
ArenaConfig.Roughness = 0.8
ArenaConfig.RoughnessSpacing = 48
-- Ground around every possible spawn is levelled so each seat starts on fair, drivable footing.
ArenaConfig.SpawnPadHalfWidth = 11
ArenaConfig.SpawnPadBlend = 8
ArenaConfig.SpawnPadMaxTilt = 0.25
-- A lone column may stand at most this far above (or below) both neighbours, so no glitchy needles.
ArenaConfig.NeedleStep = 2
-- Spawns are spread over this fraction of the width, in seat order, then shuffled per round.
ArenaConfig.SpawnInset = 0.08
-- Spawns sit on a centred span this long for a duel (the 480-stud map's spacing), growing per extra tank so bigger
-- matches spread out, up to the whole map inside SpawnInset.
ArenaConfig.SpawnSpan = { Duel = 403.2, PerExtraTank = 75 }
-- In team modes each side usually spawns together, team 2 on the left like its header cards; the rest of the time
-- the sides alternate across the map.
ArenaConfig.TeamSideBySideChance = 0.8
-- Crater rims are smoothed over this many studs each side, this many times, so craters read as round bowls.
ArenaConfig.CraterSoften = 2.5
ArenaConfig.CraterSoftenPasses = 2

ArenaConfig.Gravity = 60
ArenaConfig.SpeedPerPower = 2.3
ArenaConfig.SimStep = 1 / 60
ArenaConfig.MaxFlightSeconds = 20
-- Samples sent to clients are this many sim steps apart.
ArenaConfig.SampleEvery = 4
-- A shell cannot hit its own shooter until it has flown this long, so a steep shot is not self-hit at the muzzle.
ArenaConfig.ShooterGraceSeconds = 0.25
-- Stored as wind acceleration in studs/s^2 at WindMax; the shown wind value is a fraction of it.
ArenaConfig.WindMax = 14
ArenaConfig.WindAcceleration = 0.6
-- Each turn the wind moves at most WindShift from the last turn's, unless a gust (this chance) rerolls it outright.
ArenaConfig.WindShift = 5
ArenaConfig.WindGustChance = 0.2
-- New players learn to aim in still air: a match has wind only once every player in it is at least WindMinLevel,
-- or on one of the harder WindyMapStyles (ArenaConfig.MapStyles ids). A campaign stage's own wind overrides both.
ArenaConfig.WindMinLevel = 15
ArenaConfig.WindyMapStyles = { "Mountains", "Spiky" } :: { string }

ArenaConfig.FallSpeed = 40

return ArenaConfig
