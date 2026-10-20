--!strict
local TweenService = game:GetService("TweenService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local PullRetry = require("@game/ReplicatedStorage/Shared/Util/Core/PullRetry")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local UiMotion = require("../../Core/Ui/UiMotion")

local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")

local GUI_NAME = "LobbyHud"
local TICK_SECONDS = 1
local GLOW_SPIN = TweenInfo.new(8, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1)
local LOW_SECONDS = 60
local LOW_COLOR = Color3.fromRGB(255, 80, 70)

type Chip = {
	frame: GuiObject,
	text: TextLabel?,
	timer: GuiObject?,
	timerColor: Color3,
	glow: GuiObject?,
	icon: GuiObject?,
	key: string,
	shown: boolean,
	tweens: { Tween },
}

-- The running 2x Medals / 2x XP boosts as icon tiles in the lobby's bottom-left corner, counting down.
local BoostChipController = {}

local log = Log.new("BoostChipController")

local chips: { Chip } = {}
local snapshot: { [string]: any }? = nil
local snapshotAt = os.clock()

local function secondsLeft(key: string): number
	local left = if snapshot then tonumber(snapshot[key]) or 0 else 0
	return math.max(0, left - (os.clock() - snapshotAt))
end

local function animate(chip: Chip, on: boolean)
	for _, tween in chip.tweens do
		tween:Cancel()
	end
	table.clear(chip.tweens)
	if chip.glow then
		chip.glow.Rotation = 0
	end
	if not on then
		return
	end
	if chip.glow then
		table.insert(chip.tweens, TweenService:Create(chip.glow, GLOW_SPIN, { Rotation = 360 }))
	end
	for _, tween in chip.tweens do
		tween:Play()
	end
	if chip.icon then
		table.insert(chip.tweens, UiMotion.Breathe(chip.icon))
	end
end

local function paint()
	for _, chip in chips do
		local left = secondsLeft(chip.key)
		local show = left > 0
		chip.frame.Visible = show
		if show ~= chip.shown then
			animate(chip, show)
			if show then
				UiMotion.Pop(chip.frame)
			end
		end
		chip.shown = show
		if not show then
			continue
		end
		if chip.text then
			chip.text.Text = Format.Clock(left)
			chip.text.TextColor3 = if left <= LOW_SECONDS then LOW_COLOR else chip.timerColor
		end
	end
end

local function guiChild(parent: Instance?, name: string): GuiObject?
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA("GuiObject") then found else nil
end

local function bind(row: Instance)
	for _, spec in {
		{
			name = "xp_boost",
			key = "xpBoostLeft",
			multiplier = RewardsConfig.XpBoost.Multiplier,
			explain = `Matches pay {RewardsConfig.XpBoost.Multiplier}x XP for`,
		},
		{
			name = "medal_boost",
			key = "coinBoostLeft",
			multiplier = RewardsConfig.CoinBoost.Multiplier,
			explain = `Matches pay {RewardsConfig.CoinBoost.Multiplier}x Medals for`,
		},
	} do
		local frame = guiChild(row, spec.name)
		if not frame then
			log:WarnOnce(spec.name, "%s boosts/%s is missing; that boost chip never shows", GUI_NAME, spec.name)
			continue
		end
		local tile = guiChild(frame, "tile")
		local timer = guiChild(frame, "timer")
		local text = timer and timer:FindFirstChild("text")
		local tag = tile and tile:FindFirstChild("tag")
		if tag and tag:IsA("TextLabel") then
			tag.Text = `{spec.multiplier}X`
		end
		frame.Visible = false
		table.insert(chips, {
			frame = frame,
			text = if text and text:IsA("TextLabel") then text else nil,
			timer = timer,
			timerColor = if text and text:IsA("TextLabel") then text.TextColor3 else Color3.new(1, 1, 1),
			glow = guiChild(frame, "glow"),
			icon = guiChild(tile, "icon"),
			key = spec.key,
			shown = false,
			tweens = {},
		})
		-- A tap says what the boost does and how long it has left.
		UiMotion.Hoverable(frame)
		frame.InputBegan:Connect(function(input: InputObject)
			local kind = input.UserInputType
			local notifications = Loader.NotificationController
			if notifications and (kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch) then
				notifications:Show(`{spec.explain} {Format.Clock(secondsLeft(spec.key))} more!`, "info")
			end
		end)
	end
end

function BoostChipController:Init() end

function BoostChipController:Start()
	InventoryUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		snapshot = data
		snapshotAt = os.clock()
		paint()
	end)
	local row = ClientReady.WaitForGui(GUI_NAME):FindFirstChild("boosts", true)
	if not row then
		log:WarnOnce("boosts", "%s has no boosts row; boost chips never show", GUI_NAME)
		return
	end
	bind(row)
	ClientReady.WaitForDataLoaded()
	PullRetry.Run(RequestInventory, function()
		return snapshot ~= nil
	end, "BoostChipController")
	while true do
		paint()
		task.wait(TICK_SECONDS)
	end
end

return BoostChipController
