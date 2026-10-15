--!strict
local Players = game:GetService("Players")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local ShopText = require("../../Shop/Views/ShopText")
local ArenaContext = require("../View/ArenaContext")
local HudConfirm = require("./HudConfirm")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWidgets = require("./HudWidgets")

local PromptProduct = Packet("PromptProduct")
local TakeOverWithMedals = Packet("TakeOverWithMedals")

local WATCHING_TEXT = "SPECTATING · %s"
local WAITING_TEXT = "SPECTATING"
local LEAVE_TEXT: HudConfirm.Text = {
	title = "LEAVE MATCH?",
	message = "You keep everything you earned this match.",
	confirm = "LEAVE",
	stay = "KEEP WATCHING",
}
-- Set by RoundService while a bot teammate can be taken over (MatchOffersConfig.BotTakeover).
local CAN_TAKE_OVER_ATTRIBUTE = "CanTakeOver"
-- Set while a destroyed stage player is offered CONTINUE? (HudContinue); spectating waits until that is answered.
local RESPAWN_ENDS_ATTRIBUTE = "RespawnEndsAt"

-- Shown once the player's tank is destroyed while the round goes on: whose turn the camera is following, a LEAVE
-- that asks first (nothing is given up by then, but a party is), and TAKE OVER BOT while a bot teammate is alive,
-- for Robux or for Medals.
local HudSpectate = {}

local ui: { root: GuiObject?, watching: TextLabel?, watchingShadow: TextLabel?, takeOver: GuiObject? } = {}
local lastView: HudTypes.View? = nil

local function paintTakeOver()
	local offer = ui.takeOver
	if offer then
		offer.Visible = Players.LocalPlayer:GetAttribute(CAN_TAKE_OVER_ATTRIBUTE) == true
	end
end

local function bindPrice(root: Instance, name: string, text: string, action: () -> ()): GuiButton?
	local found = root:FindFirstChild(name)
	if not found or not found:IsA("GuiButton") then
		return nil
	end
	local price = found:FindFirstChild("price_text", true)
	if price and price:IsA("TextLabel") then
		price.Text = text
	end
	HudWidgets.PressFeedback(found)
	found.Activated:Connect(action)
	return found
end

-- `take_over` holds the offer's title and its two price buttons; an older place has the lone Robux button instead.
local function bindTakeOver(root: Instance)
	local offer = MatchOffersConfig.BotTakeover
	local group = root:FindFirstChild("take_over")
	local holder = if group then group else root
	local robux = bindPrice(holder, "take_over_button", ShopText.RobuxAmount(offer.Product, offer.Robux), function()
		PromptProduct:Fire({ kind = "botTakeover" })
	end)
	bindPrice(holder, "take_over_medals_button", Format.Comma(offer.Medals), function()
		TakeOverWithMedals:Fire({})
	end)
	ui.takeOver = if group and group:IsA("GuiObject") then group else robux
	if not ui.takeOver then
		warn("[HudSpectate] spectate is missing take_over")
		return
	end
	Players.LocalPlayer:GetAttributeChangedSignal(CAN_TAKE_OVER_ATTRIBUTE):Connect(paintTakeOver)
	paintTakeOver()
end

local function label(parent: Instance, name: string): TextLabel?
	local found = HudWidgets.Find(parent, name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function rowOf(view: HudTypes.View, userId: number?): HudTypes.TankRow?
	for _, row in view.rows do
		if row.userId == userId then
			return row
		end
	end
	return nil
end

function HudSpectate.Bind(root: Instance?)
	if not root or not root:IsA("GuiObject") then
		warn("[HudSpectate] MatchHud is missing HUD_1/spectate; a destroyed player has no LEAVE")
		return
	end
	ui.root = root
	root.Visible = false
	Players.LocalPlayer:GetAttributeChangedSignal(RESPAWN_ENDS_ATTRIBUTE):Connect(function()
		if lastView then
			HudSpectate.Paint(lastView)
		end
	end)
	ui.watching = label(root, "watching_text")
	ui.watchingShadow = root:FindFirstChild("watching_text_shadow") :: TextLabel?
	bindTakeOver(root)
	local button = HudWidgets.Find(root, "leave_button")
	if not button or not button:IsA("GuiButton") then
		warn("[HudSpectate] spectate is missing leave_button")
		return
	end
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		HudConfirm.Open(function()
			local handlers = HudState.handlers
			if handlers then
				handlers.leave()
			end
		end, LEAVE_TEXT)
	end)
end

-- Whether tanks of at least two sides are still alive, so there is a fight left to watch.
local function fightGoesOn(view: HudTypes.View): boolean
	local firstSide: string? = nil
	for _, row in view.rows do
		if row.alive then
			local side = if row.team ~= 0 then `team{row.team}` else `tank{row.userId}`
			if firstSide == nil then
				firstSide = side
			elseif side ~= firstSide then
				return true
			end
		end
	end
	return false
end

function HudSpectate.Paint(view: HudTypes.View)
	local root = ui.root
	if not root then
		return
	end
	lastView = view
	local out = view.participant
		and not view.alive
		and ArenaContext.roundPhase == "Active"
		and Players.LocalPlayer:GetAttribute(RESPAWN_ENDS_ATTRIBUTE) == nil
		and fightGoesOn(view)
	if root.Visible ~= out then
		root.Visible = out
		if out then
			HudFx.Pop(root, HudStyle.Motion.PanelPop)
		end
	end
	if not out then
		return
	end
	local active = rowOf(view, HudState.activeUserId)
	local text = if active then string.format(WATCHING_TEXT, string.upper(active.name)) else WAITING_TEXT
	for _, watching in { ui.watching, ui.watchingShadow } do
		if watching then
			watching.Text = text
		end
	end
end

function HudSpectate.Reset()
	lastView = nil
	if ui.root then
		ui.root.Visible = false
	end
end

return HudSpectate
