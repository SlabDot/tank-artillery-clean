--!strict
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local ClientSettings = require(ReplicatedStorage.Shared.Util.ClientSettings)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.SettingsConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local ToggleSetting = Packet("ToggleSetting", Packet.Any)

local SettingsController = {}

local postEffectDefaults: { [Instance]: boolean } = {}

local appliers: { [string]: (boolean) -> () } = {
	Graphics = function(high)
		Lighting.GlobalShadows = high
		for _, effect in Lighting:GetChildren() do
			if effect:IsA("PostEffect") then
				if postEffectDefaults[effect] == nil then
					postEffectDefaults[effect] = effect.Enabled
				end
				effect.Enabled = high and postEffectDefaults[effect]
			end
		end
	end,
}

local function buildRow(list: ScrollingFrame, setting: SettingsConfig.Setting, order: number)
	local row = UiTheme.Row(list, { title = setting.name, detail = setting.blurb, layoutOrder = order })
	local switch = UiTheme.Switch(row, ClientSettings.Get(setting.key), function()
		ToggleSetting:Fire({ setting = setting.key })
	end)
	switch.AnchorPoint = Vector2.new(1, 0.5)
	switch.Position = UDim2.new(1, -14, 0.5, 0)
	ClientSettings.Observe(setting.key, function(value)
		UiTheme.SetSwitch(switch, value)
	end)
end

local function build(body: Frame)
	local list = UiTheme.List(body, 8)
	for order, setting in SettingsConfig.Settings do
		buildRow(list, setting, order)
	end
end

function SettingsController:Init() end

function SettingsController:Start()
	for key, apply in appliers do
		ClientSettings.Observe(key, apply)
	end

	Loader.LobbyController:RegisterPanel({
		id = "Settings",
		title = "Settings",
		icon = "⚙",
		order = 4,
		size = Vector2.new(560, 360),
		build = build,
	})
end

return SettingsController
