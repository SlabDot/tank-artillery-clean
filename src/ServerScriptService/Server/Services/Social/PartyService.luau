--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local PartyConfig = require("@game/ReplicatedStorage/Shared/Config/Core/PartyConfig")
local SettingsConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SettingsConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")

local PartyState = Packet("PartyState")
local PartyInvite = Packet("PartyInvite")
local PartyRespond = Packet("PartyRespond")
local PartyLeave = Packet("PartyLeave")
local RequestPartyState = Packet("RequestPartyState")
local PartyManage = Packet("PartyManage")
local Notify = Packet("Notify")

-- Simulated lobby players for testing parties alone in Studio (`/party`). They are real Roblox accounts so their
-- headshots load, never queue, and never reach matchmaking: GetGroup returns real players only.
type Ghost = { userId: number, name: string, busy: boolean }
-- `ghostLeader` is a simulated player the real leader handed the lead to, so the panel can be tested as a member.
type Party = { leader: Player, members: { Player }, ghosts: { Ghost }, ghostLeader: Ghost? }
type Batch = { affected: { [Player]: true }, changed: { [Player]: true } }
type Row = { userId: number, name: string, ghost: boolean? }
type Away = { party: Party, partners: { number }, expiresAt: number }

local GHOST_POOL: { { number | string } } = {
	{ 156, "builderman" },
	{ 1, "Roblox" },
	{ 80254, "Stickmasterluke" },
	{ 261, "Shedletsky" },
	{ 2032622, "Merely" },
	{ 13645, "Telamon" },
	{ 2205018, "Seranok" },
	{ 1311, "Games" },
}
local GHOST_REPLY_MIN = 1
local GHOST_REPLY_MAX = 2.5
-- The rest of the time a simulated player declines; some never answer, so an expiring invite can be seen too.
local GHOST_ACCEPT_CHANCE = 0.7
local GHOST_IGNORE_CHANCE = 0.15
-- A party teleported back from a match server lands within a few seconds; whoever isn't here by then is left out.
local RETURN_WAIT_SECONDS = 15

local log = Log.new("PartyService")

local PartyService = {}

PartyService.Changed = Signal.new()

local partyOf: { [Player]: Party } = {}
-- incoming[target][inviter] = os.clock() at which the invite expires
local incoming: { [Player]: { [Player]: number } } = {}
local lastInviteAt: { [Player]: number } = {}
-- refusedUntil[inviter][target] = os.clock() until which `inviter` may not invite `target` again.
local refusedUntil: { [Player]: { [Player]: number } } = {}
-- Members who dropped out of the game, by user id, so a quick rejoin puts them back (PartyConfig.RejoinGraceSeconds).
local away: { [number]: Away } = {}
-- A player left on their own when their only partner dropped out, by the partner's user id, so the pair can re-form.
local lonely: { [Player]: number } = {}
local lobbyGhosts: { Ghost } = {}
-- ghostSent[leader][ghostUserId] = true while a simulated player thinks about an invite
local ghostSent: { [Player]: { [number]: true } } = {}
-- ghostIncoming[target] = the simulated player inviting them and when it expires
local ghostIncoming: { [Player]: { ghost: Ghost, expiresAt: number } } = {}
-- Parties coming back from a match server, keyed by the leader and member list every member must agree on.
local returning: { [string]: { leaderId: number, memberIds: { number }, arrived: { [number]: Player } } } = {}

local function newBatch(): Batch
	return { affected = {}, changed = {} }
end

local function row(player: Player): Row
	return { userId = player.UserId, name = player.DisplayName }
end

local function sizeOf(party: Party): number
	return #party.members + #party.ghosts
end

local function lobbyGhost(userId: number): (Ghost?, number?)
	for index, ghost in lobbyGhosts do
		if ghost.userId == userId then
			return ghost, index
		end
	end
	return nil, nil
end

local function inMatch(player: Player): boolean
	local RoundService = Loader.RoundService
	return RoundService ~= nil and RoundService:IsInRound(player)
end

local function inGroup(player: Player): boolean
	local party = partyOf[player]
	return party ~= nil and sizeOf(party) > 1
end

local function hasOutgoing(inviter: Player): boolean
	for _, invites in incoming do
		if invites[inviter] then
			return true
		end
	end
	local pending = ghostSent[inviter]
	return pending ~= nil and next(pending) ~= nil
end

local function leads(party: Party?, player: Player): boolean
	return party ~= nil and party.leader == player and party.ghostLeader == nil
end

local function stateFor(player: Player): { [string]: any }
	local party = partyOf[player]
	local members: { Row } = {}
	local sent: { Row } = {}
	local leaderId: number? = nil
	if party then
		local ghostLeader = party.ghostLeader
		if ghostLeader then
			table.insert(members, { userId = ghostLeader.userId, name = ghostLeader.name, ghost = true })
		end
		for _, member in party.members do
			table.insert(members, row(member))
		end
		for _, ghost in party.ghosts do
			if ghost ~= ghostLeader then
				table.insert(members, { userId = ghost.userId, name = ghost.name, ghost = true })
			end
		end
		leaderId = if ghostLeader then ghostLeader.userId else party.leader.UserId
	end
	local isLeader = leads(party, player)
	local now = os.clock()
	local invites = {}
	local pending: { [Player]: number } = incoming[player] or {}
	for inviter, expiresAt in pending do
		table.insert(invites, {
			userId = inviter.UserId,
			name = inviter.DisplayName,
			expiresIn = math.max(0, expiresAt - now),
		})
	end
	local fake = ghostIncoming[player]
	if fake then
		table.insert(invites, { userId = fake.ghost.userId, name = fake.ghost.name, expiresIn = math.max(0, fake.expiresAt - now) })
	end
	table.sort(invites, function(a, b)
		return a.expiresIn < b.expiresIn
	end)
	if isLeader then
		for target, invitesTo in incoming do
			if invitesTo[player] then
				table.insert(sent, row(target))
			end
		end
		local pendingGhosts = ghostSent[player]
		if pendingGhosts then
			for userId in pendingGhosts do
				table.insert(sent, { userId = userId, name = "", ghost = true })
			end
		end
	end
	local lobby = {}
	for _, ghost in lobbyGhosts do
		table.insert(lobby, { userId = ghost.userId, name = ghost.name, busy = ghost.busy })
	end
	return {
		leaderId = leaderId,
		isLeader = isLeader,
		maxSize = PartyConfig.MaxSize,
		members = members,
		invites = invites,
		sent = sent,
		ghosts = lobby,
	}
end

local function push(player: Player)
	if not player.Parent then
		return
	end
	PartyState:FireClient(player, stateFor(player))
end

local function pushAll()
	for _, player in Players:GetPlayers() do
		push(player)
	end
end

local function flush(batch: Batch)
	for player in batch.affected do
		push(player)
	end
	for leader in batch.changed do
		PartyService.Changed:Fire(leader)
	end
end

local function notify(player: Player, text: string, kind: string)
	if player.Parent then
		Notify:FireClient(player, { text = text, kind = kind })
	end
end

local function notifyParty(party: Party, except: Player, text: string, kind: string)
	for _, member in party.members do
		if member ~= except then
			notify(member, text, kind)
		end
	end
end

local function refuse(target: Player, inviter: Player)
	local refused = refusedUntil[inviter] or {}
	refusedUntil[inviter] = refused
	refused[target] = os.clock() + PartyConfig.DeclineCooldownSeconds
end

local function refusedFor(inviter: Player, target: Player): number
	local refused = refusedUntil[inviter]
	local untilAt = refused and refused[target]
	return if untilAt then math.max(0, math.ceil(untilAt - os.clock())) else 0
end

local function setting(player: Player, key: string): boolean
	local value = Loader.DataManager:GetValue(player, "Settings." .. key)
	if type(value) == "boolean" then
		return value
	end
	local spec = SettingsConfig.Get(key)
	return spec ~= nil and spec.default
end

-- The target's invite settings (SettingsConfig PartyInvites, FriendsOnlyInvites). Yields for the friend check.
local function blockedBySettings(inviter: Player, target: Player): string?
	if not setting(target, "PartyInvites") then
		return `{target.DisplayName} isn't taking party invites`
	end
	if not setting(target, "FriendsOnlyInvites") then
		return nil
	end
	local ok, friends = pcall(function()
		return target:IsFriendsWithAsync(inviter.UserId)
	end)
	return if ok and friends then nil else `{target.DisplayName} only takes party invites from friends`
end

local function reject(player: Player, text: string)
	notify(player, text, "error")
	push(player)
end

local function releaseGhosts(party: Party)
	for _, ghost in party.ghosts do
		table.insert(lobbyGhosts, ghost)
	end
	table.clear(party.ghosts)
end

local function dissolveIfLone(party: Party?, batch: Batch)
	if not party or partyOf[party.leader] ~= party then
		return
	end
	if sizeOf(party) > 1 or hasOutgoing(party.leader) then
		return
	end
	partyOf[party.leader] = nil
	batch.affected[party.leader] = true
	batch.changed[party.leader] = true
end

local function dropInvite(target: Player, inviter: Player, batch: Batch)
	local invites = incoming[target]
	if not invites or not invites[inviter] then
		return
	end
	invites[inviter] = nil
	if next(invites) == nil then
		incoming[target] = nil
	end
	batch.affected[target] = true
	batch.affected[inviter] = true
end

local function dropOutgoing(inviter: Player, batch: Batch)
	for target in incoming do
		dropInvite(target, inviter, batch)
	end
	if ghostSent[inviter] then
		ghostSent[inviter] = nil
		batch.affected[inviter] = true
	end
end

local function dropIncoming(target: Player, batch: Batch)
	local invites = incoming[target]
	if invites then
		local inviters: { Player } = {}
		for inviter in invites do
			table.insert(inviters, inviter)
		end
		for _, inviter in inviters do
			dropInvite(target, inviter, batch)
			dissolveIfLone(partyOf[inviter], batch)
		end
	end
	if ghostIncoming[target] then
		ghostIncoming[target] = nil
		batch.affected[target] = true
	end
end

local function removeMember(player: Player, batch: Batch)
	local party = partyOf[player]
	if not party then
		return
	end
	partyOf[player] = nil
	local index = table.find(party.members, player)
	if index then
		table.remove(party.members, index)
	end
	batch.affected[player] = true
	for _, member in party.members do
		batch.affected[member] = true
	end
	if party.leader == player then
		dropOutgoing(player, batch)
		batch.changed[player] = true
		party.ghostLeader = nil
		local heir = party.members[1]
		if not heir then
			releaseGhosts(party)
			return
		end
		party.leader = heir
	end
	batch.changed[party.leader] = true
	dissolveIfLone(party, batch)
end

-- Tells the ones who stayed who left, who leads now, and whether that left nobody to party with.
local function announceDeparture(player: Player, party: Party, wasLeader: boolean, how: string)
	local stayed: { Player } = {}
	for _, member in party.members do
		if member ~= player then
			table.insert(stayed, member)
		end
	end
	local alive = #stayed > 0 and partyOf[stayed[1]] == party
	for _, member in stayed do
		if not alive then
			notify(member, `{player.DisplayName} {how} - your party broke up`, "warn")
		elseif wasLeader and member == party.leader then
			notify(member, `{player.DisplayName} {how} - you lead the party now`, "info")
		elseif wasLeader then
			notify(member, `{player.DisplayName} {how} - {party.leader.DisplayName} leads now`, "info")
		else
			notify(member, `{player.DisplayName} {how}`, "info")
		end
	end
end

local function expire(target: Player, inviter: Player, expiresAt: number)
	local invites = incoming[target]
	if not invites or invites[inviter] ~= expiresAt then
		return
	end
	local batch = newBatch()
	dropInvite(target, inviter, batch)
	dissolveIfLone(partyOf[inviter], batch)
	flush(batch)
	refuse(target, inviter)
	notify(inviter, `{target.DisplayName} didn't answer your invite`, "warn")
end

-- The leader's own party, made on the first invite; nil and a reason when they can't invite anyone.
local function leaderParty(player: Player, batch: Batch): (Party?, string?)
	local party = partyOf[player]
	if party and not leads(party, player) then
		return nil, "Only the party leader can invite"
	end
	if party and sizeOf(party) >= PartyConfig.MaxSize then
		return nil, "Your party is full"
	end
	if not party then
		party = { leader = player, members = { player }, ghosts = {} }
		partyOf[player] = party
		lonely[player] = nil
		batch.changed[player] = true
	end
	return party, nil
end

local function whyNotInvite(player: Player, target: Player): string?
	if target == player or not PlayerProfile.IsLoaded(target) then
		return "That player can't be invited"
	end
	local party = partyOf[player]
	if party and not leads(party, player) then
		return "Only the party leader can invite"
	end
	if party and sizeOf(party) >= PartyConfig.MaxSize then
		return "Your party is full"
	end
	if inGroup(target) then
		return `{target.DisplayName} is already in a party`
	end
	if inMatch(target) then
		return `{target.DisplayName} is in a match right now`
	end
	if incoming[target] and incoming[target][player] then
		return `You already invited {target.DisplayName}`
	end
	local wait = refusedFor(player, target)
	if wait > 0 then
		return `{target.DisplayName} said no - you can invite them again in {wait}s`
	end
	return nil
end

local function sendInvite(player: Player, target: Player)
	local batch = newBatch()
	leaderParty(player, batch)
	local expiresAt = os.clock() + PartyConfig.InviteSeconds
	local invites = incoming[target] or {}
	incoming[target] = invites
	invites[player] = expiresAt
	batch.affected[player] = true
	batch.affected[target] = true
	flush(batch)
	task.delay(PartyConfig.InviteSeconds, expire, target, player, expiresAt)
end

local function ghostReplies(leader: Player, ghost: Ghost)
	local pending = ghostSent[leader]
	if not pending or not pending[ghost.userId] then
		return
	end
	pending[ghost.userId] = nil
	local batch = newBatch()
	batch.affected[leader] = true
	local party = partyOf[leader]
	local _, index = lobbyGhost(ghost.userId)
	local accepts = math.random() < GHOST_ACCEPT_CHANCE / (1 - GHOST_IGNORE_CHANCE)
	if accepts and party and leads(party, leader) and index and sizeOf(party) < PartyConfig.MaxSize then
		table.remove(lobbyGhosts, index)
		table.insert(party.ghosts, ghost)
		batch.changed[leader] = true
		for _, member in party.members do
			batch.affected[member] = true
		end
		notify(leader, `{ghost.name} joined your party`, "success")
	else
		notify(leader, `{ghost.name} declined your invite`, "warn")
		dissolveIfLone(party, batch)
	end
	flush(batch)
	pushAll()
end

local function inviteGhost(player: Player, ghost: Ghost)
	if ghost.busy then
		reject(player, `{ghost.name} is in a match right now`)
		return
	end
	local pending = ghostSent[player]
	if pending and pending[ghost.userId] then
		reject(player, `You already invited {ghost.name}`)
		return
	end
	local batch = newBatch()
	local _, why = leaderParty(player, batch)
	if why then
		reject(player, why)
		return
	end
	local waiting: { [number]: true } = pending or {}
	ghostSent[player] = waiting
	waiting[ghost.userId] = true
	batch.affected[player] = true
	flush(batch)
	notify(player, `Invite sent to {ghost.name}`, "success")
	if math.random() < GHOST_IGNORE_CHANCE then
		task.delay(PartyConfig.InviteSeconds, function()
			local still = ghostSent[player]
			if not still or not still[ghost.userId] then
				return
			end
			still[ghost.userId] = nil
			local expired = newBatch()
			expired.affected[player] = true
			dissolveIfLone(partyOf[player], expired)
			flush(expired)
			notify(player, `{ghost.name} didn't answer your invite`, "warn")
		end)
		return
	end
	task.delay(GHOST_REPLY_MIN + math.random() * (GHOST_REPLY_MAX - GHOST_REPLY_MIN), ghostReplies, player, ghost)
end

local function onInvite(player: Player, data: any)
	if type(data) ~= "table" or type(data.userId) ~= "number" then
		return
	end
	if not PlayerProfile.IsLoaded(player) then
		return
	end
	local now = os.clock()
	local last = lastInviteAt[player]
	if last and now - last < PartyConfig.InviteCooldownSeconds then
		reject(player, "Slow down a little")
		return
	end
	local ghost = lobbyGhost(data.userId)
	if ghost then
		lastInviteAt[player] = now
		inviteGhost(player, ghost)
		return
	end
	local target = Players:GetPlayerByUserId(data.userId)
	if not target then
		reject(player, "That player can't be invited")
		return
	end
	lastInviteAt[player] = now
	local why = whyNotInvite(player, target) or blockedBySettings(player, target)
	-- The friend check yields, so whatever it waited on may have changed.
	why = why or (if target.Parent then whyNotInvite(player, target) else "That player can't be invited")
	if why then
		reject(player, why)
		return
	end
	sendInvite(player, target)
	notify(player, `Invite sent to {target.DisplayName}`, "success")
end

local function joinGhostParty(player: Player, ghost: Ghost)
	local _, index = lobbyGhost(ghost.userId)
	local own = partyOf[player]
	if own and sizeOf(own) > 1 then
		reject(player, "Leave your party first")
		return
	end
	if not index then
		reject(player, "That party no longer exists")
		return
	end
	local batch = newBatch()
	local party = own or { leader = player, members = { player }, ghosts = {} }
	partyOf[player] = party
	table.remove(lobbyGhosts, index)
	table.insert(party.ghosts, ghost)
	batch.affected[player] = true
	batch.changed[player] = true
	flush(batch)
	pushAll()
	notify(player, `You joined {ghost.name}'s party`, "success")
end

local function onRespond(player: Player, data: any)
	if type(data) ~= "table" or type(data.leaderId) ~= "number" or type(data.accept) ~= "boolean" then
		return
	end
	local fake = ghostIncoming[player]
	if fake and fake.ghost.userId == data.leaderId then
		ghostIncoming[player] = nil
		if data.accept and os.clock() <= fake.expiresAt then
			joinGhostParty(player, fake.ghost)
		else
			push(player)
		end
		return
	end
	local inviter = Players:GetPlayerByUserId(data.leaderId)
	local invites = incoming[player]
	local expiresAt = if inviter and invites then invites[inviter] else nil
	if not inviter or not expiresAt then
		push(player)
		return
	end

	local batch = newBatch()
	dropInvite(player, inviter, batch)
	if not data.accept or os.clock() > expiresAt then
		dissolveIfLone(partyOf[inviter], batch)
		flush(batch)
		refuse(player, inviter)
		if not data.accept then
			notify(inviter, `{player.DisplayName} declined your invite`, "warn")
		end
		return
	end

	local party = partyOf[inviter]
	if not party or party.leader ~= inviter then
		flush(batch)
		reject(player, "That party no longer exists")
		return
	end
	if sizeOf(party) >= PartyConfig.MaxSize then
		flush(batch)
		reject(player, "That party is full")
		return
	end
	local own = partyOf[player]
	if own and own ~= party then
		if sizeOf(own) > 1 then
			flush(batch)
			reject(player, "Leave your party first")
			return
		end
		dropOutgoing(player, batch)
		partyOf[player] = nil
		batch.changed[player] = true
	end

	table.insert(party.members, player)
	partyOf[player] = party
	lonely[player] = nil
	dropIncoming(player, batch)
	for _, member in party.members do
		batch.affected[member] = true
	end
	batch.changed[party.leader] = true
	flush(batch)
	notify(inviter, `{player.DisplayName} joined your party`, "success")
	for _, member in party.members do
		if member ~= inviter and member ~= player then
			notify(member, `{player.DisplayName} joined the party`, "success")
		end
	end
end

local function onLeave(player: Player, data: any)
	if not partyOf[player] then
		push(player)
		return
	end
	local party = partyOf[player] :: Party
	local wasLeader = party.leader == player
	local batch = newBatch()
	removeMember(player, batch)
	flush(batch)
	pushAll()
	notify(player, "You left the party", "info")
	announceDeparture(player, party, wasLeader, "left the party")
end

-- The leader stays first in `members`: matchmaking reads the first member as the one who queues the party.
local function promote(party: Party, heir: Player, batch: Batch)
	local index = table.find(party.members, heir)
	if not index then
		return
	end
	local previous = party.leader
	dropOutgoing(previous, batch)
	table.remove(party.members, index)
	table.insert(party.members, 1, heir)
	party.leader = heir
	for _, member in party.members do
		batch.affected[member] = true
	end
	batch.changed[previous] = true
	batch.changed[heir] = true
end

local function manageGhost(player: Player, party: Party, action: string, userId: number): boolean
	local pending = ghostSent[player]
	if action == "cancel" and pending and pending[userId] then
		pending[userId] = nil
		local batch = newBatch()
		batch.affected[player] = true
		dissolveIfLone(party, batch)
		flush(batch)
		notify(player, "Invite cancelled", "info")
		return true
	end
	for index, ghost in party.ghosts do
		if ghost.userId ~= userId then
			continue
		end
		if action == "kick" then
			table.remove(party.ghosts, index)
			table.insert(lobbyGhosts, ghost)
			local batch = newBatch()
			batch.changed[player] = true
			for _, member in party.members do
				batch.affected[member] = true
			end
			dissolveIfLone(party, batch)
			flush(batch)
			pushAll()
			notify(player, `Removed {ghost.name} from the party`, "info")
		elseif action == "promote" then
			party.ghostLeader = ghost
			local batch = newBatch()
			dropOutgoing(player, batch)
			batch.affected[player] = true
			batch.changed[player] = true
			for _, member in party.members do
				batch.affected[member] = true
			end
			flush(batch)
			notify(player, `{ghost.name} is the party leader now (/party takelead to get it back)`, "info")
		end
		return true
	end
	return false
end

-- The leader's tools: remove a member, hand over the lead, or take back an invite that is still pending.
local function onManage(player: Player, data: any)
	if type(data) ~= "table" or type(data.action) ~= "string" or type(data.userId) ~= "number" then
		return
	end
	local party = partyOf[player]
	if not party or not leads(party, player) then
		reject(player, "Only the party leader can do that")
		return
	end
	if manageGhost(player, party, data.action, data.userId) then
		return
	end
	local target = Players:GetPlayerByUserId(data.userId)
	if not target or target == player then
		push(player)
		return
	end
	local batch = newBatch()
	if data.action == "cancel" then
		local invites = incoming[target]
		if not invites or not invites[player] then
			push(player)
			return
		end
		dropInvite(target, player, batch)
		dissolveIfLone(party, batch)
		flush(batch)
		notify(player, `Invite to {target.DisplayName} cancelled`, "info")
		return
	end
	if partyOf[target] ~= party then
		push(player)
		return
	end
	if data.action == "kick" then
		removeMember(target, batch)
		flush(batch)
		notify(target, `{player.DisplayName} removed you from the party`, "warn")
		notify(player, `Removed {target.DisplayName} from the party`, "info")
	elseif data.action == "promote" then
		promote(party, target, batch)
		flush(batch)
		notify(target, "You are the party leader now", "success")
		notify(player, `{target.DisplayName} is the party leader now`, "info")
	end
end

-- A friend who joined from a Roblox game invite carries the inviter's id; drop them straight into that party.
local function joinFromInvite(player: Player)
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	local launch = if ok and type(joinData) == "table" then joinData.LaunchData else nil
	if type(launch) ~= "string" or launch == "" then
		return
	end
	local decoded = nil
	pcall(function()
		decoded = HttpService:JSONDecode(launch)
	end)
	local inviterId = if type(decoded) == "table" then tonumber((decoded :: any).partyInviter) else nil
	local inviter = if inviterId then Players:GetPlayerByUserId(inviterId) else nil
	if not inviter or not PlayerProfile.IsLoaded(inviter) then
		return
	end
	-- Launch data is the joiner's to forge; Roblox only lets a player invite friends, so a stranger naming someone in
	-- the server is never let into their party.
	local friends = false
	local checked, err = pcall(function()
		friends = player:IsFriendsWithAsync(inviter.UserId)
	end)
	if not checked then
		log:Warn("IsFriendsWithAsync for a party invite failed: %s; treating them as not friends", tostring(err))
	end
	if not friends or not PlayerProfile.IsLoaded(inviter) then
		return
	end
	local why = whyNotInvite(inviter, player)
	if why then
		log:Info("%s joined from %s's invite but can't join the party: %s", player.Name, inviter.Name, why)
		return
	end
	sendInvite(inviter, player)
	onRespond(player, { leaderId = inviter.UserId, accept = true })
end

local function returnKey(leaderId: number, memberIds: { number }): string
	local sorted = table.clone(memberIds)
	table.sort(sorted)
	return `{leaderId}:{table.concat(sorted, ",")}`
end

local function formReturned(key: string)
	local pending = returning[key]
	returning[key] = nil
	if not pending then
		return
	end
	local leader = pending.arrived[pending.leaderId]
	if not leader or leader.Parent ~= Players or partyOf[leader] then
		return
	end
	local party: Party = { leader = leader, members = { leader }, ghosts = {} }
	for _, userId in pending.memberIds do
		local member = pending.arrived[userId]
		if member and member ~= leader and member.Parent == Players and not partyOf[member] then
			table.insert(party.members, member)
		end
	end
	if #party.members < 2 then
		return
	end
	local batch = newBatch()
	for _, member in party.members do
		partyOf[member] = party
		dropIncoming(member, batch)
		batch.affected[member] = true
		batch.changed[member] = true
	end
	flush(batch)
	notify(leader, "Your party is back together", "success")
end

-- TeleportData passes through the client, so it only counts when every member who arrives tells the same story.
local function rejoinFromMatch(player: Player)
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	local teleport: any = if ok and type(joinData) == "table" then joinData.TeleportData else nil
	local claim = if type(teleport) == "table" then teleport.party else nil
	if type(claim) ~= "table" or type(claim.leader) ~= "number" or type(claim.members) ~= "table" then
		return
	end
	local memberIds: { number } = {}
	local seen: { [number]: true } = {}
	for _, userId in claim.members do
		if type(userId) ~= "number" or seen[userId] or #memberIds >= PartyConfig.MaxSize then
			return
		end
		seen[userId] = true
		table.insert(memberIds, userId)
	end
	if not seen[claim.leader] or not seen[player.UserId] then
		return
	end
	local key = returnKey(claim.leader, memberIds)
	local pending = returning[key]
	if not pending then
		pending = { leaderId = claim.leader, memberIds = memberIds, arrived = {} }
		returning[key] = pending
		task.delay(RETURN_WAIT_SECONDS, formReturned, key)
	end
	pending.arrived[player.UserId] = player
	for _, userId in memberIds do
		if not pending.arrived[userId] then
			return
		end
	end
	formReturned(key)
end

-- The party a dropped member left, if anyone from it is still in it; else, when the member's only partner was left on
-- their own by the drop and has not partied since, a fresh party led by that partner.
local function partyToRejoin(player: Player, record: Away): Party?
	for _, member in record.party.members do
		if partyOf[member] == record.party then
			return record.party
		end
	end
	for _, userId in record.partners do
		local partner = Players:GetPlayerByUserId(userId)
		if partner and not partyOf[partner] and lonely[partner] == player.UserId then
			local party: Party = { leader = partner, members = { partner }, ghosts = {} }
			partyOf[partner] = party
			lonely[partner] = nil
			return party
		end
	end
	return nil
end

local function rejoinAfterDrop(player: Player)
	local record = away[player.UserId]
	away[player.UserId] = nil
	if not record or os.clock() > record.expiresAt or partyOf[player] then
		return
	end
	local party = partyToRejoin(player, record)
	if not party then
		return
	end
	if sizeOf(party) >= PartyConfig.MaxSize then
		notify(player, "Your party filled up while you were away", "warn")
		return
	end
	local batch = newBatch()
	table.insert(party.members, player)
	partyOf[player] = party
	dropIncoming(player, batch)
	for _, member in party.members do
		batch.affected[member] = true
		batch.changed[member] = true
	end
	flush(batch)
	notify(player, "You're back in your party", "success")
	notifyParty(party, player, `{player.DisplayName} is back`, "success")
end

local function onLoaded(player: Player)
	push(player)
	rejoinFromMatch(player)
	joinFromInvite(player)
	rejoinAfterDrop(player)
end

local function rememberAway(player: Player, party: Party)
	local partners: { number } = {}
	for _, member in party.members do
		if member ~= player then
			table.insert(partners, member.UserId)
		end
	end
	if #partners == 0 then
		return
	end
	local record: Away = { party = party, partners = partners, expiresAt = os.clock() + PartyConfig.RejoinGraceSeconds }
	away[player.UserId] = record
	task.delay(PartyConfig.RejoinGraceSeconds, function()
		if away[player.UserId] == record then
			away[player.UserId] = nil
		end
	end)
end

local function onPlayerRemoving(player: Player)
	local party = partyOf[player]
	local wasLeader = party ~= nil and party.leader == player
	local batch = newBatch()
	if party then
		rememberAway(player, party)
	end
	removeMember(player, batch)
	if party then
		for _, member in party.members do
			if not partyOf[member] then
				lonely[member] = player.UserId
			end
		end
		announceDeparture(player, party, wasLeader, "left the game")
	end
	dropOutgoing(player, batch)
	dropIncoming(player, batch)
	lastInviteAt[player] = nil
	ghostSent[player] = nil
	refusedUntil[player] = nil
	for _, refused in refusedUntil do
		refused[player] = nil
	end
	lonely[player] = nil
	batch.affected[player] = nil
	flush(batch)
end

local function guarded(name: string, handler: (Player, any) -> ()): (Player, any) -> ()
	return function(player: Player, data: any)
		local ok, err = pcall(function()
			handler(player, data)
		end)
		if not ok then
			log:Error("%s handler threw: %s; request dropped", name, tostring(err))
		end
	end
end

function PartyService:GetGroup(player: Player): { Player }
	local party = partyOf[player]
	if not party then
		return { player }
	end
	return table.clone(party.members)
end

function PartyService:GetLeader(player: Player): Player?
	local party = partyOf[player]
	return if party then party.leader else nil
end

function PartyService:IsLeader(player: Player): boolean
	local party = partyOf[player]
	return party ~= nil and party.leader == player
end

-- Admin tools for testing alone (CommandService `/party`). Returns the line to show the admin.
function PartyService:Simulate(player: Player, action: string, count: number?): string
	if action == "show" then
		self:Simulate(player, "fake", count or PartyConfig.MaxSize - 1)
		return self:Simulate(player, "fill", 0)
	elseif action == "fake" or action == "add" then
		local added = 0
		for _, entry in GHOST_POOL do
			if added >= (count or 3) then
				break
			end
			local userId, name = entry[1] :: number, entry[2] :: string
			local taken = lobbyGhost(userId) ~= nil or Players:GetPlayerByUserId(userId) ~= nil
			for _, party in partyOf do
				for _, ghost in party.ghosts do
					taken = taken or ghost.userId == userId
				end
			end
			if not taken then
				table.insert(lobbyGhosts, { userId = userId, name = name, busy = false })
				added += 1
			end
		end
		pushAll()
		return `Added {added} simulated player(s) to the lobby`
	elseif action == "clear" then
		table.clear(lobbyGhosts)
		table.clear(ghostSent)
		table.clear(ghostIncoming)
		local batch = newBatch()
		for _, party in partyOf do
			party.ghostLeader = nil
			if #party.ghosts > 0 then
				table.clear(party.ghosts)
				batch.changed[party.leader] = true
				dissolveIfLone(party, batch)
			end
		end
		flush(batch)
		pushAll()
		return "Simulated players removed"
	elseif action == "invite" then
		local ghost = lobbyGhosts[1]
		if not ghost then
			return "No simulated players; /party fake first"
		end
		ghostIncoming[player] = { ghost = ghost, expiresAt = os.clock() + PartyConfig.InviteSeconds }
		push(player)
		return `{ghost.name} invited you`
	elseif action == "busy" then
		local ghost = lobbyGhosts[1]
		if not ghost then
			return "No simulated players; /party fake first"
		end
		ghost.busy = not ghost.busy
		pushAll()
		return `{ghost.name} is {if ghost.busy then "in a match" else "back in the lobby"}`
	elseif action == "takelead" then
		local party = partyOf[player]
		if not party or not party.ghostLeader then
			return "A simulated player isn't leading your party"
		end
		party.ghostLeader = nil
		local batch = newBatch()
		batch.affected[player] = true
		batch.changed[player] = true
		flush(batch)
		return "You lead the party again"
	elseif action == "fill" then
		local batch = newBatch()
		local party, why = leaderParty(player, batch)
		if not party then
			return why or "Can't fill the party"
		end
		local filled = 0
		while sizeOf(party) < PartyConfig.MaxSize and #lobbyGhosts > 0 do
			table.insert(party.ghosts, table.remove(lobbyGhosts, 1) :: Ghost)
			filled += 1
		end
		batch.affected[player] = true
		batch.changed[player] = true
		dissolveIfLone(party, batch)
		flush(batch)
		pushAll()
		return if filled > 0 then `Filled your party with {filled} simulated player(s)` else "No simulated players left; /party fake first"
	end
	return "Usage: /party show [n] | fake [n] | fill | invite | busy | takelead | clear"
end

function PartyService:Init() end

function PartyService:Start()
	PartyInvite.OnServerEvent:Connect(guarded("PartyInvite", onInvite))
	PartyRespond.OnServerEvent:Connect(guarded("PartyRespond", onRespond))
	PartyLeave.OnServerEvent:Connect(guarded("PartyLeave", onLeave))
	PartyManage.OnServerEvent:Connect(guarded("PartyManage", onManage))
	PacketGuard.connect(RequestPartyState, "RequestPartyState", PartyConfig.SyncGapSeconds, push)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	PlayerProfile.OnLoaded(function(player: Player)
		local ok, err = pcall(function()
			onLoaded(player)
		end)
		if not ok then
			log:Error(
				"restoring a joining player's party (rejoin/invite) threw: %s; they may start without their party",
				tostring(err)
			)
		end
	end)
end

return PartyService
