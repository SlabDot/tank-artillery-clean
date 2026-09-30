--!strict
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local ClientSettings = require(ReplicatedStorage.Shared.Util.ClientSettings)
local HudKit = require(ReplicatedStorage.Shared.Util.HudKit)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local SettingsConfig = require(ReplicatedStorage.Shared.Config.SettingsConfig)

local ToggleSetting = Packet("ToggleSetting", Packet.Any)

local ROW_NAME = "Setting"
-- The authored labels are swapped: "Description" holds the name, "Title" the explanation.
local NAME_LABEL = "Description"
local BLURB_LABEL = "Title"

local SettingsController = {}

local log = Log.new("SettingsController")
local postEffectDefaults: { [Instance]: boolean } = {}

-- Only for settings nothing else consumes; the rest are applied where they are read.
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

local function paint(row: Frame, on: boolean)
	local button = row:FindFirstChild("Button")
	local onFace = button and button:FindFirstChild("On")
	local offFace = button and button:FindFirstChild("Off")
	-- Both faces stay Visible and stacked; the authored row hides one with transparency.
	if onFace and onFace:IsA("ImageLabel") then
		onFace.ImageTransparency = if on then 0 else 1
	end
	if offFace and offFace:IsA("ImageLabel") then
		offFace.ImageTransparency = if on then 1 else 0
	end
end

local function buildRow(scroller: ScrollingFrame, template: Frame, setting: SettingsConfig.Setting, order: number)
	local row = template:Clone()
	row.Name = ROW_NAME
	row.LayoutOrder = order
	row.Visible = true
	HudKit.SetLabel(row, NAME_LABEL, setting.name)
	HudKit.SetLabel(row, BLURB_LABEL, setting.blurb)
	row.Parent = scroller

	HudKit.Button(row:FindFirstChild("Button"), function()
		ToggleSetting:Fire({ setting = setting.key })
	end)

	ClientSettings.Observe(setting.key, function(value)
		paint(row, value)
	end)
	paint(row, ClientSettings.Get(setting.key))
end

function SettingsController:Init() end

function SettingsController:Start()
	for key, apply in appliers do
		ClientSettings.Observe(key, apply)
	end

	local panel = HudKit.Panel("Settings")
	if not panel then
		log:Warn("Main.Settings not found; settings apply but there is no panel to toggle them from")
		return
	end

	local scroller = panel:FindFirstChild("ScrollingFrame")
	if not scroller or not scroller:IsA("ScrollingFrame") then
		log:Warn("Main.Settings.ScrollingFrame not found; controller idle")
		return
	end

	local template = HudKit.TakeTemplate(scroller, ROW_NAME)
	if not template then
		log:Warn("no '%s' template in Main.Settings.ScrollingFrame; controller idle", ROW_NAME)
		return
	end

	for order, setting in SettingsConfig.Settings do
		buildRow(scroller, template, setting, order)
	end
end

return SettingsController
