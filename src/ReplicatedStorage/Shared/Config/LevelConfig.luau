--!strict

local LevelConfig = {}

LevelConfig.MaxLevel = 100
-- XP to go from level n to n + 1 is floor(BaseXp * n ^ Exponent).
LevelConfig.BaseXp = 60
LevelConfig.Exponent = 1.1

return LevelConfig
