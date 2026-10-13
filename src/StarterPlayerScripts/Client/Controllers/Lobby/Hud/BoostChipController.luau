--!strict
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local PullRetry = require("@game/ReplicatedStorage/Shared/Util/Core/PullRetry")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local UiMotion = require("../../Core/Ui/UiMotion")

local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")

local GUI_NAME = "LobbyHud"
local TICK_SECONDS = 1

type Chip = { frame: GuiObject, text: TextLabel?, label: string, key: string, shown: boolean, explain: string }

-- The running 2x Medals / 2x XP boosts above the lobby level plate, counting down.
local BoostChipController = {}

local chips: { Chip } = {}
local snapshot: { [string]: any }? = nil
local snapshotAt = os.clock()

local function secondsLeft(key: string): number
	local left = if snapshot then tonumber(snapshot[key]) or 0 else 0
	return math.max(0, left - (os.clock() - snapshotAt))
end

local function paint()
	for _, chip in chips do
		local left = secondsLeft(chip.key)
		local show = left > 0
		chip.frame.Visible = show
		if show and not chip.shown then
			UiMotion.Pop(chip.frame)
		end
		chip.shown = show
		if chip.text and show then
			chip.text.Text = `{chip.label} {Format.Clock(left)}`
		end
	end
end

local function bind(row: Instance)
	for _, spec in {
		{
			name = "medal_boost",
			key = "coinBoostLeft",
			label = `{RewardsConfig.CoinBoost.Multiplier}X MEDALS`,
			explain = `Matches pay {RewardsConfig.CoinBoost.Multiplier}x Medals for`,
		},
		{
			name = "xp_boost",
			key = "xpBoostLeft",
			label = `{RewardsConfig.XpBoost.Multiplier}X XP`,
			explain = `Matches pay {RewardsConfig.XpBoost.Multiplier}x XP for`,
		},
	} do
		local frame = row:FindFirstChild(spec.name)
		if not frame or not frame:IsA("GuiObject") then
			warn(`[BoostChipController] {GUI_NAME} boosts/{spec.name} is missing`)
			continue
		end
		local text = frame:FindFirstChild("text")
		frame.Visible = false
		table.insert(chips, {
			frame = frame,
			text = if text and text:IsA("TextLabel") then text else nil,
			label = spec.label,
			key = spec.key,
			shown = false,
			explain = spec.explain,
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
		warn(`[BoostChipController] {GUI_NAME} has no boosts row`)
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
