--!strict
local TeleportService = game:GetService("TeleportService")
-- The lobby side of the cross-server queue. MatchmakingService still owns who is queued in this lobby; this
-- publishes each queued party as a ticket, matches the modes its parties wait in (one lobby per mode at a time),
-- and teleports a party to its reserved match server once its ticket is matched. Practice rounds get a match
-- server of their own too, so a lobby never runs a round.
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Matchmaker = require("@game/ServerScriptService/Modules/Match/Matchmaker")
local QueueStore = require("@game/ServerScriptService/Modules/Match/QueueStore")
local Teleporter = require("@game/ServerScriptService/Modules/Match/Teleporter")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local BotConfig = require("@game/ReplicatedStorage/Shared/Config/Match/BotConfig")
local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")

local Notify = Packet("Notify")

local GLOBAL = MatchmakingConfig.Global
-- Queue-fill bots take user ids from here down; BotConfig.UserId (-1) stays the practice duel's.
local FILL_BOT_FIRST_ID = -100
local LAUNCH_HOLD_SECONDS = 30

type Ticket = { id: string, mode: RoundConfig.ModeId, group: { Player }, levels: { number }, queuedAt: number }

local GlobalQueueService = {}

local log = Log.new("GlobalQueueService")
-- This lobby's own queued parties, by ticket id.
local tickets: { [string]: Ticket } = {}
local sizes: { [string]: number? } = {}

local function notify(player: Player, text: string)
	if player.Parent then
		Notify:FireClient(player, { text = text, kind = "warn" })
	end
end

local function ticketIdOf(leader: Player): string
	return `{game.JobId}:{leader.UserId}`
end

local function stored(ticket: Ticket): QueueStore.StoredTicket
	local members = {}
	for _, member in ticket.group do
		table.insert(members, member.UserId)
	end
	return { id = ticket.id, members = members, levels = ticket.levels, jobId = game.JobId, queuedAt = ticket.queuedAt }
end

local function average(levels: { number }): number
	local total = 0
	for _, level in levels do
		total += level
	end
	return if #levels > 0 then total / #levels else 1
end

-- Every seat of a formed match, bots in the empty ones with believable identities around the players' levels.
local function rosterOf(mode: RoundConfig.ModeId, match: Matchmaker.Match, levels: { number }): QueueStore.Roster
	local partyOf: { [number]: number } = {}
	for _, ticket in match.tickets do
		if #ticket.members > 1 then
			for _, userId in ticket.members do
				partyOf[userId] = ticket.members[1]
			end
		end
	end
	local seats = {}
	local botCount = 0
	for _, seat in match.seats do
		table.insert(seats, { userId = seat.userId, team = seat.team, party = partyOf[seat.userId or 0] })
		if not seat.userId then
			botCount += 1
		end
	end
	local bots = BotIdentity.Make(botCount, average(levels), FILL_BOT_FIRST_ID)
	local next = 1
	for _, seat in seats do
		if not seat.userId then
			seat.bot = bots[next]
			next += 1
		end
	end
	return { mode = mode, seats = seats }
end

-- Reserves the match server and files its roster, then tells each matched ticket where to go. If the server
-- cannot be reserved, the tickets go back in the queue as they were.
local function launch(mode: RoundConfig.ModeId, match: Matchmaker.Match, byId: { [string]: QueueStore.StoredTicket })
	local accessCode, serverId = Teleporter.Reserve()
	local levels = {}
	for _, ticket in match.tickets do
		local entry = byId[ticket.id]
		for _, level in if entry then entry.levels else {} do
			table.insert(levels, level)
		end
	end
	if not accessCode or not serverId or not QueueStore.SaveRoster(serverId, rosterOf(mode, match, levels)) then
		for _, ticket in match.tickets do
			local entry = byId[ticket.id]
			if entry then
				QueueStore.Put(mode, entry)
			end
		end
		return
	end
	for _, ticket in match.tickets do
		QueueStore.Assign(ticket.id, { accessCode = accessCode, mode = mode })
	end
	log:Info("matched a %s game of %d seat(s) into server %s", mode, #match.seats, serverId)
end

-- Forms every match the shared queue for `mode` allows right now; matched tickets leave the queue at once so no
-- other lobby can take them.
local function matchMode(mode: RoundConfig.ModeId)
	local list = QueueStore.List(mode)
	local byId: { [string]: QueueStore.StoredTicket } = {}
	for _, entry in list do
		byId[entry.id] = entry
	end
	while true do
		local open: { Matchmaker.Ticket } = {}
		for _, entry in list do
			if byId[entry.id] then
				table.insert(open, { id = entry.id, members = entry.members, queuedAt = entry.queuedAt })
			end
		end
		local match = Matchmaker.Form(mode, open, QueueStore.Now(), MatchmakingConfig.BotFillSeconds)
		if not match then
			return
		end
		local claimed: { [string]: QueueStore.StoredTicket } = {}
		for _, ticket in match.tickets do
			claimed[ticket.id] = byId[ticket.id]
			byId[ticket.id] = nil
			QueueStore.Remove(mode, ticket.id)
		end
		task.spawn(launch, mode, match, claimed)
	end
end

-- Sends a matched party to its match server; a party that changed or emptied since queuing is simply dropped.
local function collect(ticket: Ticket)
	local assignment = QueueStore.Assignment(ticket.id)
	if not assignment or tickets[ticket.id] ~= ticket then
		return
	end
	tickets[ticket.id] = nil
	QueueStore.ClearAssignment(ticket.id)
	local leader = ticket.group[1]
	Loader.MatchmakingService:Remove(leader, "Matched")
	for _, member in ticket.group do
		GameEvents.MatchFound:Fire(member)
	end
	if not Teleporter.ToMatch(ticket.group, assignment.accessCode, Loader.FunnelService:Carry(ticket.group)) then
		for _, member in ticket.group do
			notify(member, "Couldn't reach your match - please queue again")
		end
	end
end

function GlobalQueueService:Enabled(): boolean
	return ServerRole.UsesGlobalQueue()
end

-- Called by MatchmakingService when a party queues in this lobby.
function GlobalQueueService:Publish(group: { Player }, mode: RoundConfig.ModeId)
	local leader = group[1]
	if not leader then
		return
	end
	local levels = {}
	for _, member in group do
		local xp = tonumber(Loader.DataManager:GetValue(member, "Xp")) or 0
		table.insert(levels, (PlayerLevel.FromXp(xp)))
	end
	local ticket: Ticket =
		{ id = ticketIdOf(leader), mode = mode, group = table.clone(group), levels = levels, queuedAt = QueueStore.Now() }
	tickets[ticket.id] = ticket
	task.spawn(QueueStore.Put, mode, stored(ticket))
end

-- Called by MatchmakingService when a party leaves the queue in this lobby.
function GlobalQueueService:Withdraw(leader: Player)
	local id = ticketIdOf(leader)
	local ticket = tickets[id]
	if not ticket then
		return
	end
	tickets[id] = nil
	task.spawn(QueueStore.Remove, ticket.mode, id)
end

-- Parties queued for each mode across every lobby, as last read; nil until read.
function GlobalQueueService:Size(mode: RoundConfig.ModeId): number?
	return sizes[mode]
end

-- A local match formed in a lobby that already runs all the matches it may (MatchmakingConfig.MaxLocalMatches)
-- goes to a match server of its own instead of waiting. `seats` are the formed seats: players (with their party
-- leader's user id, so a party goes home together) and bots. `kind` is the practice kind of a party's VS BOTS match.
function GlobalQueueService:LaunchLocal(mode: RoundConfig.ModeId, seats: { any }, kind: string?): boolean
	if not self:Enabled() then
		return false
	end
	local players: { Player } = {}
	local rosterSeats: { any } = {}
	for _, seat in seats do
		local player: Player? = seat.player
		if player then
			table.insert(players, player)
			table.insert(rosterSeats, { userId = player.UserId, team = seat.team, party = seat.party })
		elseif seat.bot then
			table.insert(rosterSeats, { team = seat.team, bot = seat.bot })
		end
	end
	task.spawn(function()
		local accessCode, serverId = Teleporter.Reserve()
		local roster: QueueStore.Roster = { mode = mode, kind = kind, seats = rosterSeats }
		if not accessCode or not serverId or not QueueStore.SaveRoster(serverId, roster) then
			for _, player in players do
				notify(player, "Couldn't start your match - please queue again")
			end
			return
		end
		if not Teleporter.ToMatch(players, accessCode, Loader.FunnelService:Carry(players)) then
			for _, player in players do
				notify(player, "Couldn't reach your match - please queue again")
			end
		end
	end)
	return true
end

-- Training Camp and Practice Duels get a match server of their own, like any match.
-- One server reservation in flight per player: each launch spends the experience-wide MemoryStore and ReserveServer
-- budget, so a flood of start requests must not turn into a flood of reservations. A failure clears it at once; a
-- teleport under way keeps it until the player has gone, or LAUNCH_HOLD_SECONDS in case the teleport never lands.
local launching: { [Player]: boolean } = {}

local function launchOwn(
	player: Player,
	roster: QueueStore.Roster,
	reserveFailed: string,
	teleportFailed: string
): boolean
	if launching[player] then
		return false
	end
	launching[player] = true
	task.spawn(function()
		local ok, sent = pcall(function(): boolean
			local accessCode, serverId = Teleporter.Reserve()
			if not accessCode or not serverId or not QueueStore.SaveRoster(serverId, roster) then
				notify(player, reserveFailed)
				return false
			end
			if not Teleporter.ToMatch({ player }, accessCode) then
				notify(player, teleportFailed)
				return false
			end
			return true
		end)
		if not ok then
			log:Error("launching %s's practice match failed: %s", player.Name, tostring(sent))
		elseif sent then
			task.wait(LAUNCH_HOLD_SECONDS)
		end
		launching[player] = nil
	end)
	return true
end

function GlobalQueueService:StartPractice(player: Player, kind: string): boolean
	local roster: QueueStore.Roster
	if kind == "Bot" then
		roster = {
			mode = BotConfig.Mode,
			kind = "Bot",
			seats = { { userId = player.UserId, team = 0 }, { team = 0, bot = Loader.BotService:TrainingBot() } },
		}
	elseif kind == "First" then
		roster = {
			mode = BotConfig.Mode,
			kind = "First",
			seats = { { userId = player.UserId, team = 0 }, { team = 0, bot = Loader.BotService:RookieBot() } },
		}
	elseif kind == "Solo" then
		roster = { mode = RoundConfig.DefaultMode, kind = "Solo", seats = { { userId = player.UserId, team = 0 } } }
	else
		return false
	end
	return launchOwn(player, roster, "Couldn't start practice right now - please try again",
		"Couldn't reach your practice round - please try again")
end

-- A Campaign or Daily Challenge stage gets a match server of its own too; the roster names the stage.
function GlobalQueueService:StartStage(player: Player, stage: StageConfig.Stage): boolean
	local seats = {}
	for _, seat in Loader.BotService:StageSeats(stage, nil) do
		table.insert(seats, if seat.bot then { team = seat.team, bot = seat.bot } else { userId = player.UserId, team = seat.team })
	end
	local roster: QueueStore.Roster = { mode = stage.mode, kind = "Stage", stage = stage.id, seats = seats }
	return launchOwn(player, roster, "Couldn't start the stage right now - please try again",
		"Couldn't reach your stage - please try again")
end

function GlobalQueueService:Init() end

function GlobalQueueService:Start()
	if not self:Enabled() then
		return
	end
	-- A teleport can fail after it has started (TeleportAsync already returned): say so, and let them try again.
	TeleportService.TeleportInitFailed:Connect(function(player: Player)
		launching[player] = nil
		notify(player, "Couldn't reach the match - please try again")
	end)
	Players.PlayerRemoving:Connect(function(player)
		launching[player] = nil
		self:Withdraw(player)
	end)

	-- Keeps this lobby's tickets alive in the shared queue.
	task.spawn(function()
		while true do
			task.wait(GLOBAL.TicketRefreshSeconds)
			for _, ticket in table.clone(tickets) do
				QueueStore.Put(ticket.mode, stored(ticket))
			end
		end
	end)
	-- Matches the modes this lobby's parties wait in. Only a lobby with someone waiting needs to match.
	task.spawn(function()
		while true do
			task.wait(GLOBAL.MatchSeconds)
			local modes: { [RoundConfig.ModeId]: boolean } = {}
			for _, ticket in tickets do
				modes[ticket.mode] = true
			end
			for mode in modes do
				if QueueStore.Lock(mode, game.JobId) then
					matchMode(mode)
				end
			end
		end
	end)
	task.spawn(function()
		while true do
			task.wait(GLOBAL.AssignmentPollSeconds)
			for _, ticket in table.clone(tickets) do
				task.spawn(collect, ticket)
			end
		end
	end)
	task.spawn(function()
		while true do
			for _, mode in RoundConfig.ModeOrder do
				sizes[mode] = QueueStore.Size(mode)
			end
			task.wait(GLOBAL.SizeSeconds)
		end
	end)
	log:Info("cross-server queue on (lobby %s)", game.JobId)
end

return GlobalQueueService
