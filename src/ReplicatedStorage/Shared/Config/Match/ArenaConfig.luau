--!strict

local ArenaConfig = {}

-- The arena is a strip of terrain columns in the X/Y plane at Z = 0. All positions in the
-- simulation are arena-local studs: x runs 0 -> Width from the left edge, y is height above FloorY.
ArenaConfig.Columns = 1200
ArenaConfig.ColumnWidth = 0.5
ArenaConfig.Depth = 10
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
}
-- Every landform's hills, dips and waves are drawn this many times their designed size, so the shapes keep their
-- look on the wider map while tanks stay the same size.
ArenaConfig.LandformScale = 2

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
}

-- Terrain types players vote between after a round on a match server (the map art stays random); the first is the
-- default.
ArenaConfig.MapStyles = {
	{ id = "Classic", name = "CLASSIC", blurb = "Gentle rolling hills" },
	{
		id = "Mountains",
		name = "HILLY",
		blurb = "Big hills, deep valleys",
		landforms = { "BigHill", "TwinHills", "Mountains" },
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
ArenaConfig.SpawnSpan = { Duel = 403.2, PerExtraTank = 25 }
-- Crater rims are smoothed over this many studs each side, this many times, so craters read as round bowls.
ArenaConfig.CraterSoften = 2.5
ArenaConfig.CraterSoftenPasses = 2

ArenaConfig.Gravity = 60
ArenaConfig.SpeedPerPower = 1.6
ArenaConfig.SimStep = 1 / 60
ArenaConfig.MaxFlightSeconds = 20
-- Samples sent to clients are this many sim steps apart.
ArenaConfig.SampleEvery = 4
-- A shell cannot hit its own shooter until it has flown this long, so a steep shot is not self-hit at the muzzle.
ArenaConfig.ShooterGraceSeconds = 0.25
-- Stored as wind acceleration in studs/s^2 at WindMax; the shown wind value is a fraction of it.
ArenaConfig.WindMax = 14
ArenaConfig.WindAcceleration = 0.6

ArenaConfig.FallSpeed = 40

return ArenaConfig
