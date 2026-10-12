--!strict
-- Acts out what a guide asks for: a big pointing finger, on every device, that glides to a
-- button and taps it, or presses and drags along a path, over and over. The pieces are authored in the guide's
-- ScreenGui: `hand` (an ImageLabel with a UIScale, its two images in the `Mouse` and `Touch` attributes and where
-- each one's tip sits in `MouseTip` and `TouchTip`) and `hand_ripple` (the ring a tap leaves). This only moves them.
local RunService = game:GetService("RunService")

local GuidePointer = require(script.Parent:WaitForChild("GuidePointer"))
local InputMode = require(script.Parent.Parent:WaitForChild("System"):WaitForChild("InputMode"))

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
-- How far a tap glides in from, in hand sizes, along the way the finger points.
local TAP_FROM = 1
-- Within this distance of the screen's middle the finger just points up.
local CENTRE_RADIUS = 40
local PRESS_SCALE = 0.82
local RIPPLE_SECONDS = 0.45
-- The tap ripple grows between these shares of the hand's size, so it scales with the screen as the hand does.
local RIPPLE_FROM, RIPPLE_TO = 0.23, 1.15

export type Point = GuiObject | () -> Vector2?
export type Hand = {
	screen: ScreenGui,
	image: ImageLabel,
	scale: UIScale?,
	ripple: GuiObject?,
	-- Where the fingertip sits in the art (0 to 1 on each axis).
	tip: Vector2,
	connection: RBXScriptConnection?,
}

local GuideHand = {}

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
	if not object.Parent or not GuidePointer.Shown(object) then
		return nil
	end
	return GuidePointer.ToScreen(object, screen) + object.AbsoluteSize / 2
end

local function dress(hand: Hand)
	local touch = InputMode.IsTouch()
	local image = hand.image
	local art = image:GetAttribute(if touch then "Touch" else "Mouse")
	local tip = image:GetAttribute(if touch then "TouchTip" else "MouseTip")
	if type(art) == "string" then
		image.Image = art
	end
	hand.tip = if typeof(tip) == "Vector2" then tip else Vector2.new(0.5, 0)
	image.AnchorPoint = Vector2.new(0.5, 0.5)
end

-- The way the finger points at `at`: out from the screen's middle, so the hand itself always lies on screen
-- (pointing down from above at a button along the bottom, in from the side at one along an edge).
local function pointing(hand: Hand, at: Vector2): Vector2
	local out = at - hand.screen.AbsoluteSize / 2
	return if out.Magnitude < CENTRE_RADIUS then Vector2.new(0, -1) else out.Unit
end

local function rotate(v: Vector2, degrees: number): Vector2
	local r = math.rad(degrees)
	local c, s = math.cos(r), math.sin(r)
	return Vector2.new(v.X * c - v.Y * s, v.X * s + v.Y * c)
end

-- Puts the fingertip on `at`, the art turned to point along `toward`. GUI rotation and UIScale both turn about the
-- centre, so the centre is placed back from the tip by the turned, scaled tip offset.
local function place(hand: Hand, at: Vector2, alpha: number, pressed: boolean, toward: Vector2)
	local image = hand.image
	local scale = if pressed then PRESS_SCALE else 1
	local degrees = math.deg(math.atan2(toward.X, -toward.Y))
	local tipOffset = (hand.tip - Vector2.new(0.5, 0.5)) * image.AbsoluteSize / (if hand.scale then hand.scale.Scale else 1)
	local centre = at - rotate(tipOffset * scale, degrees)
	image.Visible = alpha > 0
	image.Rotation = degrees
	image.Position = UDim2.fromOffset(centre.X, centre.Y)
	image.ImageTransparency = 1 - alpha
	if hand.scale then
		hand.scale.Scale = scale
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
	local handSize = hand.image.AbsoluteSize.Y / (if hand.scale then hand.scale.Scale else 1)
	local size = handSize * (RIPPLE_FROM + (RIPPLE_TO - RIPPLE_FROM) * smooth(t))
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
		tip = Vector2.new(0.5, 0),
	}
end

-- Taps `target` again and again until stopped.
function GuideHand.Tap(hand: Hand, target: Point)
	play(hand, function(elapsed: number)
		local at = resolve(target, hand.screen)
		if not at then
			place(hand, Vector2.zero, 0, false, Vector2.new(0, -1))
			ripple(hand, Vector2.zero, -1)
			return
		end
		local t = elapsed % TAP_SECONDS
		local toward = pointing(hand, at)
		local from = at - toward * TAP_FROM * hand.image.AbsoluteSize.Y
		local position = from:Lerp(at, smooth(t / TAP_ARRIVE))
		local alpha = math.min(1, t / 0.2) * (1 - smooth((t - TAP_FADE) / (TAP_SECONDS - TAP_FADE)))
		place(hand, position, alpha, t >= TAP_PRESS and t < TAP_RELEASE, toward)
		ripple(hand, at, t - TAP_PRESS)
	end)
end

-- Presses at `from`, drags to `to` and lets go, again and again until stopped.
function GuideHand.Drag(hand: Hand, from: Point, to: Point)
	play(hand, function(elapsed: number)
		local a, b = resolve(from, hand.screen), resolve(to, hand.screen)
		if not a or not b then
			place(hand, Vector2.zero, 0, false, Vector2.new(0, -1))
			return
		end
		local t = elapsed % DRAG_SECONDS
		local position = a:Lerp(b, smooth((t - DRAG_MOVE) / (DRAG_RELEASE - DRAG_MOVE)))
		local alpha = math.min(1, t / 0.25) * (1 - smooth((t - DRAG_FADE) / (DRAG_SECONDS - DRAG_FADE)))
		-- One way for the whole drag, so the hand never spins as it moves.
		place(hand, position, alpha, t >= DRAG_PRESS and t < DRAG_RELEASE, pointing(hand, a:Lerp(b, 0.5)))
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
