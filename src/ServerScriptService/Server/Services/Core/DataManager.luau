--!strict

local RunService = game:GetService("RunService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local ProfileService = require("@game/ServerScriptService/Packages/ProfileService")
local ProfileTemplate = require("@game/ServerScriptService/Modules/Core/ProfileTemplate")
local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

-- PremiumShopConfig is optional; used to sync gamepass ownership on join.
local PremiumConfig: any = nil
pcall(function()
	PremiumConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
end)

local STORE_NAME = (GameConfig.Data and GameConfig.Data.StoreName) or "PlayerData_v2"
local STUDIO_DISABLED = RunService:IsStudio() and GameConfig.Data and GameConfig.Data.StudioSaveDisabled == true

local profileStore = ProfileService.GetProfileStore(STORE_NAME, ProfileTemplate)
if STUDIO_DISABLED then
	profileStore = profileStore.Mock
end

local DataManager = {}

local log = Log.new("DataManager")
local profiles: { [Player]: any } = {}
local shuttingDown = false

local function createSignal()
	local handlers = {}
	return {
		Connect = function(_, fn)
			handlers[fn] = true
			return { Disconnect = function() handlers[fn] = nil end }
		end,
		Fire = function(_, ...)
			for fn in pairs(handlers) do
				local ok, err = pcall(fn, ...)
				if not ok then log:Error("a Changed/Releasing handler threw: %s; the rest still run", tostring(err)) end
			end
		end,
	}
end
DataManager.Changed = createSignal()
-- Fired with the player just before their profile is released on leave, so a service can write its last values
-- while they still save (a PlayerRemoving handler of its own may run after the release).
DataManager.Releasing = createSignal()

-- Player descendants replicate to EVERY client, so each mirrored key costs bandwidth on every
-- machine. Mirror only what a client must read this way; everything else goes over owner-only packets.
local MIRROR_KEYS: { [string]: boolean } = {
	Settings = true,
	GamePasses = true,
	Medals = true,
	Keys = true,
	Xp = true,
	ClaimedLevelRewards = true,
	ClaimedVipRewards = true,
}

local function classForValue(value: any): string?
	local t = typeof(value)
	if t == "number" then return "NumberValue"
	elseif t == "string" then return "StringValue"
	elseif t == "boolean" then return "BoolValue"
	elseif t == "table" then return "Folder"
	end
	return nil
end

local function ensureChild(parent: Instance, name: string, className: string): Instance
	local existing = parent:FindFirstChild(name)
	if existing and existing.ClassName == className then
		return existing
	end
	if existing then existing:Destroy() end
	local instance = Instance.new(className)
	instance.Name = name
	instance.Parent = parent
	return instance
end

-- Diffed rather than rebuilt: a rebuild re-replicates the whole subtree to every client for a
-- one-key change, while setting a property to its current value costs nothing on the wire.
local function syncFolder(folder: Instance, tbl: { [any]: any })
	local keep: { [string]: boolean } = {}

	for k, v in pairs(tbl) do
		local name = tostring(k)
		keep[name] = true
		local className = classForValue(v)
		if className == "Folder" then
			syncFolder(ensureChild(folder, name, "Folder"), v)
		elseif className then
			local inst = ensureChild(folder, name, className);
			(inst :: any).Value = v
		end
	end

	for _, child in ipairs(folder:GetChildren()) do
		if not keep[child.Name] then child:Destroy() end
	end
end

local function syncRoot(playerData: Instance, rootKey: string, value: any)
	if not MIRROR_KEYS[rootKey] then return end
	local className = classForValue(value)
	if className == "Folder" then
		syncFolder(ensureChild(playerData, rootKey, "Folder"), value)
	elseif className then
		local inst = ensureChild(playerData, rootKey, className);
		(inst :: any).Value = value
	else
		local existing = playerData:FindFirstChild(rootKey)
		if existing then existing:Destroy() end
	end
end

local function buildMirror(player: Player, data: { [any]: any })
	local playerData = player:FindFirstChild("PlayerData")
	if not playerData then
		playerData = Instance.new("Folder")
		playerData.Name = "PlayerData"
		playerData.Parent = player
	end
	for rootKey in pairs(MIRROR_KEYS) do
		if data[rootKey] ~= nil then
			syncRoot(playerData :: Instance, rootKey, data[rootKey])
		end
	end
end

function DataManager:GetProfileStore()
	return profileStore
end

function DataManager:GetProfile(player: Player)
	return profiles[player]
end

function DataManager:GetValue(player: Player, path: string): any
	local profile = profiles[player]
	if not profile or not profile.Data then return nil end
	local node: any = profile.Data
	for _, key in ipairs(string.split(path, ".")) do
		if typeof(node) ~= "table" then return nil end
		node = node[key]
		if node == nil then return nil end
	end
	return node
end

function DataManager:SetValue(player: Player, path: string, value: any)
	local profile = profiles[player]
	local playerData = player:FindFirstChild("PlayerData")
	if not profile or not profile.Data or not playerData then return nil end

	local parts = string.split(path, ".")
	local node: any = profile.Data

	for i = 1, #parts - 1 do
		local k = parts[i]
		if node[k] == nil then
			log:Error("SetValue: profile has no '%s' along path '%s'; value not written", tostring(k), path)
			return nil
		end
		node = node[k]
	end

	local key = parts[#parts]
	node[key] = value

	syncRoot(playerData, parts[1], profile.Data[parts[1]])

	DataManager.Changed:Fire(player, path, value)
	return profile.Data
end

function DataManager:AdjustValue(player: Player, path: string, amount: number)
	local profile = profiles[player]
	local playerData = player:FindFirstChild("PlayerData")
	if not profile or not profile.Data or not playerData then return nil end
	if typeof(amount) ~= "number" then return nil end

	local parts = string.split(path, ".")
	local node: any = profile.Data

	for i = 1, #parts - 1 do
		local k = parts[i]
		if node[k] == nil then
			log:Error("AdjustValue: profile has no '%s' along path '%s'; value not adjusted", tostring(k), path)
			return nil
		end
		node = node[k]
	end

	local key = parts[#parts]
	if typeof(node[key]) ~= "number" then return nil end

	local rounded = math.round(amount)
	node[key] += rounded

	syncRoot(playerData, parts[1], profile.Data[parts[1]])

	if rounded > 0 then
		local totalKey = "Total" .. key
		if profile.Data[totalKey] ~= nil and typeof(profile.Data[totalKey]) == "number" then
			if #parts == 1 then
				DataManager:AdjustValue(player, totalKey, rounded)
			end
		end
	end

	DataManager.Changed:Fire(player, path, node[key])
	return profile.Data
end

local function deepCopy(t: any): any
	if typeof(t) ~= "table" then return t end
	local out = {}
	for k, v in pairs(t) do
		out[k] = deepCopy(v)
	end
	return out
end

-- Resets in place so ProfileService still saves it on release; the caller kicks the player.
function DataManager:ResetData(player: Player): boolean
	local profile = profiles[player]
	if not profile or not profile.Data then return false end
	-- A copy, so the reset profile never shares tables with the template.
	local fresh = deepCopy(ProfileTemplate)
	for k in pairs(profile.Data) do
		profile.Data[k] = nil
	end
	for k, v in pairs(fresh) do
		profile.Data[k] = v
	end
	return true
end

-- Schema 3 made level rewards claimed by hand. Every level an older save had already reached was paid out
-- automatically, so those count as claimed.
local function claimReachedLevels(data: any)
	local claimed = if type(data.ClaimedLevelRewards) == "table" then data.ClaimedLevelRewards else {}
	data.ClaimedLevelRewards = claimed
	for level = 2, PlayerLevel.FromXp(tonumber(data.Xp) or 0) do
		claimed[tostring(level)] = true
	end
	data.SchemaVersion = 3
end

-- Schema 2 merged Coins into Medals: old balances convert once at GameConfig.CoinsPerMedal.
local function migrate(data: any)
	if (tonumber(data.SchemaVersion) or 1) >= 2 then
		if data.SchemaVersion < 3 then
			claimReachedLevels(data)
		end
		return
	end
	local rate = GameConfig.CoinsPerMedal
	local coins = math.max(0, tonumber(data.Currency) or 0)
	data.Medals = (tonumber(data.Medals) or 0) + math.floor(coins / rate)
	data.Currency = nil
	data.TotalCurrency = nil
	if type(data.Stats) == "table" then
		data.Stats.MedalsEarned = math.floor((tonumber(data.Stats.CurrencyEarned) or 0) / rate)
		data.Stats.CurrencyEarned = nil
	end
	claimReachedLevels(data)
end

-- In Studio PlayerAdded and the existing-players loop can both fire for one player, and the
-- second LoadProfileAsync returns nil, which would kick them with a false load failure.
local loadingPlayers: { [Player]: boolean } = {}
local function onPlayerAdded(player: Player)
	if profiles[player] or loadingPlayers[player] then return end
	loadingPlayers[player] = true
	local profile = profileStore:LoadProfileAsync("Player_" .. player.UserId)
	loadingPlayers[player] = nil
	if not profile then
		-- ForceLoad also returns nil while the server shuts down, or to a load a fast rejoin superseded.
		if shuttingDown or not player:IsDescendantOf(Players) then
			log:Info("profile load for %d dropped (server closing or player gone)", player.UserId)
			pcall(function() player:SetAttribute("DataLoaded", false) end)
			return
		end
		log:Warn("LoadProfileAsync returned no profile; kicking the player to rejoin")
		-- Set even on failure: threads parked on the DataLoaded change signal would otherwise hang,
		-- and false still reads as not loaded to every gate.
		player:SetAttribute("DataLoaded", false)
		player:Kick("Data could not be loaded. Please rejoin.")
		return
	end

	profile:AddUserId(player.UserId)
	profile:Reconcile()
	profile:ListenToRelease(function()
		profiles[player] = nil
		-- ProfileService also fires this for our own release on leave and shutdown; only a release forced by
		-- another server means the player has to go.
		if not shuttingDown and player.Parent then
			log:Warn("profile was force-released by another server; kicking the player")
			player:Kick("Your data was loaded on another server.")
		end
	end)

	if not player:IsDescendantOf(Players) then
		profile:Release()
		-- Attribute writes on a destroyed Player error.
		pcall(function() player:SetAttribute("DataLoaded", false) end)
		return
	end

	profiles[player] = profile

	local data = profile.Data
	local ok, err = pcall(function()
		migrate(data)
		data.Visits = (data.Visits or 0) + 1
		data.LastTimeJoined = os.time()
		buildMirror(player, data)
	end)
	if not ok then
		-- Without this the loading screen would wait on DataLoaded until its failsafe.
		log:Error(
			"profile setup (migrate/mirror) threw: %s; releasing the profile and kicking the player",
			tostring(err)
		)
		profiles[player] = nil
		profile:Release()
		pcall(function() player:SetAttribute("DataLoaded", false) end)
		player:Kick("Data could not be loaded. Please rejoin.")
		return
	end

	-- Skipped under FakePurchases: re-querying Marketplace would re-grant the tester's real passes
	-- right after an admin /reset, so the reset would look like it never cleared them.
	local syncPasses = not (RunService:IsStudio() and GameConfig.Monetization and GameConfig.Monetization.FakePurchases)
	if syncPasses and PremiumConfig and PremiumConfig.GamePasses then
		for passName, info in pairs(PremiumConfig.GamePasses) do
			if info.Id and info.Id ~= 0 then
				task.spawn(function()
					local ok, owned = pcall(function()
						return MarketplaceService:UserOwnsGamePassAsync(player.UserId, info.Id)
					end)
					if ok then
						local path = "GamePasses." .. passName
						if DataManager:GetValue(player, path) ~= owned then
							DataManager:SetValue(player, path, owned)
						end
					else
						log:Warn(
							"UserOwnsGamePassAsync for pass %s failed: %s; keeping the saved ownership until next join",
							passName,
							tostring(owned)
						)
					end
				end)
			end
		end
	end

	player:SetAttribute("DataLoaded", true)
end

local function onPlayerRemoving(player: Player)
	local profile = profiles[player]
	if profile then
		DataManager.Releasing:Fire(player)
		local data = profile.Data
		data.LastTimeLeaved = os.time()
		if data.LastTimeJoined and data.LastTimeJoined > 0 then
			data.Playtime = (data.Playtime or 0) + math.max(0, os.time() - data.LastTimeJoined)
		end
		profile:Release()
	end
end

function DataManager:Init() end

function DataManager:Start()
	Players.PlayerAdded:Connect(function(player)
		task.spawn(onPlayerAdded, player)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	game:BindToClose(function()
		shuttingDown = true
		for _, player in ipairs(Players:GetPlayers()) do
			onPlayerRemoving(player)
		end
	end)
end

return DataManager
