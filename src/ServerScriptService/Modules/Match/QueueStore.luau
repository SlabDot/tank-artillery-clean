--!strict
-- The cross-server queue in MemoryStore: tickets per mode (sorted by when they queued), a short lock so one lobby
-- matches each mode at a time, match assignments the lobbies pick up, and rosters the match servers read.
-- Every call can fail (quota, outage), so each one is pcalled and reports success.
local MemoryStoreService = game:GetService("MemoryStoreService")

local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local GLOBAL = MatchmakingConfig.Global
local RANGE_LIMIT = 100
local NOT_RETRIED: { [string]: boolean } = { SaveRoster = true, Assign = true }

-- What a queued party publishes: its members (leader first) with their levels, the lobby holding it, and when it
-- queued (unix seconds).
export type StoredTicket = { id: string, members: { number }, levels: { number }, jobId: string, queuedAt: number }
-- Where a ticket's match is: the reserved server's access code.
export type Assignment = { accessCode: string, mode: string }
-- Who plays in a match server: seats in order (a bot seat carries its BotIdentity; a party's seats carry its
-- leader's user id, so it goes home together), and the practice kind if any.
export type Roster = {
	mode: string,
	kind: string?,
	-- The StageConfig stage id of a "Stage" round.
	stage: string?,
	seats: { { userId: number?, team: number, bot: any?, party: number? } },
}

local QueueStore = {}

local log = Log.new("QueueStore")
local queues: { [string]: MemoryStoreSortedMap } = {}
local locks = MemoryStoreService:GetSortedMap("MatchLocks")
local assignments = MemoryStoreService:GetHashMap("MatchAssignments")
local rosters = MemoryStoreService:GetHashMap("MatchRosters")

local function queueOf(mode: string): MemoryStoreSortedMap
	local map = queues[mode]
	if not map then
		map = MemoryStoreService:GetSortedMap(`Queue_{mode}`)
		queues[mode] = map
	end
	return map
end

local function try(label: string, run: () -> ...any): (boolean, any)
	local ok, result = pcall(run)
	if not ok then
		if NOT_RETRIED[label] then
			log:Warn(
				"MemoryStore %s failed: %s; not retried, that party's match will not start",
				label,
				tostring(result)
			)
		else
			log:Info("MemoryStore %s failed: %s; the next poll tries again", label, tostring(result))
		end
		return false, nil
	end
	return true, result
end

function QueueStore.Now(): number
	return DateTime.now().UnixTimestampMillis / 1000
end

-- Publishes (or refreshes) a ticket; it lapses on its own if its lobby stops refreshing it.
function QueueStore.Put(mode: string, ticket: StoredTicket): boolean
	local value = { members = ticket.members, levels = ticket.levels, jobId = ticket.jobId, queuedAt = ticket.queuedAt }
	return (try("Put", function()
		queueOf(mode):SetAsync(ticket.id, value, GLOBAL.TicketSeconds, math.floor(ticket.queuedAt * 1000))
	end))
end

function QueueStore.Remove(mode: string, id: string): boolean
	return (try("Remove", function()
		queueOf(mode):RemoveAsync(id)
	end))
end

-- The oldest tickets of `mode`, oldest first.
function QueueStore.List(mode: string): { StoredTicket }
	local ok, entries = try("List", function()
		return queueOf(mode):GetRangeAsync(Enum.SortDirection.Ascending, RANGE_LIMIT)
	end)
	local list: { StoredTicket } = {}
	if not ok or type(entries) ~= "table" then
		return list
	end
	for _, entry in entries :: any do
		local value = entry.value
		if type(value) == "table" and type(value.members) == "table" and type(value.queuedAt) == "number" then
			table.insert(list, {
				id = entry.key,
				members = value.members,
				levels = if type(value.levels) == "table" then value.levels else {},
				jobId = tostring(value.jobId),
				queuedAt = value.queuedAt,
			})
		end
	end
	return list
end

-- How many parties are queued for `mode` across every lobby; nil when it cannot be read.
function QueueStore.Size(mode: string): number?
	local ok, size = try("Size", function()
		return queueOf(mode):GetSizeAsync()
	end)
	return if ok and type(size) == "number" then size else nil
end

-- Takes (or keeps) the matcher's lock on `mode` for this lobby; false while another lobby holds it.
function QueueStore.Lock(mode: string, owner: string): boolean
	local held = false
	local ok = try("Lock", function()
		locks:UpdateAsync(mode, function(current: any): any
			if type(current) == "table" and current.owner ~= owner and (current.untilAt or 0) > QueueStore.Now() then
				held = false
				return nil
			end
			held = true
			return { owner = owner, untilAt = QueueStore.Now() + GLOBAL.LockSeconds }
		end, GLOBAL.LockSeconds)
	end)
	return ok and held
end

function QueueStore.Assign(ticketId: string, assignment: Assignment): boolean
	return (try("Assign", function()
		assignments:SetAsync(ticketId, assignment, GLOBAL.AssignmentSeconds)
	end))
end

function QueueStore.Assignment(ticketId: string): Assignment?
	local ok, value = try("Assignment", function()
		return assignments:GetAsync(ticketId)
	end)
	if not ok or type(value) ~= "table" or type((value :: any).accessCode) ~= "string" then
		return nil
	end
	return value :: any
end

function QueueStore.ClearAssignment(ticketId: string)
	try("ClearAssignment", function()
		assignments:RemoveAsync(ticketId)
	end)
end

function QueueStore.SaveRoster(serverId: string, roster: Roster): boolean
	return (try("SaveRoster", function()
		rosters:SetAsync(serverId, roster, GLOBAL.RosterSeconds)
	end))
end

function QueueStore.Roster(serverId: string): Roster?
	local ok, value = try("Roster", function()
		return rosters:GetAsync(serverId)
	end)
	if not ok or type(value) ~= "table" or type((value :: any).seats) ~= "table" then
		return nil
	end
	return value :: any
end

return QueueStore
