--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.SettingsConfig)

local ToggleSettingPacket = Packet("ToggleSetting", Packet.Any)

local SettingsService = {}

local DataManager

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

function SettingsService:Init()
	DataManager = Loader.DataManager
end

function SettingsService:Start()
	ToggleSettingPacket.OnServerEvent:Connect(function(player, payload)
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
end

return SettingsService
