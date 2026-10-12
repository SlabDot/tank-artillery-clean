--!strict
-- Forms matches from queue tickets. Pure, so the same rules run on one server's own queue and on the shared
-- cross-server queue.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoundConfig = require(ReplicatedStorage.Shared.Config.Match.RoundConfig)

-- A party (or a lone player) queued together; `members` are user ids, leader first.
export type Ticket = { id: string, members: { number }, queuedAt: number }
-- A seat holds a queued player, or a bot when it has no user id. `team` is 0 outside team modes.
export type Seat = { userId: number?, team: number }
export type Match = { mode: RoundConfig.ModeId, tickets: { Ticket }, seats: { Seat } }

local Matchmaker = {}

-- Packs whole tickets onto two teams of `teamSize`, largest first, so parties always share a team; tickets of the
-- same size are shuffled first so lone players land on random teams. Nil when they cannot fit.
local function packTeams(tickets: { Ticket }, teamSize: number): { { number } }?
	local order = table.clone(tickets)
	for index = #order, 2, -1 do
		local swap = math.random(index)
		order[index], order[swap] = order[swap], order[index]
	end
	table.sort(order, function(a, b)
		return #a.members > #b.members
	end)
	local teams: { { number } } = { {}, {} }
	for _, ticket in order do
		local size = #ticket.members
		local target = if #teams[1] <= #teams[2] then teams[1] else teams[2]
		if #target + size > teamSize then
			target = if target == teams[1] then teams[2] else teams[1]
		end
		if #target + size > teamSize then
			return nil
		end
		table.move(ticket.members, 1, size, #target + 1, target)
	end
	return teams
end

-- Whether `tickets` can all be seated in `mode`.
function Matchmaker.Fits(mode: RoundConfig.ModeId, tickets: { Ticket }): boolean
	local config = RoundConfig.Modes[mode]
	local count = 0
	for _, ticket in tickets do
		count += #ticket.members
	end
	if count > config.maxPlayers then
		return false
	end
	return config.teamSize == 0 or packTeams(tickets, config.teamSize) ~= nil
end

-- The match to start now for `mode` from `tickets` (oldest first): a full match at once, or, once the oldest has
-- waited `botAfter` seconds, whoever fits with bots in the empty seats. Nil while it should keep waiting.
function Matchmaker.Form(mode: RoundConfig.ModeId, tickets: { Ticket }, now: number, botAfter: number): Match?
	local config = RoundConfig.Modes[mode]
	local chosen: { Ticket } = {}
	local count = 0
	for _, ticket in tickets do
		local trial = table.clone(chosen)
		table.insert(trial, ticket)
		if Matchmaker.Fits(mode, trial) then
			chosen = trial
			count += #ticket.members
		end
		if count == config.maxPlayers then
			break
		end
	end
	local oldest = chosen[1]
	if not oldest or (count < config.maxPlayers and now - oldest.queuedAt < botAfter) then
		return nil
	end
	return { mode = mode, tickets = chosen, seats = Matchmaker.Seat(mode, chosen) }
end

-- Every seat of `mode` filled from `tickets`, bots in the rest: team 1 then team 2 in team modes.
function Matchmaker.Seat(mode: RoundConfig.ModeId, tickets: { Ticket }): { Seat }
	local config = RoundConfig.Modes[mode]
	local seats: { Seat } = {}
	if config.teamSize == 0 then
		for _, ticket in tickets do
			for _, userId in ticket.members do
				table.insert(seats, { userId = userId, team = 0 })
			end
		end
		for _ = #seats + 1, config.maxPlayers do
			table.insert(seats, { team = 0 })
		end
		return seats
	end
	local teams = packTeams(tickets, config.teamSize) or { {}, {} }
	for team, members in teams do
		for _, userId in members do
			table.insert(seats, { userId = userId, team = team })
		end
		for _ = #members + 1, config.teamSize do
			table.insert(seats, { team = team })
		end
	end
	return seats
end

-- Seconds until `Form` would fill the oldest ticket's match with bots; nil with nobody queued.
function Matchmaker.BotFillIn(tickets: { Ticket }, now: number, botAfter: number): number?
	local oldest = tickets[1]
	return if oldest then math.max(0, botAfter - (now - oldest.queuedAt)) else nil
end

return Matchmaker
