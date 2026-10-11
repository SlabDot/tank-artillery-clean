--!strict
-- Acts out what a guide asks for: a mouse pointer on a computer, a finger on a touch screen, that glides to a
-- button and taps it, or presses and drags along a path, over and over. The pieces are authored in the guide's
-- ScreenGui: `hand` (an ImageLabel with a UIScale, its two images in the `Mouse` and `Touch` attributes and where
-- each one's tip sits in `MouseTip` and `TouchTip`) and `hand_ripple` (the ring a tap leaves). This only moves them.
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

-- One tap: glide in, press, let go, rest, fade, and again.
local TAP_SECONDS = 1.8
local TAP_ARRIVE = 0.55
local TAP_PRESS = 0.7
local TAP_RELEASE = 0.85
local TAP_FADE = 1.5
-- One drag: appear, press, pull along the path, let go, fade, and again.
local DRAG_SECONDS = 2.6
local DRAG_PRESS = 0.4
local DRAG_MOVE = 0.55
local DRAG_RELEASE = 1.75
local DRAG_FADE = 2.2
-- Where a tap comes in from, relative to its target, in pixels.
local TAP_FROM = Vector2.new(70, 80)
local PRESS_SCALE = 0.82
local RIPPLE_SECONDS = 0.45
local RIPPLE_FROM, RIPPLE_TO = 18, 90

export type Point = GuiObject | () -> Vector2?
export type Hand = {
	screen: ScreenGui,
	image: ImageLabel,
	scale: UIScale?,
	ripple: GuiObject?,
	connection: RBXScriptConnection?,
}

local GuideHand = {}

local function touchOnly(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- `point` on the guide screen, in its pixels; nil while it is gone or hidden.
local function resolve(point: Point, screen: ScreenGui): Vector2?
	if typeof(point) ~= "Instance" then
		return (point :: () -> Vector2?)()
	end
	local object = point :: GuiObject
	if not object.Parent or not object.Visible or object.AbsoluteSize.X <= 0 then
		return nil
	end
	local center = object.AbsolutePosition + object.AbsoluteSize / 2
	local owner = object:FindFirstAncestorOfClass("ScreenGui")
	if owner and owner.IgnoreGuiInset ~= screen.IgnoreGuiInset then
		local inset = GuiService:GetGuiInset()
		center += if screen.IgnoreGuiInset then inset else -inset
	end
	return center
end

local function dress(hand: Hand)
	local touch = touchOnly()
	local image = hand.image
	local art = image:GetAttribute(if touch then "Touch" else "Mouse")
	local tip = image:GetAttribute(if touch then "TouchTip" else "MouseTip")
	if type(art) == "string" then
		image.Image = art
	end
	if typeof(tip) == "Vector2" then
		image.AnchorPoint = tip
	end
end

local function place(hand: Hand, at: Vector2, alpha: number, pressed: boolean)
	local image = hand.image
	image.Visible = alpha > 0
	image.Position = UDim2.fromOffset(at.X, at.Y)
	image.ImageTransparency = 1 - alpha
	if hand.scale then
		hand.scale.Scale = if pressed then PRESS_SCALE else 1
	end
end

local function ripple(hand: Hand, at: Vector2, since: number)
	local ring = hand.ripple
	if not ring then
		return
	end
	local t = since / RIPPLE_SECONDS
	ring.Visible = t >= 0 and t < 1
	if not ring.Visible then
		return
	end
	local size = RIPPLE_FROM + (RIPPLE_TO - RIPPLE_FROM) * smooth(t)
	ring.Position = UDim2.fromOffset(at.X, at.Y)
	ring.Size = UDim2.fromOffset(size, size)
	ring.BackgroundTransparency = 0.6 + 0.4 * t
	local stroke = ring:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Transparency = t
	end
end

local function play(hand: Hand, frame: (number) -> ())
	GuideHand.Stop(hand)
	dress(hand)
	local started = os.clock()
	hand.connection = RunService.RenderStepped:Connect(function()
		frame(os.clock() - started)
	end)
end

-- The guide screen's authored hand, or nil if it has none.
function GuideHand.Bind(screen: ScreenGui): Hand?
	local image = screen:FindFirstChild("hand")
	if not image or not image:IsA("ImageLabel") then
		return nil
	end
	image.Visible = false
	local ripple = screen:FindFirstChild("hand_ripple")
	if ripple and ripple:IsA("GuiObject") then
		ripple.Visible = false
	end
	return {
		screen = screen,
		image = image,
		scale = image:FindFirstChildOfClass("UIScale"),
		ripple = if ripple and ripple:IsA("GuiObject") then ripple else nil,
	}
end

-- Taps `target` again and again until stopped.
function GuideHand.Tap(hand: Hand, target: Point)
	play(hand, function(elapsed: number)
		local at = resolve(target, hand.screen)
		if not at then
			place(hand, Vector2.zero, 0, false)
			ripple(hand, Vector2.zero, -1)
			return
		end
		local t = elapsed % TAP_SECONDS
		local from = at + TAP_FROM
		local position = from:Lerp(at, smooth(t / TAP_ARRIVE))
		local alpha = math.min(1, t / 0.2) * (1 - smooth((t - TAP_FADE) / (TAP_SECONDS - TAP_FADE)))
		place(hand, position, alpha, t >= TAP_PRESS and t < TAP_RELEASE)
		ripple(hand, at, t - TAP_PRESS)
	end)
end

-- Presses at `from`, drags to `to` and lets go, again and again until stopped.
function GuideHand.Drag(hand: Hand, from: Point, to: Point)
	play(hand, function(elapsed: number)
		local a, b = resolve(from, hand.screen), resolve(to, hand.screen)
		if not a or not b then
			place(hand, Vector2.zero, 0, false)
			return
		end
		local t = elapsed % DRAG_SECONDS
		local position = a:Lerp(b, smooth((t - DRAG_MOVE) / (DRAG_RELEASE - DRAG_MOVE)))
		local alpha = math.min(1, t / 0.25) * (1 - smooth((t - DRAG_FADE) / (DRAG_SECONDS - DRAG_FADE)))
		place(hand, position, alpha, t >= DRAG_PRESS and t < DRAG_RELEASE)
		ripple(hand, a, t - DRAG_PRESS)
	end)
end

function GuideHand.Stop(hand: Hand)
	local connection = hand.connection
	if connection then
		connection:Disconnect()
		hand.connection = nil
	end
	hand.image.Visible = false
	if hand.ripple then
		hand.ripple.Visible = false
	end
end

return GuideHand
