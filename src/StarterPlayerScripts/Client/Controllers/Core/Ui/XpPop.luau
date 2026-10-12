--!strict
-- "+N XP" with the XP-up icon, popping beside an XP bar and floating up as it fades. Cloned from the authored
-- ReplicatedStorage.Assets.XpGain into the bar's own ScreenGui.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")

local TEMPLATE = "XpGain"
local POP_FROM = 0.4
local POP_SECONDS = 0.25
local RISE = 46
local HOLD_SECONDS = 0.7
local FADE_SECONDS = 0.6
-- Pixels between the bar's right end and the pop.
local GAP = 8

local XpPop = {}

local function tween(target: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?, delay: number?)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, delay or 0)
	TweenService:Create(target, info, goal):Play()
end

function XpPop.Play(bar: GuiObject, amount: number)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local template = assets and assets:FindFirstChild(TEMPLATE)
	local screen = bar:FindFirstAncestorWhichIsA("LayerCollector")
	if amount <= 0 or not template or not template:IsA("GuiObject") or not screen then
		return
	end
	local pop = template:Clone()
	local fit = ScreenFit.Scale()
	pop.Size = UDim2.fromOffset(template.Size.X.Offset * fit, template.Size.Y.Offset * fit)
	local at = bar.AbsolutePosition - screen.AbsolutePosition
	local x, y = at.X + bar.AbsoluteSize.X + GAP, at.Y + bar.AbsoluteSize.Y / 2
	pop.Position = UDim2.fromOffset(x, y)
	for _, name in { "amount_text", "amount_text_shadow" } do
		local label = pop:FindFirstChild(name)
		if label and label:IsA("TextLabel") then
			label.Text = `+{Format.Comma(amount)} XP`
			tween(label, FADE_SECONDS, { TextTransparency = 1 }, nil, POP_SECONDS + HOLD_SECONDS)
			local stroke = label:FindFirstChildOfClass("UIStroke")
			if stroke then
				tween(stroke, FADE_SECONDS, { Transparency = 1 }, nil, POP_SECONDS + HOLD_SECONDS)
			end
		end
	end
	local icon = pop:FindFirstChild("icon")
	if icon and icon:IsA("ImageLabel") then
		tween(icon, FADE_SECONDS, { ImageTransparency = 1 }, nil, POP_SECONDS + HOLD_SECONDS)
	end
	local scale = pop:FindFirstChildOfClass("UIScale")
	if scale then
		scale.Scale = POP_FROM
		tween(scale, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	pop.Parent = screen
	tween(pop, POP_SECONDS + HOLD_SECONDS + FADE_SECONDS, { Position = UDim2.fromOffset(x, y - RISE * fit) })
	task.delay(POP_SECONDS + HOLD_SECONDS + FADE_SECONDS, function()
		pop:Destroy()
	end)
end

return XpPop
