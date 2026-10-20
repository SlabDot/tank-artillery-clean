--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local ShopText = require("../../Shop/Views/ShopText")
local HudFx = require("./HudFx")
local HudWidgets = require("./HudWidgets")

local PromptProduct = Packet("PromptProduct")
local DeclineRespawn = Packet("DeclineRespawn")

-- Set by RoundService while a destroyed stage player may respawn: the server time the countdown runs out.
local RESPAWN_ENDS_ATTRIBUTE = "RespawnEndsAt"
local OFFER = MatchOffersConfig.StageRespawn
local TICK_SECONDS = 0.05
local COUNT_STYLE = "White"
local COUNT_URGENT_STYLE = "Red"
local URGENT_SECONDS = 3
local URGENT_FILL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 170, 150)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 72, 56)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(196, 24, 20)),
})
local COUNT_PUNCH = 1.15
local SHADE_SECONDS = 0.3
local TITLE_SLAM = 2.4
local TITLE_SECONDS = 0.35
local BUTTON_DELAY = 0.35

-- The CONTINUE? moment a Campaign or Daily Challenge stage pauses on once your tank is destroyed: the screen dims, a
-- big countdown drains, RESPAWN buys your tank back (MatchOffersConfig.StageRespawn) and NO THANKS ends the stage.
local HudContinue = {}

local log = Log.new("HudContinue")

type Ui = {
	root: GuiObject?,
	shade: GuiObject?,
	shadeRest: number,
	title: TextLabel?,
	titleShadow: TextLabel?,
	count: TextLabel?,
	countShadow: TextLabel?,
	fill: GuiObject?,
	fillGradient: UIGradient?,
	fillColor: ColorSequence?,
	respawn: GuiButton?,
}

local ui: Ui = { shadeRest = 0 }
local token = 0

local function endsAt(): number?
	local value = Players.LocalPlayer:GetAttribute(RESPAWN_ENDS_ATTRIBUTE)
	return if type(value) == "number" then value else nil
end

local function runCountdown(shown: number)
	task.spawn(function()
		local last = -1
		while token == shown do
			local deadline = endsAt()
			if deadline then
				local remaining = math.max(0, deadline - Workspace:GetServerTimeNow())
				local fill = ui.fill
				if fill then
					fill.Size = UDim2.fromScale(math.clamp(remaining / OFFER.ContinueSeconds, 0, 1), 1)
				end
				local left = math.ceil(remaining)
				local count = ui.count
				if count and left ~= last then
					last = left
					local urgent = left <= URGENT_SECONDS
					count.Text = tostring(left)
					if ui.countShadow then
						ui.countShadow.Text = count.Text
						HudFx.Punch(ui.countShadow, COUNT_PUNCH)
					end
					TextStyle.Apply(count, if urgent then COUNT_URGENT_STYLE else COUNT_STYLE)
					HudFx.Punch(count, COUNT_PUNCH)
					local gradient = ui.fillGradient
					if gradient and ui.fillColor then
						gradient.Color = if urgent then URGENT_FILL else ui.fillColor
					end
				end
			end
			task.wait(TICK_SECONDS)
		end
	end)
end

local function enter(shown: number)
	local shade = ui.shade
	if shade then
		shade.BackgroundTransparency = 1
		UiTheme.Tween(shade, SHADE_SECONDS, { BackgroundTransparency = ui.shadeRest })
	end
	for _, title: TextLabel? in { ui.title, ui.titleShadow } do
		if title then
			local slam = HudFx.Factor(title, "Slam")
			slam.Value = TITLE_SLAM
			UiTheme.Tween(slam, TITLE_SECONDS, { Value = 1 }, Enum.EasingStyle.Back)
		end
	end
	if ui.respawn then
		HudFx.Pop(ui.respawn, 0, BUTTON_DELAY)
	end
	Sfx.Play("UI_Pop")
	runCountdown(shown)
end

local function paint()
	local root = ui.root
	if not root then
		return
	end
	local open = endsAt() ~= nil
	if root.Visible == open then
		return
	end
	token += 1
	root.Visible = open
	if open then
		enter(token)
	end
end

local function bindButton(root: Instance, name: string, action: () -> ()): GuiButton?
	local found = HudWidgets.Find(root, name)
	if not found or not found:IsA("GuiButton") then
		log:WarnOnce(
			`continue_panel/{name}`,
			"MatchHud HUD_1/continue_panel/%s is missing; that button does nothing",
			name
		)
		return nil
	end
	HudWidgets.PressFeedback(found)
	found.Activated:Connect(action)
	return found
end

local function textAt(root: Instance, name: string): TextLabel?
	local found = HudWidgets.Find(root, name)
	return if found and found:IsA("TextLabel") then found else nil
end

function HudContinue.Bind(root: Instance?)
	if not root or not root:IsA("GuiObject") then
		log:WarnOnce(
			"continue_panel",
			"MatchHud HUD_1/continue_panel is missing; a destroyed stage player cannot respawn"
		)
		return
	end
	ui.root = root
	root.Visible = false
	local shade = HudWidgets.Find(root, "shade")
	if shade and shade:IsA("GuiObject") then
		ui.shade = shade
		ui.shadeRest = shade.BackgroundTransparency
	end
	ui.title = textAt(root, "title_text")
	ui.titleShadow = textAt(root, "title_text_shadow")
	ui.count = textAt(root, "count_text")
	ui.countShadow = textAt(root, "count_text_shadow")
	local fill = HudWidgets.Find(root, "timer_bar/fill")
	ui.fill = if fill and fill:IsA("GuiObject") then fill else nil
	local gradient = fill and fill:FindFirstChildOfClass("UIGradient")
	if gradient then
		ui.fillGradient = gradient
		ui.fillColor = gradient.Color
	end
	ui.respawn = bindButton(root, "respawn_button", function()
		PromptProduct:Fire({ kind = "stageRespawn" })
	end)
	local price = ui.respawn and HudWidgets.Find(ui.respawn, "price_text")
	if price and price:IsA("TextLabel") then
		price.Text = ShopText.RobuxAmount(OFFER.Product, OFFER.Robux)
	end
	bindButton(root, "decline_button", function()
		DeclineRespawn:Fire({})
		token += 1
		root.Visible = false
	end)
	Players.LocalPlayer:GetAttributeChangedSignal(RESPAWN_ENDS_ATTRIBUTE):Connect(paint)
	paint()
end

function HudContinue.Reset()
	token += 1
	if ui.root then
		ui.root.Visible = false
	end
end

return HudContinue
