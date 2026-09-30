--!strict

local ArenaConfig = {}

-- The arena is a strip of terrain columns in the X/Y plane at Z = 0. All positions in the
-- simulation are arena-local studs: x runs 0 -> Width from the left edge, y is height above FloorY.
ArenaConfig.Columns = 160
ArenaConfig.ColumnWidth = 3
ArenaConfig.Depth = 10
ArenaConfig.MinHeight = 6
ArenaConfig.MaxHeight = 110
ArenaConfig.BaseHeight = 40
ArenaConfig.Octaves = {
	{ amplitude = 17, wavelength = 420 },
	{ amplitude = 8, wavelength = 190 },
	{ amplitude = 2.5, wavelength = 90 },
}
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
