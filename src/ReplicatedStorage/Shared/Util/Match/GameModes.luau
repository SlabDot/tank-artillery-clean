--!strict

local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")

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

-- What a match is really called: a team mode with uneven sides (a Daily Challenge "you against three") reads by its
-- actual team sizes, "1v3", instead of the mode's "2v2". `sizes` lists team sizes, the viewer's team first.
function GameModes.Label(mode: any, sizes: { number }?): string
	local info = GameModes.Get(mode)
	if info.teamSize <= 0 or not sizes or #sizes < 2 then
		return info.name
	end
	for _, size in sizes do
		if size ~= info.teamSize then
			local parts = table.create(#sizes)
			for index, count in sizes do
				parts[index] = tostring(count)
			end
			return table.concat(parts, "v")
		end
	end
	return info.name
end

return GameModes
