--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local SpectateConfig = require("@game/ReplicatedStorage/Shared/Config/Match/SpectateConfig")

local WatchMatch = Packet("WatchMatch")
local StopWatching = Packet("StopWatching")
local RequestWatchSync = Packet("RequestWatchSync")
local RequestWatchList = Packet("RequestWatchList")
local WatchList = Packet("WatchList")
local RequestAdminPlayers = Packet("RequestAdminPlayers")
local AdminPlayers = Packet("AdminPlayers")
local Notify = Packet("Notify")

local ROOM_ATTRIBUTE = "RoomId"
local CONTROLLED_ATTRIBUTE = "ControlledTank"
local MAX_LISTED_NAMES = 4
local SYNC_GAP = 1

-- Watching a match on this server without playing in it: who may watch which match, the PLAY HERE list of games in
-- progress, and the admins' spectate tools. RoundService keeps the watchers and sends them the match's packets.
local WatchService = {}

local log = Log.new("WatchService")
local friendsOf: { [Player]: { [number]: boolean } } = {}

local function tell(player: Player, text: string)
	Notify:FireClient(player, { text = text, kind = "warn" })
end

local function isAdmin(player: Player): boolean
	local commands = Loader.CommandService
	return commands ~= nil and commands:IsAdmin(player)
end

local function isFriend(player: Player, other: Player): boolean
	local known = friendsOf[player]
	if not known then
		known = {}
		friendsOf[player] = known
	end
	local cached = known[other.UserId]
	if cached ~= nil then
		return cached
	end
	local ok, result = pcall(function()
		return player:IsFriendsWithAsync(other.UserId)
	end)
	if not ok then
		log:Warn("IsFriendsWithAsync for watching a friend failed: %s; treating them as not friends", tostring(result))
		return false
	end
	known[other.UserId] = result == true
	return result == true
end

local function playersOf(match: any): { Player }
	local list = {}
	for player in match.players do
		table.insert(list, player)
	end
	return list
end

-- Why `player` may not watch `match` under the limits in SpectateConfig; nil when they may.
local function refusal(player: Player, match: any): string?
	if not SpectateConfig.Enabled then
		return "Watching games is turned off"
	end
	local kind = match.practice or "Real"
	if SpectateConfig.Watchable[kind] ~= true then
		return "That game can't be watched"
	end
	if Loader.RoundService:IsTestRange(match.id) and not SpectateConfig.TestRange then
		return "That game can't be watched"
	end
	if #Loader.RoundService:Watchers(match.id) >= SpectateConfig.MaxWatchersPerMatch then
		return "That game has as many watchers as it can take"
	end
	if match.practice == "Custom" and Loader.RoomService:IsFriendsOnly(match.id) then
		if not SpectateConfig.FriendsOnlyByFriends then
			return "That game is friends only"
		end
		for _, other in playersOf(match) do
			if other.Parent and isFriend(player, other) then
				return nil
			end
		end
		return "Only friends of its players can watch that game"
	end
	return nil
end

-- Why `player` can't start watching from where they are; an admin is taken out of a queue or game room instead.
local function busy(player: Player, admin: boolean): string?
	if Loader.RoundService:MatchOf(player) then
		return "You're in a match"
	end
	local matchmaking = Loader.MatchmakingService
	local queued = matchmaking:IsQueued(player)
	local inRoom = player:GetAttribute(ROOM_ATTRIBUTE) ~= nil
	if admin then
		if queued then
			matchmaking:Remove(player, "Cancelled")
		end
		if inRoom then
			Loader.RoomService:Leave(player)
		end
		return nil
	end
	if queued then
		return "Leave the queue first"
	end
	if inRoom then
		return "Leave your game first"
	end
	return nil
end

local function watchable(match: any?): boolean
	return match ~= nil and (match.phase == "Countdown" or match.phase == "Active")
end

-- Starts `player` watching `match`, its camera opening on `follow`'s tank. Returns why not, or nil once watching.
local function begin(player: Player, match: any?, admin: boolean, follow: number?): string?
	if not watchable(match) then
		return "That game isn't being played any more"
	end
	-- Their own wreck would make the arena treat them as a destroyed player rather than a watcher.
	if match.players[player] then
		return "You played in that game"
	end
	local why = busy(player, admin) or (if admin then nil else refusal(player, match))
	if why then
		return why
	end
	if not Loader.RoundService:Watch(player, match.id, follow) then
		return "Couldn't watch that game"
	end
	Loader.ArenaService:SendState(player, match.id)
	log:Info("%s watches match %d%s", player.Name, match.id, if admin then " (admin)" else "")
	return nil
end

local function tankIdOf(target: Player): number
	local controlled = target:GetAttribute(CONTROLLED_ATTRIBUTE)
	return if type(controlled) == "number" then controlled else target.UserId
end

-- An admin watches the match `target` is playing in, the camera following `target`'s tank. Returns why not, or nil.
function WatchService:WatchPlayer(admin: Player, target: Player): string?
	if not isAdmin(admin) then
		return "Admins only"
	end
	if target == admin then
		return "You can't watch yourself"
	end
	local match = Loader.RoundService:MatchOf(target)
	if not match then
		return `{target.DisplayName} isn't in a match on this server`
	end
	return begin(admin, match, true, tankIdOf(target))
end

function WatchService:Stop(player: Player): boolean
	return Loader.RoundService:StopWatching(player)
end

local function namesOf(match: any): ({ string }, { number }, number, number)
	local names, userIds = {}, {}
	local total, alive = 0, 0
	for player, entry in match.players do
		total += 1
		alive += if entry.status == "Alive" then 1 else 0
		if #names < MAX_LISTED_NAMES then
			table.insert(names, string.sub(player.DisplayName, 1, 32))
			table.insert(userIds, player.UserId)
		end
	end
	for _, bot in match.bots do
		total += 1
		alive += if bot.status == "Alive" then 1 else 0
		if #names < MAX_LISTED_NAMES and not bot.standIn then
			table.insert(names, string.sub(bot.proxy.DisplayName, 1, 32))
			table.insert(userIds, bot.proxy.UserId)
		end
	end
	return names, userIds, total, alive
end

local function listFor(player: Player): { [string]: any }
	local games = {}
	for _, match in Loader.RoundService:Matches() do
		if not watchable(match) or match.players[player] or refusal(player, match) then
			continue
		end
		local names, userIds, total, alive = namesOf(match)
		table.insert(games, {
			matchId = match.id,
			mode = match.mode,
			practice = match.practice,
			players = total,
			alive = alive,
			names = names,
			userIds = userIds,
		})
	end
	table.sort(games, function(a, b)
		return a.matchId < b.matchId
	end)
	return { games = games }
end

local function sendList(player: Player)
	if player.Parent then
		WatchList:FireClient(player, listFor(player))
	end
end

-- Everyone in the lobby gets a fresh list when a game starts or ends, so PLAY HERE never offers one long gone.
local function pushLists()
	for _, player in Players:GetPlayers() do
		if not Loader.RoundService:MatchOf(player) then
			task.spawn(sendList, player)
		end
	end
end

local function adminRows(): { [string]: any }
	local rows = {}
	for _, player in Players:GetPlayers() do
		local match = Loader.RoundService:MatchOf(player)
		local watched = Loader.RoundService:WatchedMatch(player)
		table.insert(rows, {
			userId = player.UserId,
			name = string.sub(player.DisplayName, 1, 32),
			matchId = if match then match.id else nil,
			mode = if match then match.mode else nil,
			practice = if match then match.practice else nil,
			status = if match then Loader.RoundService:GetStatus(player, match.id) else nil,
			watching = if watched then watched.id else nil,
		})
	end
	return { players = rows }
end

local function onWatch(player: Player, data: any)
	if type(data) ~= "table" or not PacketGuard.allow(player, "WatchMatch", SpectateConfig.RequestGap) then
		return
	end
	local why: string?
	if type(data.userId) == "number" then
		local target = Players:GetPlayerByUserId(data.userId)
		why = if target then WatchService:WatchPlayer(player, target) else "That player has left"
	elseif type(data.matchId) == "number" then
		why = begin(player, Loader.RoundService:Get(data.matchId), isAdmin(player), nil)
	else
		return
	end
	if why then
		tell(player, why)
		sendList(player)
	end
end

local function onSync(player: Player)
	local match = Loader.RoundService:WatchedMatch(player)
	if not match then
		return
	end
	Loader.TurnService:SendState(player, match.id)
	Loader.FieldService:SendState(player, match.id)
	Loader.MatchStatsService:SendState(player, match.id)
end

local function hookPlayer(player: Player)
	player:GetAttributeChangedSignal(ROOM_ATTRIBUTE):Connect(function()
		if player:GetAttribute(ROOM_ATTRIBUTE) ~= nil then
			Loader.RoundService:StopWatching(player)
		end
	end)
end

function WatchService:Init() end

function WatchService:Start()
	WatchMatch.OnServerEvent:Connect(function(player: Player, data: any)
		task.spawn(onWatch, player, data)
	end)
	StopWatching.OnServerEvent:Connect(function(player: Player)
		Loader.RoundService:StopWatching(player)
	end)
	PacketGuard.connect(RequestWatchSync, "RequestWatchSync", SYNC_GAP, onSync)
	PacketGuard.connect(RequestWatchList, "RequestWatchList", SpectateConfig.ListGap, function(player)
		task.spawn(sendList, player)
	end)
	PacketGuard.connect(RequestAdminPlayers, "RequestAdminPlayers", SpectateConfig.AdminListGap, function(player)
		if isAdmin(player) then
			AdminPlayers:FireClient(player, adminRows())
		end
	end)

	GameEvents.QueueJoined:Connect(function(player: Player)
		Loader.RoundService:StopWatching(player)
	end)
	GameEvents.RoundStarted:Connect(pushLists)
	GameEvents.MatchClosed:Connect(pushLists)

	Players.PlayerAdded:Connect(hookPlayer)
	for _, player in Players:GetPlayers() do
		hookPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		friendsOf[player] = nil
		for _, known in friendsOf do
			known[player.UserId] = nil
		end
	end)
end

return WatchService
