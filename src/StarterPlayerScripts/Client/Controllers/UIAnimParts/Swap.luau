--!strict
local TweenService = game:GetService("TweenService")

local parts = script.Parent
local Motion = require(parts:WaitForChild("Motion"))
local Fade = require(parts:WaitForChild("Fade"))

local SWAP_OUT_TIME = 0.16
local SWAP_IN_TIME = 0.30
local SWAP_OUT_SCALE = 0.82
local SWAP_IN_SCALE = 0.80
local SWAP_TILT = 5

local SWAP_OUT_EASE = TweenInfo.new(SWAP_OUT_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local SWAP_IN_EASE = TweenInfo.new(SWAP_IN_TIME, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local Swap = {}

-- Slot-scoped: a newer swap through the same key abandons the older one.
local swapTokens: { [Instance]: number } = {}

-- Object-scoped: a hide still in flight when the same object is dealt back in must not
-- hide it on completion (the rotating 2x pair hits this on every fast re-entry).
local objTokens: { [GuiObject]: number } = {}

local function bumpObject(obj: GuiObject): number
	local token = (objTokens[obj] or 0) + 1
	objTokens[obj] = token
	return token
end

-- Scale, fade and rotation only: callers' slots may sit under a layout that owns
-- Position and Size.
local function dealIn(obj: GuiObject)
	bumpObject(obj)
	local uiScale, base = Motion.ScaleOf(obj)

	if Motion.IsReduced() then
		uiScale.Scale = base
		Fade.Fade(obj, 0)
		obj.Visible = true
		return
	end

	uiScale.Scale = base * SWAP_IN_SCALE
	obj.Rotation = -SWAP_TILT
	Fade.Fade(obj, 1)
	obj.Visible = true

	TweenService:Create(uiScale, SWAP_IN_EASE, { Scale = base }):Play()
	TweenService:Create(obj, SWAP_IN_EASE, { Rotation = 0 }):Play()
	Fade.Fade(obj, 0, SWAP_IN_TIME)
end

-- Rest state is restored before hiding: everything this runs on is shown again later
-- and would otherwise come back shrunk and transparent.
local function dealOut(obj: GuiObject, onDone: (() -> ())?)
	if Motion.IsReduced() then
		obj.Visible = false
		Fade.Fade(obj, 0)
		if onDone then onDone() end
		return
	end

	local token = bumpObject(obj)
	local uiScale, base = Motion.ScaleOf(obj)
	local shrink = TweenService:Create(uiScale, SWAP_OUT_EASE, { Scale = base * SWAP_OUT_SCALE })
	Fade.Fade(obj, 1, SWAP_OUT_TIME, SWAP_OUT_EASE)
	shrink:Play()
	shrink.Completed:Once(function()
		if objTokens[obj] ~= token then return end
		if obj.Parent then
			obj.Visible = false
			uiScale.Scale = base
			obj.Rotation = 0
			Fade.Fade(obj, 0)
		end
		if onDone then onDone() end
	end)
end

function Swap.Show(obj: GuiObject?)
	if not (obj and obj:IsA("GuiObject")) then return end
	if obj.Visible then return end
	swapTokens[obj] = (swapTokens[obj] or 0) + 1
	dealIn(obj)
end

function Swap.Hide(obj: GuiObject?, onDone: (() -> ())?)
	if not (obj and obj:IsA("GuiObject")) then return end
	if not obj.Visible then
		if onDone then onDone() end
		return
	end
	local token = (swapTokens[obj] or 0) + 1
	swapTokens[obj] = token
	dealOut(obj, function()
		if swapTokens[obj] ~= token then return end
		if onDone then onDone() end
	end)
end

-- Sequential, not a crossfade: the two faces share a slot, and fading them through one
-- another shows both half-lit and overlapping.
function Swap.Swap(key: Instance, outObj: GuiObject?, inObj: GuiObject?)
	local token = (swapTokens[key] or 0) + 1
	swapTokens[key] = token

	local function bringIn()
		if swapTokens[key] ~= token then return end
		if not (inObj and inObj:IsA("GuiObject") and inObj.Parent) then return end
		dealIn(inObj)
	end

	if not (outObj and outObj:IsA("GuiObject") and outObj.Visible) then
		bringIn()
		return
	end

	dealOut(outObj, function()
		if swapTokens[key] ~= token then return end
		bringIn()
	end)
end

return Swap
