--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoundConfig = require(ReplicatedStorage.Shared.Config.Match.RoundConfig)

local GameModes = {}

function GameModes.Parse(value: any): RoundConfig.ModeId?
	return if type(value) == "string" and RoundConfig.Modes[value :: RoundConfig.ModeId]
		then value :: RoundConfig.ModeId
		else nil
end

function GameModes.Get(mode: any): RoundConfig.Mode
	local id = GameModes.Parse(mode) or RoundConfig.DefaultMode
	return RoundConfig.Modes[id]
end

function GameModes.IsTeams(mode: any): boolean
	return GameModes.Get(mode).teamSize > 0
end

function GameModes.Name(mode: any): string
	return GameModes.Get(mode).name
end

return GameModes
