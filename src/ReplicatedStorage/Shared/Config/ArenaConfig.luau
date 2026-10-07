--!strict

local ArenaConfig = {}

-- The arena is a strip of terrain columns in the X/Y plane at Z = 0. All positions in the
-- simulation are arena-local studs: x runs 0 -> Width from the left edge, y is height above FloorY.
ArenaConfig.Columns = 480
ArenaConfig.ColumnWidth = 0.5
ArenaConfig.Depth = 10
ArenaConfig.MinHeight = 6
ArenaConfig.MaxHeight = 110
-- Generated ground stays inside this band: room below for craters, room above for mounds and the camera.
ArenaConfig.TerrainFloor = 14
ArenaConfig.TerrainCeiling = 92
-- Heights ease into the floor and ceiling over this many studs instead of being cut flat.
ArenaConfig.TerrainKnee = 12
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
}
-- Rounded hills and dips never get steeper than this; a bump too narrow for its height is widened instead.
ArenaConfig.HillMaxSlope = 1.3
ArenaConfig.Roughness = 0.8
ArenaConfig.RoughnessSpacing = 24
-- Ground around every possible spawn is levelled so each seat starts on fair, drivable footing.
ArenaConfig.SpawnPadHalfWidth = 11
ArenaConfig.SpawnPadBlend = 8
ArenaConfig.SpawnPadMaxTilt = 0.25
-- A lone column may stand at most this far above (or below) both neighbours, so no glitchy needles.
ArenaConfig.NeedleStep = 2
-- Spawns are spread over this fraction of the width, in seat order, then shuffled per round.
ArenaConfig.SpawnInset = 0.08
-- Crater rims are smoothed over this many studs each side, this many times, so craters read as round bowls.
ArenaConfig.CraterSoften = 2.5
ArenaConfig.CraterSoftenPasses = 2

ArenaConfig.Gravity = 60
ArenaConfig.SpeedPerPower = 1.13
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
