--!strict
local TweenService = game:GetService("TweenService")

local STRIP_SECONDS = 0.45
local STRIP_OFF = UDim2.fromScale(1.2, 0)
local STRIP_PUNCH = 1.06
local PUNCH_SECONDS = 0.3

local TITLE_DELAY = 0.2
local TITLE_FROM = 2.4
local TITLE_SECONDS = 0.4
local SUBTITLE_DELAY = 0.35
local SUBTITLE_RISE = UDim2.fromScale(0, 0.25)
local SUBTITLE_SECONDS = 0.4
local TEXT_FADE_SECONDS = 0.15

-- Offsets are in the banner's own scale: X is screen widths, Y is banner heights (the banner is a thin strip).
local ROCKET_DELAY = 0.1
local ROCKET_FROM = UDim2.fromScale(-0.45, 3)
local ROCKET_FROM_TILT = -30
local ROCKET_SECONDS = 0.6
local BOB = UDim2.fromScale(0, -0.08)
local BOB_SECONDS = 1.2
local WOBBLE = 4
local WOBBLE_SECONDS = 1.7
local ROCKET_LAUNCH = UDim2.fromScale(0.6, -4)
local LAUNCH_SECONDS = 0.4

local LEAVE_STRIP_DELAY = 0.1
local LEAVE_STRIP_SECONDS = 0.35

type Text = { label: TextLabel, strokes: { UIStroke }, home: UDim2, scale: UIScale }

export type Banner = {
	root: GuiObject,
	strip: GuiObject,
	stripHome: UDim2,
	stripScale: UIScale,
	rocket: GuiObject?,
	rocketHome: UDim2,
	title: Text?,
	subtitle: Text?,
	loops: { Tween },
	token: number,
}

local DeathmatchBanner = {}

local function tween(
	target: Instance,
	seconds: number,
	props: { [string]: any },
	style: Enum.EasingStyle,
	direction: Enum.EasingDirection?
): Tween
	local info = TweenInfo.new(seconds, style, direction or Enum.EasingDirection.Out)
	local created = TweenService:Create(target, info, props)
	created:Play()
	return created
end

local function later(banner: Banner, seconds: number, callback: () -> ())
	local token = banner.token
	task.delay(seconds, function()
		if banner.token == token then
			callback()
		end
	end)
end

local function scaleOf(target: GuiObject): UIScale
	local existing = target:FindFirstChildOfClass("UIScale")
	if existing then
		return existing
	end
	local scale = Instance.new("UIScale")
	scale.Name = "Motion"
	scale.Parent = target
	return scale
end

local function textOf(parent: Instance, name: string): Text?
	local label = parent:FindFirstChild(name)
	if not label or not label:IsA("TextLabel") then
		return nil
	end
	local strokes = {}
	for _, child in label:GetChildren() do
		if child:IsA("UIStroke") then
			table.insert(strokes, child)
		end
	end
	return { label = label, strokes = strokes, home = label.Position, scale = scaleOf(label) }
end

local function fadeText(text: Text?, visible: boolean, seconds: number)
	if not text then
		return
	end
	local value = if visible then 0 else 1
	if seconds <= 0 then
		text.label.TextTransparency = value
		for _, stroke in text.strokes do
			stroke.Transparency = value
		end
		return
	end
	tween(text.label, seconds, { TextTransparency = value }, Enum.EasingStyle.Quad)
	for _, stroke in text.strokes do
		tween(stroke, seconds, { Transparency = value }, Enum.EasingStyle.Quad)
	end
end

local function stopLoops(banner: Banner)
	for _, loop in banner.loops do
		loop:Cancel()
	end
	table.clear(banner.loops)
end

local function hover(banner: Banner, rocket: GuiObject)
	local bob = TweenInfo.new(BOB_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local wobble = TweenInfo.new(WOBBLE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local bobbing = TweenService:Create(rocket, bob, { Position = banner.rocketHome + BOB })
	local wobbling = TweenService:Create(rocket, wobble, { Rotation = WOBBLE })
	bobbing:Play()
	wobbling:Play()
	table.insert(banner.loops, bobbing)
	table.insert(banner.loops, wobbling)
end

function DeathmatchBanner.Bind(root: GuiObject): Banner?
	local strip = root:FindFirstChild("Background")
	if not strip or not strip:IsA("GuiObject") then
		return nil
	end
	local rocket = root:FindFirstChild("Rocket")
	local rocketImage = if rocket and rocket:IsA("GuiObject") then rocket else nil
	return {
		root = root,
		strip = strip,
		stripHome = strip.Position,
		stripScale = scaleOf(strip),
		rocket = rocketImage,
		rocketHome = if rocketImage then rocketImage.Position else UDim2.new(),
		title = textOf(strip, "title_text"),
		subtitle = textOf(strip, "subtitle_text"),
		loops = {},
		token = 0,
	}
end

function DeathmatchBanner.Hide(banner: Banner)
	banner.token += 1
	stopLoops(banner)
	banner.root.Visible = false
	banner.strip.Position = banner.stripHome
	banner.stripScale.Scale = 1
	if banner.rocket then
		banner.rocket.Position = banner.rocketHome
		banner.rocket.Rotation = 0
	end
	for _, text in { banner.title, banner.subtitle } :: { Text? } do
		if text then
			text.label.Position = text.home
			text.scale.Scale = 1
			fadeText(text, true, 0)
		end
	end
end

-- The strip slams in from the left, the title punches down onto it and the rocket swoops up to hover above.
function DeathmatchBanner.Play(banner: Banner)
	DeathmatchBanner.Hide(banner)
	local title, subtitle, rocket = banner.title, banner.subtitle, banner.rocket
	banner.strip.Position = banner.stripHome - STRIP_OFF
	fadeText(title, false, 0)
	fadeText(subtitle, false, 0)
	if subtitle then
		subtitle.label.Position = subtitle.home + SUBTITLE_RISE
	end
	if rocket then
		rocket.Position = banner.rocketHome + ROCKET_FROM
		rocket.Rotation = ROCKET_FROM_TILT
	end
	banner.root.Visible = true

	tween(banner.strip, STRIP_SECONDS, { Position = banner.stripHome }, Enum.EasingStyle.Quint)
	if title then
		later(banner, TITLE_DELAY, function()
			title.scale.Scale = TITLE_FROM
			fadeText(title, true, TEXT_FADE_SECONDS)
			tween(title.scale, TITLE_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end)
		later(banner, TITLE_DELAY + TITLE_SECONDS * 0.5, function()
			banner.stripScale.Scale = STRIP_PUNCH
			tween(banner.stripScale, PUNCH_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end)
	end
	if subtitle then
		later(banner, SUBTITLE_DELAY, function()
			fadeText(subtitle, true, SUBTITLE_SECONDS)
			tween(subtitle.label, SUBTITLE_SECONDS, { Position = subtitle.home }, Enum.EasingStyle.Quint)
		end)
	end
	if rocket then
		later(banner, ROCKET_DELAY, function()
			tween(rocket, ROCKET_SECONDS, { Position = banner.rocketHome, Rotation = -WOBBLE }, Enum.EasingStyle.Quint)
		end)
		later(banner, ROCKET_DELAY + ROCKET_SECONDS, function()
			hover(banner, rocket)
		end)
	end
end

-- The rocket launches off the way it points, the text fades and the strip whips off to the right.
-- Returns how long that takes.
function DeathmatchBanner.Leave(banner: Banner): number
	banner.token += 1
	stopLoops(banner)
	local accelerate = Enum.EasingDirection.In
	if banner.rocket then
		local target = banner.rocket.Position + ROCKET_LAUNCH
		tween(banner.rocket, LAUNCH_SECONDS, { Position = target, Rotation = 0 }, Enum.EasingStyle.Quad, accelerate)
	end
	fadeText(banner.title, false, TEXT_FADE_SECONDS)
	fadeText(banner.subtitle, false, TEXT_FADE_SECONDS)
	later(banner, LEAVE_STRIP_DELAY, function()
		local offscreen = banner.stripHome + STRIP_OFF
		tween(banner.strip, LEAVE_STRIP_SECONDS, { Position = offscreen }, Enum.EasingStyle.Quint, accelerate)
	end)
	return math.max(LAUNCH_SECONDS, LEAVE_STRIP_DELAY + LEAVE_STRIP_SECONDS)
end

return DeathmatchBanner
