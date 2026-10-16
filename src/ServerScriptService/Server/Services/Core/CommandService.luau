--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local AirdropConfig = require("@game/ReplicatedStorage/Shared/Config/Match/AirdropConfig")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local Maps = require("@game/ReplicatedStorage/Shared/Util/Match/Maps")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local LevelConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/LevelConfig")

local NotifyPacket = Packet("Notify", Packet.Any)
-- Commands arrive over a packet because this game uses TextChatService, where
-- Player.Chatted does not fire server-side. A client controller relays "/" chat.
local AdminCommandPacket = Packet("AdminCommand", Packet.Any)
local AdminPreviewPacket = Packet("AdminPreview", Packet.Any)

local ADMINS = GameConfig.Admins or {}
local TESTERS = GameConfig.Testers
local TESTER_COMMANDS: { [string]: boolean } = {}
for _, name in TESTERS.Commands do
	TESTER_COMMANDS[name] = true
end
-- Packet.Any sends a string's length in one byte: a longer string corrupts the whole packet on the client.
local MAX_NOTICE_BYTES = 250
local NOTICE_BREAK = ", "

local CommandService = {}

local DataManager: any

-- Splits `text` into pieces of at most MAX_NOTICE_BYTES, after a ", " where it can, never inside a character.
local function noticePieces(text: string): { string }
	local pieces = {}
	local rest = text
	while #rest > MAX_NOTICE_BYTES do
		local cut = 0
		for _, last in utf8.graphemes(rest) do
			if last > MAX_NOTICE_BYTES then
				break
			end
			cut = last
		end
		local search = 1
		while true do
			local found = string.find(rest, NOTICE_BREAK, search, true)
			local stop = if found then found + #NOTICE_BREAK - 1 else nil
			if not stop or stop > MAX_NOTICE_BYTES then
				break
			end
			cut, search = stop, stop + 1
		end
		table.insert(pieces, string.sub(rest, 1, math.max(cut, 1)))
		rest = string.sub(rest, math.max(cut, 1) + 1)
	end
	table.insert(pieces, rest)
	return pieces
end

local function reply(player: Player, text: string, kind: string?)
	for _, piece in noticePieces(text) do
		pcall(function()
			NotifyPacket:FireClient(player, { text = piece, kind = kind or "info" })
		end)
	end
	print("[CommandService] " .. player.Name .. ": " .. text)
end

-- The only gate that matters: the client panel mirrors it to decide what to show, but every
-- command is re-checked here. In a live server the Admins list is production access.
local function isAdmin(player: Player): boolean
	if RunService:IsStudio() and ADMINS.AllowInStudio then return true end
	for _, id in ipairs(ADMINS.UserIds or {}) do
		if player.UserId == id then return true end
	end
	for _, name in ipairs(ADMINS.Names or {}) do
		if player.Name == name then return true end
	end
	return false
end

-- WatchService asks here, so one check decides who is an admin.
function CommandService:IsAdmin(player: Player): boolean
	return isAdmin(player)
end

local HELP = "Commands: /currency n, /setcurrency n, /reset [name|all] (alias /wipe), /maps, /map name|number|random, "
	.. "/damage n, /heal [n], /armor n, /fuel n, /weapons [n], /unlockweapons [name], /lockweapons [name], /unlockskins [name], /win, /ko, /item id|all [n], /crate id [n], /clearitems, "
	.. "/starter, /firstmatch, /botmatch [ffa|1v1|2v2|3v3|4v4|5v5], /keys n, "
	.. "/boost [minutes], /xpboost [minutes], /xp n, /level n, /unclaim, /quests complete|claim|reset [daily|beginner], /party show [n]|fake [n]|fill|invite|busy|takelead|clear, /lineup, "
	.. "/lootbox on|off|auto [name], /streaklost [n] [reset], /perfect, /errors [clear], "
	.. "/testrange (a target dummy, every weapon, no time limit), /respawn [me], /endtest, "
	.. "/spectate name (watch their match here), /unspectate, "
	.. "/airdrop [weapon|health|armor] [weaponId], /suddendeath, "
	.. "/supply [add n|match n|fill|all|lock [seconds]|unlock|reroll|reset]"

local handlers: { [string]: (player: Player, args: { string }) -> () } = {}

handlers["help"] = function(player)
	if isAdmin(player) then
		reply(player, HELP)
		return
	end
	local list = table.concat(TESTERS.Commands, ", /")
	reply(player, `Commands: /{list} (on your own save; /map changes this server's map)`)
end

handlers["currency"] = function(player, args)
	local n = tonumber(args[1])
	if not n then reply(player, "Usage: /currency <number>", "error") return end
	local Currency = Loader.CurrencyService
	if not Currency then reply(player, "CurrencyService unavailable", "error") return end
	-- Money from nowhere; its own sku so economy averages can exclude it.
	Currency:Grant(player, "Medals", math.floor(n), "Admin")
	reply(player, "Added " .. tostring(math.floor(n)), "success")
end

handlers["setcurrency"] = function(player, args)
	local n = tonumber(args[1])
	if not n then reply(player, "Usage: /setcurrency <number>", "error") return end
	DataManager = DataManager or Loader.DataManager
	if DataManager then DataManager:SetValue(player, "Medals", math.floor(n)) end
	reply(player, "Medals set to " .. tostring(math.floor(n)), "success")
end

local function isTester(player: Player): boolean
	return table.find(TESTERS.UserIds, player.UserId) ~= nil
end

local function resolvePlayer(token: string): Player?
	local low = token:lower()
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Name:lower() == low or p.DisplayName:lower() == low then return p end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Name:lower():sub(1, #low) == low then return p end
	end
	return nil
end

-- The kick is required: the wipe only saves on profile release, and every service still holds
-- state built from the old save. Rejoining re-runs the join path off the defaults.
local function wipeOne(target: Player): (boolean, string?)
	if not target.Parent then return false, "left the server" end
	local ok = DataManager:ResetData(target)
	if not ok then return false, "no profile loaded" end
	target:Kick("Data reset. Rejoin to start fresh!")
	return true
end

local function doReset(player: Player, args: { string })
	DataManager = DataManager or Loader.DataManager
	if not DataManager or typeof(DataManager.ResetData) ~= "function" then
		reply(player, "DataManager:ResetData unavailable", "error")
		return
	end

	local mode = (args and args[1] or ""):lower()
	-- A tester resets only their own save (to replay the tutorial); everyone's, or someone else's, is admin-only.
	if mode ~= "" and not isAdmin(player) then
		reply(player, "You can only reset your own save - type /reset", "error")
		return
	end

	if mode == "all" then
		-- ProfileService writes the defaults over the real save on release, so a typo is unrecoverable.
		if (args[2] or ""):lower() ~= "confirm" then
			reply(player, "This wipes EVERY player in this server. Type: /reset all confirm", "error")
			return
		end
		local targets = Players:GetPlayers()
		reply(player, ("Wiping %d player(s) — everyone gets kicked."):format(#targets), "info")
		task.delay(1, function()
			local done, failed = 0, 0
			for _, t in ipairs(targets) do
				local ok = wipeOne(t)
				if ok then done += 1 else failed += 1 end
			end
			print(("[CommandService] /reset all → %d wiped, %d skipped"):format(done, failed))
		end)
		return
	end

	if mode ~= "" then
		local target = resolvePlayer(mode)
		if not target then
			reply(player, "No player here matching '" .. tostring(args[1]) .. "'", "error")
			return
		end
		reply(player, ("Resetting %s — they'll be kicked."):format(target.Name), "info")
		task.delay(1, function()
			local ok, why = wipeOne(target)
			if not ok then reply(player, ("Reset failed for %s (%s)"):format(target.Name, tostring(why)), "error") end
		end)
		return
	end

	-- Small delay so the Notify reaches the client before the kick.
	reply(player, "Resetting your data — you'll be kicked. Rejoin (or re-Play) for a fresh save.", "info")
	task.delay(1, function()
		local ok, why = wipeOne(player)
		if not ok and player.Parent then
			reply(player, "Reset failed (" .. tostring(why) .. ")", "error")
		end
	end)
end

local function squash(text: string): string
	return (text:lower():gsub("%W", ""))
end

local function mapNames(): { string }
	return if SceneryConfig.TestMap then { SceneryConfig.TestMap } else SceneryConfig.Rotation
end

local function findMap(query: string): string?
	local names = mapNames()
	local index = tonumber(query)
	if index then
		return names[index]
	end
	local wanted = squash(query)
	for _, name in names do
		if squash(name) == wanted then
			return name
		end
	end
	for _, name in names do
		if squash(name):sub(1, #wanted) == wanted then
			return name
		end
	end
	return nil
end

handlers["maps"] = function(player)
	local pinned = Loader.ArenaService:PinnedMap()
	local lines = {}
	for index, name in mapNames() do
		table.insert(lines, ("%d. %s%s"):format(index, name, if name == pinned then " (pinned)" else ""))
	end
	reply(player, "Maps: " .. table.concat(lines, ", ") .. (if pinned then "" else " - random each round"))
end

handlers["map"] = function(player, args)
	local query = table.concat(args, " ")
	if query == "" then
		reply(player, "Usage: /map <name|number|random>; /maps lists them", "error")
		return
	end
	local Arena = Loader.ArenaService
	if squash(query) == "random" then
		Arena:PinMap(nil)
		reply(player, "Map back to random from the next round; this one stays", "success")
		return
	end
	local name = findMap(query)
	if not name then
		reply(player, "No map matching '" .. query .. "'; /maps lists them", "error")
		return
	end
	local match = Loader.RoundService:MatchOf(player)
	Arena:PinMap(name, if match then match.id else nil)
	reply(player, "Now playing " .. name .. " (and every round after); /map random undoes it", "success")
end

-- Test helpers for the match HUD: they change the caller's own tank for this match only and push it to the
-- clients like a real hit would. Nothing is saved.
local function ownTank(player: Player): any
	local Arena = Loader.ArenaService
	local tank = Arena and Arena:TankOf(player)
	if not tank or not tank.alive then
		reply(player, "You need a live tank in a match", "error")
		return nil
	end
	return tank
end

local function sendTank(tank: any)
	Loader.ArenaService:SendTank(tank)
end

handlers["damage"] = function(player, args)
	local amount = tonumber(args[1])
	if not amount or amount <= 0 then reply(player, "Usage: /damage <number>", "error") return end
	local tank = ownTank(player)
	if not tank then return end
	-- Armor soaks first, as in BlastOps; health stops at 1 so a test hit never ends the round.
	local absorbed = math.min(amount, tank.armor)
	tank.armor -= absorbed
	tank.health = math.max(1, tank.health - (amount - absorbed))
	sendTank(tank)
	reply(player, `Took {amount}: armor {tank.armor}, health {tank.health}`, "success")
end

handlers["heal"] = function(player, args)
	local tank = ownTank(player)
	if not tank then return end
	local amount = tonumber(args[1]) or tank.maxHealth
	tank.health = math.clamp(tank.health + math.floor(amount), 1, tank.maxHealth)
	sendTank(tank)
	reply(player, `Health {tank.health}/{tank.maxHealth}`, "success")
end

handlers["armor"] = function(player, args)
	local amount = tonumber(args[1])
	if not amount then reply(player, "Usage: /armor <number>", "error") return end
	local tank = ownTank(player)
	if not tank then return end
	tank.armor = math.max(0, math.floor(amount))
	sendTank(tank)
	reply(player, `Armor {tank.armor}`, "success")
end

handlers["fuel"] = function(player, args)
	local amount = tonumber(args[1])
	if not amount then reply(player, "Usage: /fuel <number>", "error") return end
	local tank = ownTank(player)
	if not tank then return end
	tank.fuel = math.clamp(amount, 0, tank.maxFuel)
	sendTank(tank)
	reply(player, `Fuel {tank.fuel}/{tank.maxFuel}`, "success")
end

handlers["weapons"] = function(player, args)
	local count = math.max(1, math.floor(tonumber(args[1]) or 3))
	local tank = ownTank(player)
	if not tank then return end
	-- TurnService only fires weapons in tank.unlocked, so the test weapons are unlocked for this match too.
	for id, weapon in WeaponConfig.Weapons do
		if weapon.ammo ~= nil then
			tank.ammo[id] = count
			tank.unlocked[id] = true
		end
	end
	sendTank(tank)
	reply(player, `Every weapon x{count} for this match`, "success")
end

-- A jet drops an airdrop crate into your match now: random contents, or the kind asked for (a Weapon crate can be
-- given its weapon).
handlers["airdrop"] = function(player, args)
	local tank = ownTank(player)
	if not tank then return end
	local wanted = if args[1] then string.lower(args[1]) else nil
	local contents: AirdropConfig.Contents? = nil
	for _, kind in AirdropConfig.Order do
		if string.lower(kind) == wanted then
			contents = kind
		end
	end
	if wanted and not contents then
		reply(player, "Usage: /airdrop [weapon|health|armor] [weaponId]", "error")
		return
	end
	local weaponId: string? = nil
	if args[2] then
		for id in WeaponConfig.Weapons do
			if string.lower(id) == string.lower(args[2]) then
				weaponId = id
			end
		end
		if not weaponId then
			reply(player, `No weapon called {args[2]}`, "error")
			return
		end
		contents = "Weapon"
	end
	local crate = Loader.FieldService:DropAirdrop(tank.matchId, contents, weaponId)
	if crate then
		reply(player, `Airdrop incoming: {crate.contents}{if weaponId then " (" .. weaponId .. ")" else ""}`, "success")
	else
		reply(player, "No open ground for a crate right now", "error")
	end
end

-- Starts Sudden Death in your match now (RoundConfig.SuddenDeath), whatever the round.
handlers["suddendeath"] = function(player)
	local tank = ownTank(player)
	if not tank then return end
	if Loader.TurnService:StartSuddenDeath(tank.matchId) then
		reply(player, "Sudden Death!", "success")
	else
		reply(player, "Sudden Death has already begun, or turns have not started yet", "error")
	end
end

-- The weapon test range (BotConfig.TestRange): a duel against a dummy that never shoots, with every weapon refilled
-- each turn and no end until /endtest.
-- A partial name: whole names first, then the start of a user or display name, then anywhere in either.
local function findPlayer(token: string): Player?
	local exact = resolvePlayer(token)
	if exact then return exact end
	local low = token:lower()
	for _, p in ipairs(Players:GetPlayers()) do
		if p.DisplayName:lower():sub(1, #low) == low then return p end
	end
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Name:lower():find(low, 1, true) or p.DisplayName:lower():find(low, 1, true) then return p end
	end
	return nil
end

handlers["spectate"] = function(player, args)
	if not isAdmin(player) then return end
	local token = args[1]
	if not token then reply(player, "Usage: /spectate <name>", "error") return end
	local target = findPlayer(token)
	if not target then reply(player, "No player here matching '" .. token .. "'", "error") return end
	local why = Loader.WatchService:WatchPlayer(player, target)
	if why then reply(player, why, "error") return end
	reply(player, `Watching {target.DisplayName} - /unspectate to stop`, "success")
end

handlers["unspectate"] = function(player)
	if not isAdmin(player) then return end
	if not Loader.WatchService:Stop(player) then reply(player, "You aren't watching a match", "error") return end
	reply(player, "Stopped watching", "success")
end

handlers["testrange"] = function(player)
	if Loader.RoundService:MatchOf(player) then
		reply(player, "Leave your match first", "error")
		return
	end
	if Loader.BotService:StartTestRange(player) then
		reply(player, "Test range: every weapon each turn. /respawn brings the dummy back, /endtest leaves", "success")
	else
		reply(player, "Couldn't start the test range here", "error")
	end
end

local function testMatch(player: Player): any
	local match = Loader.RoundService:MatchOf(player)
	if not match or not Loader.RoundService:IsTestRange(match.id) then
		reply(player, "Only in a /testrange match", "error")
		return nil
	end
	return match
end

-- A tank on ground dug into the void comes back on the nearest solid ground instead.
local function solidX(heights: any, x: number): number
	local floor = ArenaConfig.MinHeight + TankConfig.Fall.OutStuds + 1
	for step = 0, Terrain.Width(heights), 2 do
		for _, candidate in { x + step, x - step } do
			if candidate > 0 and candidate < Terrain.Width(heights) and Terrain.HeightAt(heights, candidate) > floor then
				return candidate
			end
		end
	end
	return x
end

-- Brings the dummy (or, with "me", your own tank) back at full health and armor.
handlers["respawn"] = function(player, args)
	local match = testMatch(player)
	if not match then return end
	local Arena = Loader.ArenaService
	local tank: any = nil
	if args[1] == "me" then
		tank = Arena:TankOf(player)
	else
		for _, other in Arena:Tanks(match.id) do
			if other.bot then
				tank = other
			end
		end
	end
	if not tank then reply(player, "No tank to respawn", "error") return end
	local heights = Arena:Heights(match.id)
	tank.x = solidX(heights, tank.x)
	tank.y = Terrain.HeightAt(heights, tank.x)
	tank.alive = true
	tank.health = tank.maxHealth
	tank.armor = tank.maxArmor
	sendTank(tank)
	Loader.RoundService:Revive(match.id, tank.userId)
	reply(player, `{tank.name} is back at full health`, "success")
end

handlers["endtest"] = function(player)
	local match = testMatch(player)
	if not match then return end
	Loader.RoundService:EndRound(match.id, "Abandoned")
	reply(player, "Test range closed", "success")
end

-- Destroys every enemy tank so the round ends through the normal path and plays the win screen.
handlers["win"] = function(player)
	local tank = ownTank(player)
	if not tank then return end
	local Round = Loader.RoundService
	if Round:GetPhase(tank.matchId) ~= "Active" then
		reply(player, "The match has to be in progress", "error")
		return
	end
	local count = 0
	for _, other in Loader.ArenaService:Tanks(tank.matchId) do
		local victim = other.player
		if other == tank or not other.alive or (victim and Round:AreTeammates(player, victim)) then
			continue
		end
		other.health = 0
		other.alive = false
		sendTank(other)
		if victim then
			GameEvents.TankDestroyed:Fire(victim, nil)
		end
		count += 1
	end
	reply(player, `Destroyed {count} enemy tank(s)`, "success")
end

-- Knocks out the nearest enemy with a real blast from the admin's tank, to see a kill (the boom, the K.O. splash).
handlers["ko"] = function(player)
	local tank = ownTank(player)
	if not tank then return end
	local Round = Loader.RoundService
	if Round:GetPhase(tank.matchId) ~= "Active" then
		reply(player, "The match has to be in progress", "error")
		return
	end
	local nearest, best = nil, math.huge
	for _, other in Loader.ArenaService:Tanks(tank.matchId) do
		local victim = other.player
		if other == tank or not other.alive or (victim and Round:AreTeammates(player, victim)) then
			continue
		end
		local distance = math.abs(other.x - tank.x)
		if distance < best then
			nearest, best = other, distance
		end
	end
	if not nearest then
		reply(player, "No enemy tank left to knock out", "error")
		return
	end
	if not Loader.TurnService:KnockOut(tank, nearest) then
		reply(player, "Wait for the shot in flight to land", "error")
		return
	end
	reply(player, `Knocked out {nearest.name}`, "success")
end

local function itemIds(): string
	local ids = {}
	for id in CrateConfig.Items do
		table.insert(ids, id)
	end
	table.sort(ids)
	return table.concat(ids, ", ")
end

handlers["item"] = function(player, args)
	local query = args[1]
	local count = math.max(1, math.floor(tonumber(args[2]) or 1))
	if not query then
		reply(player, "Usage: /item <id|all> [count]. Ids: " .. itemIds(), "error")
		return
	end
	local Inventory = Loader.InventoryService
	if query:lower() == "all" then
		for id in CrateConfig.Items do
			Inventory:AddItem(player, id, count)
		end
		reply(player, `Added {count} of every item`, "success")
		return
	end
	for id in CrateConfig.Items do
		if id:lower() == query:lower() then
			Inventory:AddItem(player, id, count)
			reply(player, `Added {count} {id}`, "success")
			return
		end
	end
	reply(player, `Unknown item '{query}'. Ids: {itemIds()}`, "error")
end

local function crateIds(): string
	local ids = {}
	for id in CrateConfig.Crates do
		table.insert(ids, id)
	end
	table.sort(ids)
	return `shop crates: {table.concat(ids, ", ")}; items: {itemIds()}`
end

-- Opens a shop crate or an item straight into the reward reveal, free, to test how each one looks. Shop crates roll
-- like a bought one, so an account barred from paid random items needs /lootbox on first.
handlers["crate"] = function(player, args)
	local query = (args[1] or ""):lower()
	local count = math.clamp(math.floor(tonumber(args[2]) or 1), 1, CrateConfig.MaxOpenPerRequest)
	local Crates = Loader.CrateService
	for id in CrateConfig.Crates do
		if id:lower() == query then
			local rewards = Crates:OpenPaid(player, id, count)
			if not rewards then
				reply(player, `{id} didn't open: try /lootbox on`, "error")
				return
			end
			Crates:SendResult(player, id, rewards)
			reply(player, `Opened {count} {id}`, "success")
			return
		end
	end
	for id in CrateConfig.Items do
		if id:lower() == query then
			Loader.InventoryService:AddItem(player, id, count)
			local ok, reason = Crates:OpenItem(player, id, count)
			reply(player, if ok then `Opened {count} {id}` else `{id} didn't open: {reason}`, if ok then "success" else "error")
			return
		end
	end
	reply(player, `Usage: /crate <id> [count]. {crateIds()}`, "error")
end

-- The lobby Supply Drop: /supply alone shows its state; add n Medals, match n (replays a lobby return after a match
-- that paid n), fill the next prize, fill all three,
-- lock [seconds] (the recharge), unlock, reroll the prizes or reset the set.
handlers["supply"] = function(player, args)
	local SupplyDrop = Loader.SupplyDropService
	if not SupplyDrop then reply(player, "SupplyDropService unavailable", "error") return end
	local text, err = SupplyDrop:Admin(player, (args[1] or ""):lower(), tonumber(args[2]))
	if text then reply(player, text, "success") else reply(player, err or "Failed", "error") end
end

handlers["clearitems"] = function(player)
	DataManager = DataManager or Loader.DataManager
	DataManager:SetValue(player, "Items", {})
	reply(player, "Items cleared", "success")
end

handlers["starter"] = function(player)
	DataManager = DataManager or Loader.DataManager
	DataManager:SetValue(player, "StarterRolled", false)
	Loader.CrateService:ShowStarterRolls(player)
	reply(player, "Starter rolls coming up", "success")
end

handlers["firstmatch"] = function(player)
	DataManager = DataManager or Loader.DataManager
	DataManager:SetValue(player, "StarterRolled", false)
	if Loader.MatchmakingService:StartFirstMatch(player) then
		reply(player, "Starting your first match", "success")
	else
		reply(player, "Can't start it right now (leave the queue, or wait for the round to end)", "error")
	end
end

-- Bot ids for /botmatch, clear of the queue's fill bots (-100 down).
local BOT_MATCH_FIRST_ID = -500
local BOT_MATCH_MODES = {
	ffa = "FFA",
	duel = "Duel",
	["1v1"] = "Duel",
	["2v2"] = "Teams",
	["3v3"] = "Teams3",
	["4v4"] = "Teams4",
	["5v5"] = "Teams5",
} :: { [string]: RoundConfig.ModeId }

-- A full match of any mode with bots in every other seat, played as a custom game (no rewards), to see a mode's HUD.
handlers["botmatch"] = function(player, args)
	local mode: RoundConfig.ModeId? = BOT_MATCH_MODES[string.lower(args[1] or "2v2")]
	if not mode then
		reply(player, "Usage: /botmatch ffa|1v1|2v2|3v3|4v4|5v5", "error")
		return
	end
	if Loader.MatchmakingService:IsQueued(player) then
		reply(player, "Leave the queue first", "error")
		return
	end
	local config = RoundConfig.Modes[mode]
	local teams = config.teamSize > 0
	local xp = tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0
	local seats: { any } = { { player = player, team = if teams then 1 else 0 } }
	for index, bot in BotIdentity.Make(config.maxPlayers - 1, (PlayerLevel.FromXp(xp)), BOT_MATCH_FIRST_ID) do
		local team = if not teams then 0 elseif index < config.teamSize then 1 else 2
		table.insert(seats, { bot = bot, team = team })
	end
	if Loader.RoundService:StartMatch(mode, seats, "Custom") then
		reply(player, `Starting a {config.name} with bots`, "success")
	else
		reply(player, "Can't start it right now (wait for the round to end)", "error")
	end
end

handlers["keys"] = function(player, args)
	local n = tonumber(args[1])
	if not n then reply(player, "Usage: /keys <number>", "error") return end
	DataManager = DataManager or Loader.DataManager
	Loader.InventoryService:GrantOne(player, { kind = "Keys", amount = math.floor(n) }, "Admin")
	reply(player, `Added {math.floor(n)} keys`, "success")
end

handlers["boost"] = function(player, args)
	local minutes = tonumber(args[1]) or 10
	Loader.InventoryService:AddCoinBoost(player, math.floor(minutes * 60))
	reply(player, `Medal boost +{minutes} min`, "success")
end

handlers["xpboost"] = function(player, args)
	local minutes = tonumber(args[1]) or 10
	Loader.InventoryService:AddXpBoost(player, math.floor(minutes * 60))
	reply(player, `XP boost +{minutes} min`, "success")
end

handlers["xp"] = function(player, args)
	local n = tonumber(args[1])
	if not n or n <= 0 then reply(player, "Usage: /xp <amount>", "error") return end
	Loader.RewardService:GrantXp(player, math.floor(n))
	reply(player, `+{math.floor(n)} XP`, "success")
end

-- Up plays the level-ups (rewards on the road, the lobby's level-up); down just sets the XP, keeping claims.
handlers["level"] = function(player, args)
	local n = tonumber(args[1])
	if not n then reply(player, "Usage: /level <number>", "error") return end
	local level = math.clamp(math.floor(n), 1, LevelConfig.MaxLevel)
	local current = PlayerLevel.FromXp(tonumber(Loader.DataManager:GetValue(player, "Xp")) or 0)
	if level > current then
		Loader.RewardService:RaiseToLevel(player, level)
	else
		Loader.DataManager:SetValue(player, "Xp", PlayerLevel.XpToReach(level))
	end
	reply(player, `Level {level}`, "success")
end

-- Every level road claim, free and VIP, made claimable again.
handlers["unclaim"] = function(player)
	local data = Loader.DataManager
	local count = 0
	for _, key in { "ClaimedLevelRewards", "ClaimedVipRewards" } do
		local claimed = data:GetValue(player, key)
		if type(claimed) == "table" then
			for level in claimed do
				data:SetValue(player, `{key}.{level}`, nil)
				count += 1
			end
		end
	end
	reply(player, `Unclaimed {count} level reward(s)`, "success")
end

local QUEST_BOARDS: { [string]: string } = { daily = "Daily", beginner = "Beginner" }

handlers["quests"] = function(player, args)
	local action = (args[1] or ""):lower()
	local only = QUEST_BOARDS[(args[2] or ""):lower()]
	if args[2] and not only then
		reply(player, "Board must be daily or beginner", "error")
		return
	end
	local Quests = Loader.QuestService
	local run: ((string) -> ())? = nil
	if action == "complete" then
		run = function(board) Quests:AdminComplete(player, board) end
	elseif action == "claim" then
		run = function(board) Quests:CompleteAll(player, board, true) end
	elseif action == "reset" then
		run = function(board) Quests:AdminReset(player, board) end
	end
	if not run then
		reply(player, "Usage: /quests complete|claim|reset [daily|beginner]", "error")
		return
	end
	local targets: { string } = if only then { only } else { "Daily", "Beginner" }
	for _, board in targets do
		run(board)
	end
	reply(player, `Quests {action}: {only or "all boards"}`, "success")
end

handlers["party"] = function(player, args)
	local Party = Loader.PartyService
	if not Party then reply(player, "PartyService unavailable", "error") return end
	local action = string.lower(args[1] or "")
	reply(player, Party:Simulate(player, action, tonumber(args[2])), "success")
end

local LINEUP_ATTRIBUTE = "ShowLobbyMarkers"

-- Where a lobby marker stands, measured from your tank the way the lobby camera sees it.
local function describeSpot(name: string, part: BasePart, origin: Vector3, right: Vector3, back: Vector3): string
	local offset = part.Position - origin
	local at = part.Position
	return string.format(
		"%s: right %.1f, back %.1f, up %.1f  (world %.1f, %.1f, %.1f)",
		name, offset:Dot(right), offset:Dot(back), offset.Y, at.X, at.Y, at.Z
	)
end

-- Shows the lobby's tank and avatar markers to the caller (LobbyPartyController) and prints where each one stands.
handlers["lineup"] = function(player)
	local shown = player:GetAttribute(LINEUP_ATTRIBUTE) ~= true
	player:SetAttribute(LINEUP_ATTRIBUTE, shown)
	local tank, view = Maps.LobbyPlayerTank(), Maps.LobbyCameraView()
	if not tank or not view then
		reply(player, "Lobby/PlayerTank or Lobby/CameraView is missing", "error")
		return
	end
	local flat = function(v: Vector3): Vector3
		return Vector3.new(v.X, 0, v.Z).Unit
	end
	local right, back = flat(view.CFrame.RightVector), flat(view.CFrame.LookVector)
	local origin = tank.Position
	local lines = { describeSpot("Camera", view, origin, right, back), describeSpot("You (tank)", tank, origin, right, back) }
	local avatar = Maps.LobbyPlayerAvatar()
	if avatar then
		table.insert(lines, describeSpot("You (avatar)", avatar, origin, right, back))
	end
	for index, slot in Maps.LobbyPartySlots() do
		table.insert(lines, describeSpot(`Slot{index} (tank)`, slot, origin, right, back))
		local spot = slot:FindFirstChild("Avatar")
		if spot and spot:IsA("BasePart") then
			table.insert(lines, describeSpot(`Slot{index} (avatar)`, spot, origin, right, back))
		end
	end
	print("[CommandService] lobby lineup:\n  " .. table.concat(lines, "\n  "))
	reply(player, `Lineup markers {if shown then "ON" else "OFF"} - positions printed to the server log (F9)`, "success")
end

-- Forces whether a player sees crates (on) or the crate-free shop (off); auto goes back to PolicyService.
local LOOTBOX_MODES: { [string]: boolean } = { on = true, off = false }

handlers["lootbox"] = function(player, args)
	local mode = string.lower(args[1] or "")
	if mode ~= "auto" and LOOTBOX_MODES[mode] == nil then
		local current = RandomItemPolicy.GetOverride(player)
		local shown = if current == nil then "auto" elseif current then "on" else "off"
		reply(player, `Usage: /lootbox on|off|auto [name] (yours: {shown})`, "error")
		return
	end
	local target = if args[2] then resolvePlayer(args[2]) else player
	if not target then
		reply(player, `No player '{args[2]}'`, "error")
		return
	end
	local forced: boolean? = if mode == "auto" then nil else LOOTBOX_MODES[mode]
	RandomItemPolicy.SetOverride(target, forced)
	local allowed = RandomItemPolicy.IsAllowed(target)
	reply(player, `{target.Name}: loot boxes {mode} ({if allowed then "crates shown" else "crate-free shop"})`, "success")
end

-- Opens the Streak Save popup as if an `n` streak (default 7) was just lost; "reset" also clears today's price steps.
handlers["streaklost"] = function(player, args)
	local lost = math.floor(tonumber(args[1]) or 7)
	local reset = string.lower(args[2] or args[1] or "") == "reset"
	Loader.WinStreakService:SimulateLoss(player, lost, reset)
	reply(player, `Streak Save offered for a {lost} streak{if reset then " (prices reset)" else ""}`, "success")
end

-- Plays the perfect-shot crosshair in the admin's own match, to see how it looks.
handlers["perfect"] = function(player)
	AdminPreviewPacket:FireClient(player, { kind = "perfect" })
	reply(player, "Perfect shot preview", "success")
end

-- The player a save-changing command acts on: the caller, or a named player for an admin.
local function saveTarget(player: Player, args: { string }): Player?
	if not args[1] then
		return player
	end
	if not isAdmin(player) then
		reply(player, "You can only change your own save", "error")
		return nil
	end
	local target = resolvePlayer(args[1])
	if not target then
		reply(player, `No player here called "{args[1]}"`, "error")
	end
	return target
end

-- Saved for good: every weapon not yet unlocked by level or owned goes into OwnedWeapons, on the admin's save or on
-- a named player's.
handlers["unlockweapons"] = function(player, args)
	local target = saveTarget(player, args)
	if not target then
		return
	end
	local count = 0
	for id in WeaponConfig.Weapons do
		if Loader.InventoryService:GrantWeapon(target, id) then
			count += 1
		end
	end
	if target == player then
		reply(player, `Unlocked {count} weapon(s); you now have them all`, "success")
	else
		reply(player, `Unlocked {count} weapon(s) for {target.Name}; they now have them all`, "success")
		reply(target, "An admin unlocked every weapon for you!", "success")
	end
end

-- Saved for good: every skin, explosion and sticker, on the caller's save or (for an admin) a named player's.
handlers["unlockskins"] = function(player, args)
	local target = saveTarget(player, args)
	if not target then
		return
	end
	local inventory = Loader.InventoryService
	local count = 0
	local function grantAll(kind: string, list: { any })
		for _, entry in list do
			if inventory:GrantCosmetic(target, kind, entry.id) then
				count += 1
			end
		end
	end
	grantAll("Skin", SkinConfig.Skins)
	grantAll("Explosion", ExplosionConfig.Explosions)
	grantAll("Sticker", StickerConfig.List)
	inventory:SendInventory(target)
	if target == player then
		reply(player, `Unlocked {count} skin(s), explosion(s) and sticker(s); you now have them all`, "success")
	else
		reply(player, `Unlocked {count} cosmetic(s) for {target.Name}; they now have them all`, "success")
		reply(target, "An admin unlocked every skin, explosion and sticker for you!", "success")
	end
end

-- Takes back every weapon owned outside the level road (bought, won or unlocked by command): what is left is what
-- the level unlocks.
handlers["lockweapons"] = function(player, args)
	local target = saveTarget(player, args)
	if not target then
		return
	end
	local owned = Loader.DataManager:GetValue(target, "OwnedWeapons")
	local count = 0
	if type(owned) == "table" then
		for _ in owned do
			count += 1
		end
	end
	Loader.DataManager:SetValue(target, "OwnedWeapons", {})
	local who = if target == player then "you keep" else `{target.Name} keeps`
	reply(player, `Locked {count} weapon(s); {who} only what the level unlocks`, "success")
end

handlers["reset"] = doReset
handlers["wipe"] = doReset

-- Script errors this server has seen, its own and its players' clients' (ErrorReportService): the list goes to the
-- server log (F9, Server tab), a count to the admin.
handlers["errors"] = function(player, args)
	local reports = Loader.ErrorReportService
	if args[1] == "clear" then
		reports:Clear()
		reply(player, "Error list cleared", "success")
		return
	end
	local server, client = reports:Counts()
	print(`[CommandService] errors seen on this server ({server} server, {client} client), most frequent first:`)
	for _, line in reports:Summary() do
		print("  " .. line)
	end
	reply(player, `{server + client} distinct errors ({server} server, {client} client): see F9 > Server`, "info")
end

-- A command can arrive twice (the AdminCommand packet and Player.Chatted both fire in some chat setups), so the
-- same text from the same player inside this window runs once.
local DUPLICATE_SECONDS = 1
local lastCommand: { [Player]: { text: string, at: number } } = {}

local function onChat(player: Player, message: string)
	if type(message) ~= "string" or message:sub(1, 1) ~= "/" then return end
	local word = (message:match("^/(%S+)") or ""):lower()
	if not isAdmin(player) and not (isTester(player) and TESTER_COMMANDS[word]) then return end
	local last = lastCommand[player]
	local now = os.clock()
	if last and last.text == message and now - last.at < DUPLICATE_SECONDS then return end
	lastCommand[player] = { text = message, at = now }

	local parts = {}
	for token in message:gmatch("%S+") do
		table.insert(parts, token)
	end
	local cmd = parts[1]:sub(2):lower()
	local args = {}
	for i = 2, #parts do
		table.insert(args, parts[i])
	end

	local handler = handlers[cmd]
	if handler then
		local ok, err = pcall(function()
			handler(player, args)
		end)
		if not ok then reply(player, "Command error: " .. tostring(err), "error") end
	end
end

-- An admin joining is logged on the server and told their commands are on, so a live server shows the list works.
local ADMIN_NOTICE_WAIT = 30
local function announceAdmin(player: Player)
	local role = if isAdmin(player) then "admin" else "tester"
	print(`[CommandService] {role} {player.Name} ({player.UserId}) joined; commands enabled`)
	task.spawn(function()
		local giveUp = os.clock() + ADMIN_NOTICE_WAIT
		while player.Parent and player:GetAttribute("DataLoaded") ~= true and os.clock() < giveUp do
			task.wait(0.5)
		end
		if player.Parent then
			local notice = if isAdmin(player) then "Admin commands ON - type /help" else "Tester commands ON - type /help"
			reply(player, notice, "success")
		end
	end)
end

function CommandService:Init()
	DataManager = Loader.DataManager
end

function CommandService:Start()
	AdminCommandPacket.OnServerEvent:Connect(function(player, data)
		if typeof(data) == "table" and type(data.text) == "string" then
			onChat(player, data.text)
		end
	end)

	-- Fallback for legacy chat setups where Player.Chatted still fires.
	local function hook(player: Player)
		player.Chatted:Connect(function(message)
			onChat(player, message)
		end)
		if isAdmin(player) or isTester(player) then
			announceAdmin(player)
		end
	end
	Players.PlayerAdded:Connect(hook)
	for _, player in ipairs(Players:GetPlayers()) do
		hook(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastCommand[player] = nil
	end)
end

return CommandService
