--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LevelConfig = require(ReplicatedStorage.Shared.Config.Progression.LevelConfig)

local PlayerLevel = {}

-- The XP from `level` to the next one. Past the cap it repeats the last step so progress bars still fill.
function PlayerLevel.Cost(level: number): number
	local total = LevelConfig.TotalXp
	local step = math.clamp(level, 1, LevelConfig.MaxLevel - 1)
	return total[step + 1] - total[step]
end

-- Returns the level for a total XP, the XP earned inside that level, and the XP that level needs.
function PlayerLevel.FromXp(xp: number): (number, number, number)
	local total = LevelConfig.TotalXp
	local level = 1
	while level < LevelConfig.MaxLevel and xp >= total[level + 1] do
		level += 1
	end
	return level, math.max(0, xp) - total[level], PlayerLevel.Cost(level)
end

function PlayerLevel.XpToReach(level: number): number
	return LevelConfig.TotalXp[math.clamp(level, 1, LevelConfig.MaxLevel)]
end

return PlayerLevel
