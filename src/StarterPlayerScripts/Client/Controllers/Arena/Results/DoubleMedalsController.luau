--!strict
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local DevProducts = require("@game/ReplicatedStorage/Shared/Config/Economy/DevProducts")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local HudFx = require("../Hud/HudFx")
local HudWidgets = require("../Hud/HudWidgets")
local ShopText = require("../../Shop/Views/ShopText")

local RoundResult = Packet("RoundResult")
local RoundState = Packet("RoundState")
local PromptProduct = Packet("PromptProduct")

local GUI_NAME = "MatchResults"
local CARD_PATH = { "Results", "panel", "double_card" }
local POP_FROM = 0.6
local POP_SECONDS = 0.3
local LABEL_TEXT = "+%s  →  +%s"
local SHINE_SECONDS = 0.7
local SHINE_GAP = 2.5
-- The card waits for the results panel to land and grow into place, then slides out from behind its right edge.
local ENTER_DELAY = 2.5
local SLIDE_FROM = UDim2.fromScale(0.3, 0)
local SLIDE_SECONDS = 0.5
local MEDAL_DELAY = 0.25
local X2_DELAY = 0.5
local X2_SLAM = 3
local X2_SPIN = -40
local X2_SECONDS = 0.3
local COUNT_DELAY = 0.75
local COUNT_SECONDS = 0.6
local COUNT_PUNCH = 1.3
local WIGGLE_DEGREES = 4

local OFFER = MatchOffersConfig.DoubleMedals

-- The results screen's DOUBLE IT card, pinned to the panel's right edge: shown when the match just paid enough Medals,
-- until it is bought, the offer window closes or the next round begins. A choice on the screen, never a popup.
local DoubleMedalsController = {}

local screen: GuiObject? = nil
local card: GuiObject? = nil
local cardHome = UDim2.new()
local x2Tilt = 0
local button: ImageButton? = nil
local pop: UIScale? = nil
local token = 0

local function hide()
	token += 1
	if card then
		card.Visible = false
	end
end

local function gainText(medals: number, shown: number): string
	return string.format(LABEL_TEXT, Format.Comma(medals), Format.Comma(shown))
end

local function slamX2(x2: GuiObject, slam: NumberValue)
	slam.Value = X2_SLAM
	x2.Rotation = x2Tilt + X2_SPIN
	UiTheme.Tween(slam, X2_SECONDS, { Value = 1 }, Enum.EasingStyle.Back)
	UiTheme.Tween(x2, X2_SECONDS, { Rotation = x2Tilt }, Enum.EasingStyle.Back)
	Sfx.Play("Reveal_Chime")
end

-- "+16 → +16" counts its right side up to the doubled amount, then punches.
local function countDouble(label: TextLabel, medals: number, shown: number)
	local value = Instance.new("NumberValue")
	value.Value = medals
	value.Changed:Connect(function(current: number)
		label.Text = gainText(medals, math.floor(current + 0.5))
	end)
	local count = TweenService:Create(value, TweenInfo.new(COUNT_SECONDS, Enum.EasingStyle.Quad), { Value = medals * 2 })
	count.Completed:Once(function()
		value:Destroy()
		label.Text = gainText(medals, medals * 2)
		if token == shown then
			HudFx.Punch(label, COUNT_PUNCH)
			Sfx.Play("UI_Pop")
		end
	end)
	count:Play()
end

local function sweep(target: ImageButton, shown: number)
	local shine = target:FindFirstChild("shine")
	local gradient = shine and shine:FindFirstChildOfClass("UIGradient")
	task.spawn(function()
		local info = TweenInfo.new(SHINE_SECONDS, Enum.EasingStyle.Quad)
		while token == shown do
			if gradient then
				gradient.Offset = Vector2.new(-1, 0)
				TweenService:Create(gradient, info, { Offset = Vector2.new(1, 0) }):Play()
			end
			HudFx.Wiggle(target, WIGGLE_DEGREES)
			task.wait(SHINE_GAP)
		end
	end)
end

local function enter(target: GuiObject, medals: number, shown: number)
	target.Position = cardHome + SLIDE_FROM
	target.Visible = true
	UiTheme.Tween(target, SLIDE_SECONDS, { Position = cardHome }, Enum.EasingStyle.Back)
	if pop then
		pop.Scale = POP_FROM
		TweenService:Create(pop, TweenInfo.new(POP_SECONDS, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	Sfx.Play("UI_Pop")
	local medal = target:FindFirstChild("medal_icon")
	if medal and medal:IsA("GuiObject") then
		HudFx.Pop(medal, 0, MEDAL_DELAY)
	end
	local x2 = target:FindFirstChild("x2_text")
	if x2 and x2:IsA("GuiObject") then
		local slam = HudFx.Factor(x2, "Slam")
		slam.Value = 0
		task.delay(X2_DELAY, function()
			if token == shown then
				slamX2(x2, slam)
			end
		end)
	end
	local label = target:FindFirstChild("label_text")
	if label and label:IsA("TextLabel") then
		label.Text = gainText(medals, medals)
		task.delay(COUNT_DELAY, function()
			if token == shown then
				countDouble(label, medals, shown)
			end
		end)
	end
	if button then
		sweep(button, shown)
	end
end

local function show(medals: number)
	local target = button
	if not target or not card then
		return
	end
	token += 1
	local shown = token
	local price = target:FindFirstChild("price_text", true)
	if price and price:IsA("TextLabel") then
		price.Text = ShopText.RobuxAmount(OFFER.Product, OFFER.Robux)
	end
	card.Visible = false
	-- The match pays out before the results screen is up (a victory splash can play first), so the card waits for it.
	task.spawn(function()
		local root = screen
		while token == shown and root and not root.Visible do
			root:GetPropertyChangedSignal("Visible"):Wait()
		end
		task.wait(ENTER_DELAY)
		local current = card
		if token == shown and current then
			enter(current, medals, shown)
		end
	end)
	task.delay(OFFER.WindowSeconds, function()
		if token == shown then
			hide()
		end
	end)
end

local function bind(gui: Instance)
	local node: Instance? = gui
	for _, name in CARD_PATH do
		node = node and node:FindFirstChild(name)
	end
	local found = node and node:FindFirstChild("double_button")
	if not node or not node:IsA("GuiObject") or not found or not found:IsA("ImageButton") then
		warn(`[DoubleMedalsController] {GUI_NAME}/{table.concat(CARD_PATH, "/")}/double_button is missing`)
		return
	end
	card = node
	cardHome = node.Position
	local x2 = node:FindFirstChild("x2_text")
	x2Tilt = if x2 and x2:IsA("GuiObject") then x2.Rotation else 0
	local root = gui:FindFirstChild(CARD_PATH[1])
	screen = if root and root:IsA("GuiObject") then root else nil
	button = found
	pop = node:FindFirstChildOfClass("UIScale")
	node.Visible = false
	HudWidgets.PressFeedback(found)
	found.Activated:Connect(function()
		PromptProduct:Fire({ kind = "doubleMedals" })
	end)
end

function DoubleMedalsController:Init() end

function DoubleMedalsController:Start()
	ClientReady.BindGui(GUI_NAME, bind)
	RoundResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.currency) ~= "number" then
			return
		end
		if data.currency >= OFFER.MinMedals then
			show(data.currency)
		else
			hide()
		end
	end)
	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and (data.phase == "Countdown" or data.phase == "Active") then
			hide()
		end
	end)
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, bought: boolean)
		if bought and userId == Players.LocalPlayer.UserId and productId == DevProducts.Pending[OFFER.Product] then
			hide()
		end
	end)
end

return DoubleMedalsController
