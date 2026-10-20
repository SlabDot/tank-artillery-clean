--!strict
local Players = game:GetService("Players")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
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
local CallAirdrop = Packet("CallAirdrop")

local WATCHING_TEXT = "SPECTATING · %s"
local WAITING_TEXT = "SPECTATING"
local WATCHER_TEXT = "WATCHING · %s"
local WATCHER_WAITING_TEXT = "WATCHING"
local STOP_TEXT = "STOP WATCHING"
local LEAVE_LABELS = { "give_up_button_text", "button_text" }
local FOLLOW_BUTTONS = { { name = "follow_prev", step = -1 }, { name = "follow_next", step = 1 } }
-- Set by FieldService while this destroyed player may buy an airdrop call (MatchOffersConfig.SpectatorAirdrop).
local CALL_READY_ATTRIBUTE = "AirdropCallReady"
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
-- that asks first (nothing is given up by then, but a party is), TAKE OVER BOT while a bot teammate is alive and
-- CALL IN AN AIRDROP while one can be bought, each for Robux or for Medals.
local HudSpectate = {}

local log = Log.new("HudSpectate")
local ui: {
	root: GuiObject?,
	watching: TextLabel?,
	watchingShadow: TextLabel?,
	leaveLabel: TextLabel?,
	leaveText: string,
	emote: GuiObject?,
	follow: { GuiObject },
} = { leaveText = "LEAVE", follow = {} }
local lastView: HudTypes.View? = nil

type Offer = { group: GuiObject, tab: GuiButton?, attribute: string }

local offers: { [string]: Offer } = {}
local openOffer: string? = nil

local function paintOffers()
	for key, offer in offers do
		local ready = Players.LocalPlayer:GetAttribute(offer.attribute) == true
		if offer.tab then
			offer.tab.Visible = ready
		end
		if not ready and openOffer == key then
			openOffer = nil
		end
		local shown = ready and (offer.tab == nil or openOffer == key)
		if shown and not offer.group.Visible then
			HudFx.Pop(offer.group, HudStyle.Motion.PanelPop)
		end
		offer.group.Visible = shown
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

-- The price popup stays closed until its `<key>_tab` button in the strip is pressed; a place without the tab shows
-- the prices whenever the offer is available.
local function addOffer(root: Instance, key: string, group: GuiObject, attribute: string)
	local found = root:FindFirstChild(`{key}_tab`)
	local tab = if found and found:IsA("GuiButton") then found else nil
	if tab then
		HudWidgets.PressFeedback(tab)
		tab.Activated:Connect(function()
			openOffer = if openOffer == key then nil else key
			paintOffers()
		end)
	else
		log:WarnOnce(`{key}_tab`, "spectate is missing %s_tab; its prices show without a button", key)
	end
	offers[key] = { group = group, tab = tab, attribute = attribute }
	Players.LocalPlayer:GetAttributeChangedSignal(attribute):Connect(paintOffers)
end

local function bindAirdrop(root: Instance)
	local group = root:FindFirstChild("airdrop")
	if not group or not group:IsA("GuiObject") then
		log:WarnOnce("airdrop", "spectate is missing the airdrop group; spectators cannot call in an airdrop")
		return
	end
	local offer = MatchOffersConfig.SpectatorAirdrop
	local robux = bindPrice(group, "airdrop_button", ShopText.RobuxAmount(offer.Product, offer.Robux), function()
		PromptProduct:Fire({ kind = "spectatorAirdrop" })
	end)
	local medals = bindPrice(group, "airdrop_medals_button", Format.Comma(offer.Medals), function()
		CallAirdrop:Fire({})
	end)
	if not robux or not medals then
		log:WarnOnce("airdrop_buttons", "spectate/airdrop is missing airdrop_button or airdrop_medals_button")
	end
	addOffer(root, "airdrop", group, CALL_READY_ATTRIBUTE)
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
	local shown = if group and group:IsA("GuiObject") then group else robux
	if not shown then
		log:WarnOnce("take_over", "MatchHud HUD_1/spectate/take_over is missing; spectators cannot take over a bot")
		return
	end
	addOffer(root, "take_over", shown, CAN_TAKE_OVER_ATTRIBUTE)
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

-- `follow_prev` and `follow_next` step the camera through the living tanks (ArenaContext.CycleFollow).
local function bindFollow(root: Instance)
	for _, pair in FOLLOW_BUTTONS do
		local name, step = pair.name, pair.step
		local found = root:FindFirstChild(name)
		if not found or not found:IsA("GuiButton") then
			log:WarnOnce(name, "spectate is missing %s; spectators switch tanks with Q/E or the D-pad", name)
			continue
		end
		HudWidgets.PressFeedback(found)
		found.Activated:Connect(function()
			ArenaContext.CycleFollow(step)
			if lastView then
				HudSpectate.Paint(lastView)
			end
		end)
		table.insert(ui.follow, found)
	end
end

function HudSpectate.Bind(root: Instance?)
	if not root or not root:IsA("GuiObject") then
		log:WarnOnce(
			"spectate",
			"MatchHud HUD_1/spectate is missing; a destroyed player has no spectate panel or LEAVE"
		)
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
	local emote = root:FindFirstChild("emote_button")
	ui.emote = if emote and emote:IsA("GuiObject") then emote else nil
	bindTakeOver(root)
	bindAirdrop(root)
	bindFollow(root)
	paintOffers()
	local button = HudWidgets.Find(root, "leave_button")
	if not button or not button:IsA("GuiButton") then
		log:WarnOnce("leave_button", "MatchHud HUD_1/spectate/leave_button is missing; spectators have no LEAVE button")
		return
	end
	for _, name in LEAVE_LABELS do
		local found = button:FindFirstChild(name, true)
		if found and found:IsA("TextLabel") then
			ui.leaveLabel = found
			ui.leaveText = found.Text
			break
		end
	end
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		local function leave()
			local handlers = HudState.handlers
			if handlers then
				handlers.leave()
			end
		end
		-- A watcher gives nothing up by going, so nothing is asked.
		if ArenaContext.watching then
			leave()
			return
		end
		HudConfirm.Open(leave, LEAVE_TEXT)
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
	local phase = ArenaContext.roundPhase
	local watcher = view.watching and not view.participant and (phase == "Countdown" or phase == "Active")
	local out = watcher
		or view.participant
			and not view.alive
			and phase == "Active"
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
	if ui.emote then
		ui.emote.Visible = not watcher
	end
	if ui.leaveLabel then
		ui.leaveLabel.Text = if watcher then STOP_TEXT else ui.leaveText
	end
	local followed = rowOf(view, ArenaContext.followUserId)
	local active = if followed and followed.alive then followed else rowOf(view, HudState.activeUserId)
	local format = if watcher then WATCHER_TEXT else WATCHING_TEXT
	local text = if active
		then string.format(format, string.upper(active.name))
		elseif watcher then WATCHER_WAITING_TEXT
		else WAITING_TEXT
	for _, watching in { ui.watching, ui.watchingShadow } do
		if watching then
			watching.Text = text
		end
	end
end

function HudSpectate.Reset()
	lastView = nil
	openOffer = nil
	paintOffers()
	if ui.root then
		ui.root.Visible = false
	end
end

return HudSpectate
