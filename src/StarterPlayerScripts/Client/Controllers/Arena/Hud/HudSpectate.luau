--!strict
local Players = game:GetService("Players")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local ShopText = require("../../Shop/Views/ShopText")
local ArenaContext = require("../View/ArenaContext")
local HudConfirm = require("./HudConfirm")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWidgets = require("./HudWidgets")

local PromptProduct = Packet("PromptProduct")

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

-- Shown once the player's tank is destroyed while the round goes on: whose turn the camera is following, a LEAVE
-- that asks first (nothing is given up by then, but a party is), and TAKE OVER BOT while a bot teammate is alive.
local HudSpectate = {}

local ui: { root: GuiObject?, watching: TextLabel?, takeOver: GuiButton? } = {}

local function paintTakeOver()
	local button = ui.takeOver
	if button then
		button.Visible = Players.LocalPlayer:GetAttribute(CAN_TAKE_OVER_ATTRIBUTE) == true
	end
end

local function bindTakeOver(root: Instance)
	local found = HudWidgets.Find(root, "take_over_button")
	if not found or not found:IsA("GuiButton") then
		warn("[HudSpectate] spectate is missing take_over_button")
		return
	end
	ui.takeOver = found
	local offer = MatchOffersConfig.BotTakeover
	local price = HudWidgets.Find(found, "price_text")
	if price and price:IsA("TextLabel") then
		price.Text = ShopText.RobuxAmount(offer.Product, offer.Robux)
	end
	HudWidgets.PressFeedback(found)
	found.Activated:Connect(function()
		PromptProduct:Fire({ kind = "botTakeover" })
	end)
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
	ui.watching = label(root, "watching_text")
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
	local out = view.participant
		and not view.alive
		and ArenaContext.roundPhase == "Active"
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
	if ui.watching then
		ui.watching.Text = if active then string.format(WATCHING_TEXT, string.upper(active.name)) else WAITING_TEXT
	end
end

function HudSpectate.Reset()
	if ui.root then
		ui.root.Visible = false
	end
end

return HudSpectate
