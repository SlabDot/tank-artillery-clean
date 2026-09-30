--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local NotifyPacket = Packet("Notify", Packet.Any)
-- Commands arrive over a packet because this game uses TextChatService, where
-- Player.Chatted does not fire server-side. A client controller relays "/" chat.
local AdminCommandPacket = Packet("AdminCommand", Packet.Any)

local ADMINS = GameConfig.Admins or {}

local CommandService = {}

local DataManager: any

local function reply(player: Player, text: string, kind: string?)
	pcall(function()
		NotifyPacket:FireClient(player, { text = text, kind = kind or "info" })
	end)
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

local HELP = "Commands: /currency n, /setcurrency n, /reset [name|all] (alias /wipe)"

local handlers: { [string]: (player: Player, args: { string }) -> () } = {}

handlers["help"] = function(player)
	reply(player, HELP)
end

handlers["currency"] = function(player, args)
	local n = tonumber(args[1])
	if not n then reply(player, "Usage: /currency <number>", "error") return end
	local Currency = Loader.CurrencyService
	if not Currency then reply(player, "CurrencyService unavailable", "error") return end
	Currency:Grant(player, "Currency", math.floor(n), "Admin")
	-- Money from nowhere; its own sku so economy averages can exclude it.
	do
		local Analytics = Loader.AnalyticsService
		if Analytics then
			pcall(function() Analytics:LogCurrencySource(player, math.floor(n), "Admin") end)
		end
	end
	reply(player, "Added " .. tostring(math.floor(n)), "success")
end

handlers["setcurrency"] = function(player, args)
	local n = tonumber(args[1])
	if not n then reply(player, "Usage: /setcurrency <number>", "error") return end
	DataManager = DataManager or Loader.DataManager
	if DataManager then DataManager:SetValue(player, "Currency", math.floor(n)) end
	reply(player, "Currency set to " .. tostring(math.floor(n)), "success")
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

handlers["reset"] = doReset
handlers["wipe"] = doReset

local function onChat(player: Player, message: string)
	if type(message) ~= "string" or message:sub(1, 1) ~= "/" then return end
	if not isAdmin(player) then return end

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
		local ok, err = pcall(handler, player, args)
		if not ok then reply(player, "Command error: " .. tostring(err), "error") end
	end
end

function CommandService:IsAdmin(player: Player): boolean
	return isAdmin(player)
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
	end
	Players.PlayerAdded:Connect(hook)
	for _, player in ipairs(Players:GetPlayers()) do
		hook(player)
	end
end

return CommandService
