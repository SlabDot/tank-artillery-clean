--!strict
-- Reads of a RoundState payload, in one place: three controllers ask it the same two questions
-- about a packet whose rows are never trusted until they are checked.

local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")

local RoundView = {}

export type Payload = { [string]: any }

local function rows(data: Payload?): { any }
	if type(data) ~= "table" or type(data.players) ~= "table" then
		return {}
	end
	return data.players
end

function RoundView.StatusOf(data: Payload?, userId: number): string?
	for _, row in rows(data) do
		if type(row) == "table" and row.userId == userId then
			return if type(row.status) == "string" then row.status else nil
		end
	end
	return nil
end

-- Also true for a watcher (WatchService): they see the match as its players do, though StatusOf has no row for them.
function RoundView.InMatch(data: Payload?, userId: number): boolean
	return RoundView.IsWatching(data) or RoundView.StatusOf(data, userId) ~= nil
end

function RoundView.IsWatching(data: Payload?): boolean
	return type(data) == "table" and data.watching == true and data.phase ~= "Lobby"
end

function RoundView.AliveUserIds(data: Payload?, except: number?): { number }
	local alive: { number } = {}
	for _, row in rows(data) do
		if type(row) == "table" and type(row.userId) == "number" and row.status == "Alive" and row.userId ~= except then
			table.insert(alive, row.userId)
		end
	end
	table.sort(alive)
	return alive
end

-- Team sizes from the roster (team 0 is no team), the team holding `userId` first, then biggest first.
function RoundView.TeamSizes(data: Payload?, userId: number): { number }
	local counts: { [number]: number } = {}
	local mine: number? = nil
	for _, row in rows(data) do
		local team = if type(row) == "table" then row.team else nil
		if type(team) == "number" and team > 0 then
			counts[team] = (counts[team] or 0) + 1
			if row.userId == userId then
				mine = team
			end
		end
	end
	local others: { number } = {}
	for team, count in counts do
		if team ~= mine then
			table.insert(others, count)
		end
	end
	table.sort(others, function(a, b)
		return a > b
	end)
	if mine then
		table.insert(others, 1, counts[mine])
	end
	return others
end

-- The match's label for this viewer: "1v3" for an uneven team match, else the mode's own name.
function RoundView.ModeLabel(data: Payload?, userId: number): string
	return GameModes.Label(if data then data.mode else nil, RoundView.TeamSizes(data, userId))
end

return RoundView
