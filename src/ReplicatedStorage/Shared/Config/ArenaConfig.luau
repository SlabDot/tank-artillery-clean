--!strict

local ArenaConfig = {}

-- The arena is a strip of terrain columns in the X/Y plane at Z = 0. All positions in the
-- simulation are arena-local studs: x runs 0 -> Width from the left edge, y is height above FloorY.
ArenaConfig.Columns = 160
ArenaConfig.ColumnWidth = 3
ArenaConfig.Depth = 10
ArenaConfig.MinHeight = 6
ArenaConfig.MaxHeight = 110
-- Generated ground stays inside this band: room below for craters, room above for mounds and the camera.
ArenaConfig.TerrainFloor = 14
ArenaConfig.TerrainCeiling = 92
-- One landform is picked per match by weight. The array order is part of the seed -> map mapping.
ArenaConfig.Landforms = {
	{ id = "Peaks", weight = 12 },
	{ id = "Mesa", weight = 10 },
	{ id = "Canyon", weight = 9 },
	{ id = "Terraces", weight = 9 },
	{ id = "TwinSpires", weight = 7 },
	{ id = "BigHill", weight = 10 },
	{ id = "Valley", weight = 9 },
	{ id = "RollingRidge", weight = 12 },
	{ id = "CraterBowl", weight = 8 },
	{ id = "Sawtooth", weight = 6 },
	{ id = "Cliffside", weight = 8 },
}
ArenaConfig.Roughness = 1.2
ArenaConfig.RoughnessSpacing = 7.5
-- Ground around every possible spawn is levelled so each seat starts on fair, drivable footing.
ArenaConfig.SpawnPadHalfWidth = 11
ArenaConfig.SpawnPadBlend = 5
ArenaConfig.SpawnPadMaxTilt = 0.25
-- A lone column may stand at most this far above (or below) both neighbours, so no glitchy needles.
ArenaConfig.NeedleStep = 12
-- Spawns are spread over this fraction of the width, in seat order, then shuffled per round.
ArenaConfig.SpawnInset = 0.08

ArenaConfig.Gravity = 60
ArenaConfig.SpeedPerPower = 1.6
ArenaConfig.SimStep = 1 / 60
ArenaConfig.MaxFlightSeconds = 14
-- Samples sent to clients are this many sim steps apart.
ArenaConfig.SampleEvery = 4
-- A shell cannot hit its own shooter until it has flown this long, so a steep shot is not self-hit at the muzzle.
ArenaConfig.ShooterGraceSeconds = 0.25
-- Stored as wind acceleration in studs/s^2 at WindMax; the shown wind value is a fraction of it.
ArenaConfig.WindMax = 14
ArenaConfig.WindAcceleration = 0.6

ArenaConfig.FallSpeed = 40

return ArenaConfig
