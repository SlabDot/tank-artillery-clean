--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LevelConfig = require(ReplicatedStorage.Shared.Config.LevelConfig)

local PlayerLevel = {}

function PlayerLevel.Cost(level: number): number
	return math.floor(LevelConfig.BaseXp * level ^ LevelConfig.Exponent)
end

-- Returns the level for a total XP, the XP earned inside that level, and the XP that level needs.
function PlayerLevel.FromXp(xp: number): (number, number, number)
	local level, remaining = 1, math.max(0, xp)
	while level < LevelConfig.MaxLevel and remaining >= PlayerLevel.Cost(level) do
		remaining -= PlayerLevel.Cost(level)
		level += 1
	end
	return level, remaining, PlayerLevel.Cost(level)
end

function PlayerLevel.XpToReach(level: number): number
	local total = 0
	for step = 1, math.clamp(level, 1, LevelConfig.MaxLevel) - 1 do
		total += PlayerLevel.Cost(step)
	end
	return total
end

return PlayerLevel
