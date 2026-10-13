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
local HudWidgets = require("../Hud/HudWidgets")
local ShopText = require("../../Shop/Views/ShopText")

local RoundResult = Packet("RoundResult")
local RoundState = Packet("RoundState")
local PromptProduct = Packet("PromptProduct")

local GUI_NAME = "MatchResults"
local BUTTON_PATH = { "Results", "panel", "double_button" }
local POP_FROM = 0.6
local POP_SECONDS = 0.3
local LABEL_TEXT = "DOUBLE IT: +%s → +%s MEDALS"

local OFFER = MatchOffersConfig.DoubleMedals

-- The results screen's DOUBLE IT strip: shown when the match just paid enough Medals, until it is bought, the offer
-- window closes or the next round begins. A choice on the screen, never a popup.
local DoubleMedalsController = {}

local button: ImageButton? = nil
local pop: UIScale? = nil
local token = 0

local function hide()
	token += 1
	if button then
		button.Visible = false
	end
end

local function show(medals: number)
	local target = button
	if not target then
		return
	end
	token += 1
	local shown = token
	local price = target:FindFirstChild("price_text")
	if price and price:IsA("TextLabel") then
		price.Text = ShopText.RobuxAmount(OFFER.Product, OFFER.Robux)
	end
	local label = target:FindFirstChild("label_text")
	if label and label:IsA("TextLabel") then
		label.Text = string.format(LABEL_TEXT, Format.Comma(medals), Format.Comma(medals * 2))
	end
	target.Visible = true
	if pop then
		pop.Scale = POP_FROM
		TweenService:Create(pop, TweenInfo.new(POP_SECONDS, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	task.delay(OFFER.WindowSeconds, function()
		if token == shown then
			hide()
		end
	end)
end

local function bind(gui: Instance)
	local node: Instance? = gui
	for _, name in BUTTON_PATH do
		node = node and node:FindFirstChild(name)
	end
	if not node or not node:IsA("ImageButton") then
		warn(`[DoubleMedalsController] {GUI_NAME}/{table.concat(BUTTON_PATH, "/")} is missing`)
		return
	end
	button = node
	pop = node:FindFirstChildOfClass("UIScale")
	node.Visible = false
	HudWidgets.PressFeedback(node)
	node.Activated:Connect(function()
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
