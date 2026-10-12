--!strict
-- Reads the settings out of the PlayerData mirror. Until it replicates, Get answers with the
-- configured default so nothing has to wait on the profile just to draw itself.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ClientReady = require(ReplicatedStorage.Shared.Util.Core.ClientReady)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.Core.SettingsConfig)

local ClientSettings = {}

type Callback = (boolean) -> ()

local folder: Instance? = nil
local watchers: { [string]: { Callback } } = {}
local binding = false

local function valueOf(key: string): BoolValue?
	local value = folder and folder:FindFirstChild(key)
	return if value and value:IsA("BoolValue") then value else nil
end

local function attach(key: string, callback: Callback)
	local value = valueOf(key)
	if not value then
		return
	end
	callback(value.Value)
	value:GetPropertyChangedSignal("Value"):Connect(function()
		callback(value.Value)
	end)
end

local function bind()
	if binding then
		return
	end
	binding = true
	ClientReady.BindPlayerData(function(playerData)
		folder = playerData:WaitForChild("Settings", 10)
		if not folder then
			return
		end
		for key, callbacks in watchers do
			for _, callback in callbacks do
				attach(key, callback)
			end
		end
	end)
end

function ClientSettings.Get(key: string): boolean
	local value = valueOf(key)
	if value then
		return value.Value
	end
	if RunService:IsClient() then
		bind()
	end
	local setting = SettingsConfig.Get(key)
	return setting ~= nil and setting.default
end

-- Fires with the current value now, or as soon as the mirror lands, then on every change.
function ClientSettings.Observe(key: string, callback: Callback)
	if not RunService:IsClient() then
		return
	end
	local callbacks = watchers[key]
	if not callbacks then
		callbacks = {}
		watchers[key] = callbacks
	end
	table.insert(callbacks, callback)

	if folder then
		attach(key, callback)
	else
		bind()
	end
end

return ClientSettings
