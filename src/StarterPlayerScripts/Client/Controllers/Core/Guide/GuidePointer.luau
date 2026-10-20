--!strict
-- Spotlights what a guide wants pressed, the way the cruise game's tutorial does: a gold ring throbs round the
-- target and, for a HUD control, the rest of the screen dims to grey around a clear hole over it. A target is a HUD
-- control or a spot on screen (a tank in the arena). The pieces are authored in the guide's ScreenGui (`Overlay`
-- with `Top`/`Bottom`/`Left`/`Right`, and `highlight`); this only places and animates them.
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local DIM = 0.5
local DIM_FADE = TweenInfo.new(0.22)
local RING_PAD = 10
local RING_THICKNESS = 3.5
local RING_THROB = 1.2
local RING_SPEED = 4
-- The ring round a spot on screen, in pixels.
local SPOT_SIZE = 130
local SIDES = { "Top", "Bottom", "Left", "Right" }

export type Target = GuiObject | () -> Vector2?
export type Pointer = {
	screen: ScreenGui,
	ring: GuiObject,
	ringStroke: UIStroke?,
	overlay: GuiObject?,
	panels: { [string]: GuiObject },
	dimmed: boolean,
	dim: boolean,
	target: Target?,
	-- The ringed area this frame, in the guide screen's pixels; nil while nothing is ringed.
	hole: Rect?,
	connection: RBXScriptConnection?,
}

local GuidePointer = {}

local log = Log.new("GuidePointer")

-- `object`'s top-left in the guide screen's pixels. Measured against the screen's full-size `Overlay` frame rather
-- than the ScreenGui itself: a ScreenGui's AbsolutePosition shifts with its ScreenInsets mode, a frame's never does.
function GuidePointer.ToScreen(object: GuiObject, screen: ScreenGui): Vector2
	local overlay = screen:FindFirstChild("Overlay")
	local origin = if overlay and overlay:IsA("GuiObject") then overlay.AbsolutePosition else screen.AbsolutePosition
	return object.AbsolutePosition - origin
end

-- A viewport point (Camera:WorldToViewportPoint) in the guide screen's pixels. The guide screen ignores the safe area,
-- so on a notched phone its corner is not the viewport's, and an unconverted point lands off by the notch.
function GuidePointer.FromViewport(point: Vector2, screen: ScreenGui): Vector2
	local overlay = screen:FindFirstChild("Overlay")
	local origin = if overlay and overlay:IsA("GuiObject") then overlay.AbsolutePosition else screen.AbsolutePosition
	return point - GuiService:GetGuiInset() - origin
end

-- The x a centred box `width` wide may take on the guide screen without running under a notch: inside `safe`, a
-- frame on a screen that keeps to the device's safe area, or the whole screen without one.
function GuidePointer.ClampX(x: number, width: number, screen: ScreenGui, safe: GuiObject?): number
	local left, right = 0, screen.AbsoluteSize.X
	if safe and safe.AbsoluteSize.X > 0 then
		left = GuidePointer.ToScreen(safe, screen).X
		right = left + safe.AbsoluteSize.X
	end
	return math.clamp(x, left + width / 2, math.max(left + width / 2, right - width / 2))
end

-- Whether `object` can really be seen: it and every frame above it visible, its ScreenGui enabled, and it on
-- screen. A button inside a closed panel, or one slid off screen with its HUD, must never be pointed at.
function GuidePointer.Shown(object: GuiObject): boolean
	if object.AbsoluteSize.X <= 0 or object.AbsoluteSize.Y <= 0 then
		return false
	end
	local node: Instance? = object
	while node do
		if node:IsA("GuiObject") then
			if not node.Visible then
				return false
			end
		elseif node:IsA("LayerCollector") then
			if not node.Enabled then
				return false
			end
			local view = node.AbsoluteSize
			local at, size = object.AbsolutePosition, object.AbsoluteSize
			return at.X + size.X > 0 and at.Y + size.Y > -60 and at.X < view.X and at.Y < view.Y
		end
		node = node.Parent
	end
	return false
end

local function setDim(pointer: Pointer, on: boolean)
	if pointer.dimmed == on then
		return
	end
	pointer.dimmed = on
	for _, panel in pointer.panels do
		TweenService:Create(panel, DIM_FADE, { BackgroundTransparency = if on then DIM else 1 }):Play()
	end
end

local function hide(pointer: Pointer)
	pointer.ring.Visible = false
	pointer.hole = nil
	setDim(pointer, false)
end

-- Frames the hole (x, y, w, h, in the overlay's pixels) with the four dim panels.
local function frameHole(pointer: Pointer, x: number, y: number, w: number, h: number)
	local overlay = pointer.overlay
	local panels = pointer.panels
	if not overlay or not panels.Top then
		return
	end
	local size = overlay.AbsoluteSize
	panels.Top.Position = UDim2.fromOffset(0, 0)
	panels.Top.Size = UDim2.fromOffset(size.X, math.max(0, y))
	panels.Bottom.Position = UDim2.fromOffset(0, y + h)
	panels.Bottom.Size = UDim2.fromOffset(size.X, math.max(0, size.Y - (y + h)))
	panels.Left.Position = UDim2.fromOffset(0, y)
	panels.Left.Size = UDim2.fromOffset(math.max(0, x), h)
	panels.Right.Position = UDim2.fromOffset(x + w, y)
	panels.Right.Size = UDim2.fromOffset(math.max(0, size.X - (x + w)), h)
end

local function step(pointer: Pointer)
	local target = pointer.target
	if target == nil then
		hide(pointer)
		return
	end
	local origin: Vector2
	local size: Vector2
	if typeof(target) == "Instance" then
		local object = target :: GuiObject
		if not object.Parent or not GuidePointer.Shown(object) then
			hide(pointer)
			return
		end
		origin = GuidePointer.ToScreen(object, pointer.screen)
		size = object.AbsoluteSize
	else
		local point = (target :: () -> Vector2?)()
		if not point then
			hide(pointer)
			return
		end
		size = Vector2.new(SPOT_SIZE, SPOT_SIZE)
		origin = point - size / 2
	end
	local x, y = math.floor(origin.X - RING_PAD), math.floor(origin.Y - RING_PAD)
	local w, h = math.ceil(size.X + RING_PAD * 2), math.ceil(size.Y + RING_PAD * 2)
	frameHole(pointer, x, y, w, h)
	pointer.hole = Rect.new(x, y, x + w, y + h)
	setDim(pointer, pointer.dim)

	local t = os.clock()
	local ring = pointer.ring
	ring.Visible = true
	ring.AnchorPoint = Vector2.zero
	ring.Position = UDim2.fromOffset(x, y)
	ring.Size = UDim2.fromOffset(w, h)
	local stroke = pointer.ringStroke
	if stroke then
		stroke.Thickness = RING_THICKNESS + math.sin(t * RING_SPEED) * RING_THROB
		stroke.Transparency = 0.08 + (math.sin(t * RING_SPEED) + 1) * 0.08
	end
end

-- The guide screen's authored pieces, or nil if the ring is missing (the dimming is optional).
function GuidePointer.Bind(screen: ScreenGui): Pointer?
	local ring = screen:FindFirstChild("highlight")
	if not ring or not ring:IsA("GuiObject") then
		log:WarnOnce(screen.Name, "%s has no 'highlight' GuiObject; its guide shows no pointer", screen.Name)
		return nil
	end
	ring.Visible = false
	local overlay = screen:FindFirstChild("Overlay")
	local panels: { [string]: GuiObject } = {}
	for _, side in SIDES do
		local panel = overlay and overlay:FindFirstChild(side)
		if panel and panel:IsA("GuiObject") then
			-- Purely visual: the player can still press anything, the dim never sinks input.
			panel.Active = false
			panel.BackgroundTransparency = 1
			panels[side] = panel
		end
	end
	return {
		screen = screen,
		ring = ring,
		ringStroke = ring:FindFirstChildOfClass("UIStroke"),
		overlay = if overlay and overlay:IsA("GuiObject") then overlay else nil,
		panels = panels,
		dimmed = false,
		dim = false,
	}
end

-- Rings `target` (a HUD control, or a function giving a screen point each frame), dimming everything else when `dim`
-- is set; nil hides it all.
function GuidePointer.Show(pointer: Pointer, target: Target?, dim: boolean?)
	pointer.target = target
	pointer.dim = dim == true
	if target and not pointer.connection then
		pointer.connection = RunService.RenderStepped:Connect(function()
			step(pointer)
		end)
	elseif not target then
		local connection = pointer.connection
		if connection then
			connection:Disconnect()
			pointer.connection = nil
		end
		hide(pointer)
	end
end

return GuidePointer
