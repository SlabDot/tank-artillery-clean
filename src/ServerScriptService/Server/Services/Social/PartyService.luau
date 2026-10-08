--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Signal = require(ReplicatedStorage.Packages.Signal)
local PartyConfig = require(ReplicatedStorage.Shared.Config.PartyConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local PlayerProfile = require(ServerScriptService.Modules.PlayerProfile)

local PartyState = Packet("PartyState")
local PartyInvite = Packet("PartyInvite")
local PartyRespond = Packet("PartyRespond")
local PartyLeave = Packet("PartyLeave")
local RequestPartyState = Packet("RequestPartyState")
local PartyManage = Packet("PartyManage")
local Notify = Packet("Notify")

type Party = { leader: Player, members: { Player } }
type Batch = { affected: { [Player]: true }, changed: { [Player]: true } }
type Row = { userId: number, name: string }

local log = Log.new("PartyService")

local PartyService = {}

PartyService.Changed = Signal.new()

local partyOf: { [Player]: Party } = {}
-- incoming[target][inviter] = os.clock() at which the invite expires
local incoming: { [Player]: { [Player]: number } } = {}
local lastInviteAt: { [Player]: number } = {}

local function newBatch(): Batch
	return { affected = {}, changed = {} }
end

local function row(player: Player): Row
	return { userId = player.UserId, name = player.DisplayName }
end

local function inMatch(player: Player): boolean
	local RoundService = Loader.RoundService
	return RoundService ~= nil and RoundService:IsInRound(player)
end

local function inGroup(player: Player): boolean
	local party = partyOf[player]
	return party ~= nil and #party.members > 1
end

local function hasOutgoing(inviter: Player): boolean
	for _, invites in incoming do
		if invites[inviter] then
			return true
		end
	end
	return false
end

local function stateFor(player: Player): { [string]: any }
	local party = partyOf[player]
	local members: { Row } = {}
	local sent: { Row } = {}
	if party then
		for _, member in party.members do
			table.insert(members, row(member))
		end
	end
	local isLeader = party ~= nil and party.leader == player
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
	table.sort(invites, function(a, b)
		return a.expiresIn < b.expiresIn
	end)
	if isLeader then
		for target, invitesTo in incoming do
			if invitesTo[player] then
				table.insert(sent, row(target))
			end
		end
	end
	return {
		leaderId = if party then party.leader.UserId else nil,
		isLeader = isLeader,
		maxSize = PartyConfig.MaxSize,
		members = members,
		invites = invites,
		sent = sent,
	}
end

local function push(player: Player)
	if not player.Parent then
		return
	end
	PartyState:FireClient(player, stateFor(player))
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

local function reject(player: Player, text: string)
	notify(player, text, "error")
	push(player)
end

local function dissolveIfLone(party: Party?, batch: Batch)
	if not party or partyOf[party.leader] ~= party then
		return
	end
	if #party.members > 1 or hasOutgoing(party.leader) then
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
end

local function dropIncoming(target: Player, batch: Batch)
	local invites = incoming[target]
	if not invites then
		return
	end
	local inviters: { Player } = {}
	for inviter in invites do
		table.insert(inviters, inviter)
	end
	for _, inviter in inviters do
		dropInvite(target, inviter, batch)
		dissolveIfLone(partyOf[inviter], batch)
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
		local heir = party.members[1]
		if not heir then
			return
		end
		party.leader = heir
	end
	batch.changed[party.leader] = true
	dissolveIfLone(party, batch)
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
	local target = Players:GetPlayerByUserId(data.userId)
	if not target or target == player or not PlayerProfile.IsLoaded(target) then
		reject(player, "That player can't be invited")
		return
	end
	local party = partyOf[player]
	if party and party.leader ~= player then
		reject(player, "Only the party leader can invite")
		return
	end
	if party and #party.members >= PartyConfig.MaxSize then
		reject(player, "Your party is full")
		return
	end
	if inGroup(target) then
		reject(player, `{target.DisplayName} is already in a party`)
		return
	end
	if inMatch(target) then
		reject(player, `{target.DisplayName} is in a match right now`)
		return
	end
	if incoming[target] and incoming[target][player] then
		reject(player, `You already invited {target.DisplayName}`)
		return
	end

	lastInviteAt[player] = now
	local batch = newBatch()
	if not party then
		partyOf[player] = { leader = player, members = { player } }
		batch.changed[player] = true
	end
	local expiresAt = now + PartyConfig.InviteSeconds
	local invites = incoming[target] or {}
	incoming[target] = invites
	invites[player] = expiresAt
	batch.affected[player] = true
	batch.affected[target] = true
	flush(batch)
	notify(player, `Invite sent to {target.DisplayName}`, "success")
	task.delay(PartyConfig.InviteSeconds, expire, target, player, expiresAt)
end

local function onRespond(player: Player, data: any)
	if type(data) ~= "table" or type(data.leaderId) ~= "number" or type(data.accept) ~= "boolean" then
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
	if #party.members >= PartyConfig.MaxSize then
		flush(batch)
		reject(player, "That party is full")
		return
	end
	local own = partyOf[player]
	if own and own ~= party then
		if #own.members > 1 then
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
	dropIncoming(player, batch)
	for _, member in party.members do
		batch.affected[member] = true
	end
	batch.changed[party.leader] = true
	flush(batch)
	notify(inviter, `{player.DisplayName} joined your party`, "success")
end

local function onLeave(player: Player, data: any)
	if not partyOf[player] then
		push(player)
		return
	end
	local batch = newBatch()
	removeMember(player, batch)
	flush(batch)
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

-- The leader's tools: remove a member, hand over the lead, or take back an invite that is still pending.
local function onManage(player: Player, data: any)
	if type(data) ~= "table" or type(data.action) ~= "string" or type(data.userId) ~= "number" then
		return
	end
	local party = partyOf[player]
	if not party or party.leader ~= player then
		reject(player, "Only the party leader can do that")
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
	elseif data.action == "promote" then
		promote(party, target, batch)
		flush(batch)
		notify(target, "You are the party leader now", "success")
	end
end

local function onPlayerRemoving(player: Player)
	local batch = newBatch()
	removeMember(player, batch)
	dropOutgoing(player, batch)
	dropIncoming(player, batch)
	lastInviteAt[player] = nil
	batch.affected[player] = nil
	flush(batch)
end

local function guarded(name: string, handler: (Player, any) -> ()): (Player, any) -> ()
	return function(player: Player, data: any)
		local ok, err = pcall(function()
			handler(player, data)
		end)
		if not ok then
			log:Error("%s failed for %s: %s", name, player.Name, tostring(err))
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

function PartyService:Init() end

function PartyService:Start()
	PartyInvite.OnServerEvent:Connect(guarded("PartyInvite", onInvite))
	PartyRespond.OnServerEvent:Connect(guarded("PartyRespond", onRespond))
	PartyLeave.OnServerEvent:Connect(guarded("PartyLeave", onLeave))
	PartyManage.OnServerEvent:Connect(guarded("PartyManage", onManage))
	PacketGuard.connect(RequestPartyState, "RequestPartyState", PartyConfig.SyncGapSeconds, push)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	PlayerProfile.OnLoaded(push)
end

return PartyService
