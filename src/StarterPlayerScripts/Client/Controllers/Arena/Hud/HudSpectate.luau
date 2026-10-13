--!strict

local HudConfirm = require("./HudConfirm")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWidgets = require("./HudWidgets")

local WATCHING_TEXT = "SPECTATING · %s"
local WAITING_TEXT = "SPECTATING"
local LEAVE_TEXT: HudConfirm.Text = {
	title = "LEAVE MATCH?",
	message = "You keep everything you earned this match.",
	confirm = "LEAVE",
	stay = "KEEP WATCHING",
}

-- Shown once the player's tank is destroyed while the round goes on: whose turn the camera is following, and a LEAVE
-- that asks first (nothing is given up by then, but a party is).
local HudSpectate = {}

local ui: { root: GuiObject?, watching: TextLabel? } = {}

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

function HudSpectate.Paint(view: HudTypes.View)
	local root = ui.root
	if not root then
		return
	end
	local out = view.participant and not view.alive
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
