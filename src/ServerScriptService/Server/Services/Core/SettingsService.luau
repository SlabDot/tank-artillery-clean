--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.Core.SettingsConfig)
local PacketGuard = require(ServerScriptService.Modules.Core.PacketGuard)

local ToggleSettingPacket = Packet("ToggleSetting", Packet.Any)
local SetSettingValuePacket = Packet("SetSettingValue", Packet.Any)

local TOGGLE_BURST = 10
local TOGGLE_REFILL = 4

local SettingsService = {}

local DataManager
local lastWrite: { [Player]: { [string]: number } } = {}
local pending: { [Player]: { [string]: number } } = {}

function SettingsService:SetSetting(player: Player, key: string, value: boolean?)
	if not player or not player.Parent then return end
	if not player:GetAttribute("DataLoaded") then return end
	if type(key) ~= "string" or not SettingsConfig.Get(key) then return end

	DataManager = DataManager or Loader.DataManager
	if not DataManager then return end

	local path = "Settings." .. key
	local current = DataManager:GetValue(player, path)
	if type(current) ~= "boolean" then return end

	local newValue: boolean
	if type(value) == "boolean" then
		newValue = value
	else
		newValue = not current
	end

	if newValue == current then return end
	DataManager:SetValue(player, path, newValue)
end

local function writeValue(player: Player, key: string, value: number)
	if not player.Parent or not player:GetAttribute("DataLoaded") then return end
	DataManager = DataManager or Loader.DataManager
	if not DataManager then return end

	local path = "Settings." .. key
	local current = DataManager:GetValue(player, path)
	if type(current) ~= "number" or current == value then return end
	DataManager:SetValue(player, path, value)
end

-- Writes faster than WriteGapSeconds are coalesced to the latest value rather than dropped, so the
-- end of a slider drag always lands.
function SettingsService:SetValue(player: Player, key: string, value: number)
	if not player or not player.Parent then return end
	if type(key) ~= "string" or not SettingsConfig.GetVolume(key) then return end
	if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then return end
	local clamped = SettingsConfig.ClampVolume(value)

	local times = lastWrite[player]
	if not times then
		times = {}
		lastWrite[player] = times
	end
	local now = os.clock()
	local waitFor = (times[key] or -math.huge) + SettingsConfig.WriteGapSeconds - now
	if waitFor <= 0 then
		times[key] = now
		writeValue(player, key, clamped)
		return
	end

	local queued = pending[player]
	if not queued then
		queued = {}
		pending[player] = queued
	end
	local scheduled = queued[key] ~= nil
	queued[key] = clamped
	if scheduled then return end

	task.delay(waitFor, function()
		local latest = queued[key]
		if latest == nil then return end
		queued[key] = nil
		times[key] = os.clock()
		writeValue(player, key, latest)
	end)
end

function SettingsService:Init()
	DataManager = Loader.DataManager
end

function SettingsService:Start()
	ToggleSettingPacket.OnServerEvent:Connect(function(player, payload)
		-- Every accepted toggle is a profile write and a mirror change that replicates to every client.
		if not PacketGuard.burst(player, "ToggleSetting", TOGGLE_BURST, TOGGLE_REFILL) then
			return
		end
		-- Accept both { setting=, value= } (our schema) and a bare string key.
		local key, value
		if type(payload) == "table" then
			key = payload.setting or payload.Setting or payload.Name or payload.name
			value = payload.value
			if value == nil then value = payload.Value end
		elseif type(payload) == "string" then
			key = payload
		end
		if type(key) ~= "string" then return end
		self:SetSetting(player, key, value)
	end)

	SetSettingValuePacket.OnServerEvent:Connect(function(player, payload)
		if type(payload) ~= "table" then return end
		self:SetValue(player, payload.key, payload.value)
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastWrite[player] = nil
		pending[player] = nil
	end)
end

return SettingsService
