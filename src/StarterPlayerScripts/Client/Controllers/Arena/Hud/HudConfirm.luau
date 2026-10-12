--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.Core.GameConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)
local HudFx = require(script.Parent:WaitForChild("HudFx"))
local HudStyle = require(script.Parent:WaitForChild("HudStyle"))
local HudWidgets = require(script.Parent:WaitForChild("HudWidgets"))

local ROOT_NAME = "Confirm"

local HudConfirm = {}

local ui: { root: GuiObject?, panel: GuiObject? } = {}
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
		warn(`[HudConfirm] MatchLeaveConfirm is missing {name}`)
		return
	end
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(callback)
end

-- Asks before leaving the match; `confirm` runs only on GIVE UP.
function HudConfirm.Open(confirm: () -> ())
	local root = ui.root
	if not root then
		confirm()
		return
	end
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
		warn("[HudConfirm] MatchLeaveConfirm is missing Confirm/panel; leaving will not ask first")
		return
	end
	ui.root, ui.panel = root, panel
	root.Visible = false
	local message = HudWidgets.Find(panel, "message")
	if message and message:IsA("TextLabel") then
		local kept = math.floor(GameConfig.Payouts.LeftMultiplier * 100 + 0.5)
		message.Text = `You'll lose this match and keep only {kept}% of your rewards.`
	end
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
