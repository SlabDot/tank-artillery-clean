--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local PlaytimeRewardUpdate = Packet("PlaytimeRewardUpdate")
local ClaimPlaytimeReward = Packet("ClaimPlaytimeReward")
local RequestPlaytimeData = Packet("RequestPlaytimeData")
local InventoryUpdate = Packet("InventoryUpdate")

local Colors = UiTheme.Colors

local DISPLAY_ORDER = 5
local CARD_SIZE = UDim2.fromOffset(230, 96)

local GiftsController = {}

local janitor = Janitor.new()
local view: { [string]: any }? = nil
local gift: { [string]: any }? = nil
local giftAt = os.clock()
local boostLeft = 0
local boostAt = os.clock()
local asked = false

local function giftSecondsLeft(): number
	local left = if gift then tonumber(gift.secondsLeft) or 0 else 0
	return math.max(0, left - (os.clock() - giftAt))
end

local function build()
	local gui = janitor:Add(UiTheme.Screen("Gifts", DISPLAY_ORDER, false), "Destroy") :: ScreenGui
	local card = UiTheme.Card(gui, CARD_SIZE, UDim2.new(1, -12, 0.5, 0), "Gift")
	card.AnchorPoint = Vector2.new(1, 0.5)
	card.Visible = false
	UiTheme.BindScale(card)
	local title = UiTheme.Label(card, {
		size = UDim2.new(1, -16, 0, 22),
		position = UDim2.fromOffset(8, 4),
		textSize = 16,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
		align = Enum.TextXAlignment.Left,
	})
	local detail = UiTheme.Label(card, {
		size = UDim2.new(1, -16, 0, 20),
		position = UDim2.fromOffset(8, 26),
		textSize = 14,
		font = UiTheme.BodyFont,
		align = Enum.TextXAlignment.Left,
	})
	local button = UiTheme.Button(card, {
		text = "...",
		size = UDim2.new(1, -16, 0, 36),
		position = UDim2.fromOffset(8, 52),
		textSize = 16,
		onClick = function()
			ClaimPlaytimeReward:Fire({})
		end,
	})
	local boost = UiTheme.Label(gui, {
		size = UDim2.fromOffset(230, 26),
		position = UDim2.new(1, -12, 0.5, 58),
		anchor = Vector2.new(1, 0),
		textSize = 15,
		color = Colors.Good,
		align = Enum.TextXAlignment.Right,
	})
	UiTheme.BindScale(boost)
	view = { card = card, title = title, detail = detail, button = button, boost = boost }
end

local function paint()
	local ui = view
	if not ui then
		return
	end
	local LobbyController = Loader.LobbyController
	local inMatch = LobbyController ~= nil and LobbyController:IsInMatch()
	local currentBoost = math.max(0, boostLeft - (os.clock() - boostAt))
	ui.boost.Visible = not inMatch and currentBoost > 0
	ui.boost.Text = `{RewardsConfig.CoinBoost.Multiplier}x Medals · {Format.Clock(currentBoost)}`

	local data = gift
	ui.card.Visible = not inMatch and data ~= nil and data.completed ~= true
	if not data or data.completed == true then
		return
	end
	ui.title.Text = `🎁 Gift {data.index}/{data.count}`
	ui.detail.Text = tostring(data.text or "")
	local left = giftSecondsLeft()
	if data.canClaim == true or left <= 0 then
		UiTheme.SetButton(ui.button, "Claim!", Colors.Good, true)
	else
		UiTheme.SetButton(ui.button, `Ready in {Format.Clock(left)}`, Colors.Neutral, false)
	end
	if left <= 0 and data.canClaim ~= true and not asked then
		asked = true
		RequestPlaytimeData:Fire({})
	end
end

function GiftsController:Init() end

function GiftsController:Start()
	build()
	janitor:Add(PlaytimeRewardUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		gift = data
		giftAt = os.clock()
		asked = false
		paint()
	end), "Disconnect")
	janitor:Add(InventoryUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			boostLeft = tonumber(data.coinBoostLeft) or 0
			boostAt = os.clock()
			paint()
		end
	end), "Disconnect")
	local running = true
	janitor:Add(function()
		running = false
	end, true)
	task.spawn(function()
		while running do
			task.wait(1)
			paint()
		end
	end)
	RequestPlaytimeData:Fire({})
end

return GiftsController
