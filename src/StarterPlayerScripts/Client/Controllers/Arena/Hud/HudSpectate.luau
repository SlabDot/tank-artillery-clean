--!strict

local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWidgets = require("./HudWidgets")

local TITLE = "YOU'RE OUT · SPECTATING"
local WAITING_TEXT = "WATCHING THE BATTLE"
local TEAM_HINT = "STAY TO SHARE YOUR TEAM'S WIN!"
local SOLO_HINT = "LEAVE ANY TIME - YOU KEEP WHAT YOU EARNED"

-- Shown once the player's tank is destroyed while the round goes on: whose turn it is, whether their team can still
-- win, and a LEAVE that needs no confirming because nothing is given up by then.
local HudSpectate = {}

local ui: { root: GuiObject?, watching: TextLabel?, hint: TextLabel? } = {}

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

local function teamStillUp(view: HudTypes.View): boolean
	local mine = rowOf(view, view.meUserId)
	if not mine then
		return false
	end
	for _, row in view.rows do
		if row.userId ~= view.meUserId and row.team == mine.team and row.alive then
			return true
		end
	end
	return false
end

function HudSpectate.Bind(root: Instance?)
	if not root or not root:IsA("GuiObject") then
		warn("[HudSpectate] MatchHud is missing HUD_1/spectate; a destroyed player has no LEAVE")
		return
	end
	ui.root = root
	root.Visible = false
	local title = label(root, "title_text")
	if title then
		title.Text = TITLE
	end
	ui.watching = label(root, "watching_text")
	ui.hint = label(root, "hint_text")
	local button = HudWidgets.Find(root, "leave_button")
	if not button or not button:IsA("GuiButton") then
		warn("[HudSpectate] spectate is missing leave_button")
		return
	end
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		local handlers = HudState.handlers
		if handlers then
			Sfx.Play("UI_Close")
			handlers.leave()
		end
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
		ui.watching.Text = if active then `{string.upper(active.name)}'S TURN` else WAITING_TEXT
	end
	if ui.hint then
		ui.hint.Text = if teamStillUp(view) then TEAM_HINT else SOLO_HINT
	end
end

function HudSpectate.Reset()
	if ui.root then
		ui.root.Visible = false
	end
end

return HudSpectate
