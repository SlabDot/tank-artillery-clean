--!strict
-- Big panels "take focus": the world blurs and every registered HUD part slides off screen until the
-- last focused panel closes. Panels call Focus/Unfocus with their own key; HUD controllers register
-- the frames that should move out of the way and the direction they leave in.
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")

local BLUR_SIZE = 18
local IN_SECONDS = 0.3
local OUT_SECONDS = 0.35

type Part = { frame: GuiObject, home: UDim2, away: UDim2 }

local UiFocus = {}

local holders: { [string]: boolean } = {}
local parts: { Part } = {}
local focused = false
local blur: BlurEffect? = nil

local function getBlur(): BlurEffect
	local effect = blur
	if not effect or not effect.Parent then
		local created = Instance.new("BlurEffect")
		created.Name = "UiFocusBlur"
		created.Size = 0
		created.Parent = Lighting
		effect = created
		blur = created
	end
	return effect :: BlurEffect
end

local function tween(target: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle)
	TweenService:Create(target, TweenInfo.new(seconds, style, Enum.EasingDirection.Out), props):Play()
end

local function apply()
	local want = next(holders) ~= nil
	if want == focused then
		return
	end
	focused = want
	tween(getBlur(), IN_SECONDS, { Size = if want then BLUR_SIZE else 0 }, Enum.EasingStyle.Quad)
	for _, part in parts do
		if want then
			tween(part.frame, IN_SECONDS, { Position = part.home + part.away }, Enum.EasingStyle.Quad)
		else
			tween(part.frame, OUT_SECONDS, { Position = part.home }, Enum.EasingStyle.Back)
		end
	end
end

-- `away` is the offset the frame slides by while a panel has focus (e.g. UDim2.fromScale(0, 1) = down).
function UiFocus.RegisterHud(frame: GuiObject, away: UDim2)
	table.insert(parts, { frame = frame, home = frame.Position, away = away })
end

function UiFocus.Focus(key: string)
	holders[key] = true
	apply()
end

-- Deferred so that swapping one panel for another (close then open) never flickers the HUD back in.
function UiFocus.Unfocus(key: string)
	holders[key] = nil
	task.defer(apply)
end

function UiFocus.IsFocused(): boolean
	return focused
end

return UiFocus
