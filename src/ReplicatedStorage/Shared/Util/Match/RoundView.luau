--!strict
-- Reads of a RoundState payload, in one place: three controllers ask it the same two questions
-- about a packet whose rows are never trusted until they are checked.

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

function RoundView.InMatch(data: Payload?, userId: number): boolean
	return RoundView.StatusOf(data, userId) ~= nil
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

return RoundView
