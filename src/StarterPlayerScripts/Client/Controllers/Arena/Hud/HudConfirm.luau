--!strict
local Players = game:GetService("Players")

local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local HudFx = require("./HudFx")
local HudStyle = require("./HudStyle")
local HudWidgets = require("./HudWidgets")

local ROOT_NAME = "Confirm"
-- Set on match servers for players who came as a party: leaving alone splits it.
local IN_PARTY_ATTRIBUTE = "InParty"
local PARTY_NOTE = " You'll also leave your party."

local HudConfirm = {}

local log = Log.new("HudConfirm")

export type Text = { title: string?, message: string?, confirm: string?, stay: string? }

local ui: {
	root: GuiObject?,
	panel: GuiObject?,
	title: TextLabel?,
	message: TextLabel?,
	confirm: TextLabel?,
	stay: TextLabel?,
} = {}
-- The authored wording, put back for the next prompt after a custom one.
local defaults: Text = {}
local onConfirm: (() -> ())? = nil

local function close()
	onConfirm = nil
	if ui.root then
		ui.root.Visible = false
	end
end

local function keepPlaying()
	if ui.root and ui.root.Visible then
		Sfx.Play("UI_Close")
	end
	close()
end

local function bindButton(panel: Instance, name: string, callback: () -> ())
	local button = HudWidgets.Find(panel, name)
	if not button or not button:IsA("GuiButton") then
		log:WarnOnce(
			`Confirm/panel/{name}`,
			"MatchLeaveConfirm Confirm/panel/%s is missing; that button does nothing",
			name
		)
		return
	end
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(callback)
end

local function setText(label: TextLabel?, text: string?)
	if label and text then
		label.Text = text
	end
end

-- Asks before leaving the match; `confirm` runs only on the confirm button. `text` replaces the authored wording.
function HudConfirm.Open(confirm: () -> (), text: Text?)
	local root = ui.root
	if not root then
		confirm()
		return
	end
	setText(ui.title, text and text.title or defaults.title)
	local message = text and text.message or defaults.message
	local inParty = Players.LocalPlayer:GetAttribute(IN_PARTY_ATTRIBUTE) == true
	setText(ui.message, if message and inParty then message .. PARTY_NOTE else message)
	setText(ui.confirm, text and text.confirm or defaults.confirm)
	setText(ui.stay, text and text.stay or defaults.stay)
	onConfirm = confirm
	root.Visible = true
	if ui.panel then
		HudFx.Pop(ui.panel, HudStyle.Motion.PanelPop)
	end
	Sfx.Play("UI_Open")
end

function HudConfirm.Close()
	close()
end

function HudConfirm.Bind(gui: Instance)
	local root = HudWidgets.Find(gui, ROOT_NAME)
	local panel = root and HudWidgets.Find(root, "panel")
	if not root or not panel then
		log:WarnOnce("Confirm/panel", "MatchLeaveConfirm Confirm/panel is missing; leaving will not ask first")
		return
	end
	ui.root, ui.panel = root, panel
	root.Visible = false
	local title = panel:FindFirstChild("title")
	local message = HudWidgets.Find(panel, "message")
	local giveUp = panel:FindFirstChild("give_up_button")
	local confirmText = giveUp and giveUp:FindFirstChildWhichIsA("TextLabel", true)
	ui.title = if title and title:IsA("TextLabel") then title else nil
	ui.message = if message and message:IsA("TextLabel") then message else nil
	ui.confirm = confirmText
	local stay = panel:FindFirstChild("stay_button")
	ui.stay = stay and stay:FindFirstChildWhichIsA("TextLabel", true)
	local kept = math.floor(GameConfig.Payouts.LeftMultiplier * 100 + 0.5)
	defaults = {
		title = if ui.title then ui.title.Text else nil,
		message = `You'll lose this match and keep only {kept}% of your rewards.`,
		confirm = if confirmText then confirmText.Text else nil,
		stay = if ui.stay then ui.stay.Text else nil,
	}
	setText(ui.message, defaults.message)
	bindButton(panel, "give_up_button", function()
		local confirm = onConfirm
		close()
		if confirm then
			confirm()
		end
	end)
	bindButton(panel, "stay_button", keepPlaying)
	local shade = HudWidgets.Find(root, "shade")
	if shade and shade:IsA("GuiButton") then
		shade.Activated:Connect(keepPlaying)
	end
end

return HudConfirm
