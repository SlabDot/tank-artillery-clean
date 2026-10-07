--!strict
local TweenService = game:GetService("TweenService")

local FADE_IN_SECONDS = 0.3
local BACKDROP_FROM = 1.15
local BACKDROP_SECONDS = 0.8
local BACKDROP_DRIFT = 1.04
local BACKDROP_DRIFT_SECONDS = 3

local RIBBON_FROM = 2.2
local RIBBON_SECONDS = 0.45
local RIBBON_BREATHE = 1.035
local RIBBON_BREATHE_SECONDS = 1.1

local BADGE_DELAY = 0.35
local BADGE_SECONDS = 0.35
local BADGE_BUMP = 1.35

local BAR_DELAY = 0.4
local BAR_RISE = UDim2.fromScale(0, 0.06)
local BAR_SECONDS = 0.4
-- The XP bar starts filling once it has settled.
local FILL_DELAY = 0.6

local LEAVE_SECONDS = 0.35
local RIBBON_LIFT = UDim2.fromScale(0, -0.25)

type Faded = { object: Instance, key: string, base: number }

export type Splash = {
	root: GuiObject,
	backdrop: GuiObject?,
	backdropScale: UIScale?,
	ribbon: GuiObject?,
	ribbonHome: UDim2,
	ribbonScale: UIScale?,
	badge: GuiObject?,
	badgeScale: UIScale?,
	bar: GuiObject?,
	barHome: UDim2,
	faded: { Faded },
	fade: NumberValue,
	loops: { Tween },
	token: number,
}

local ResultSplash = {}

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

local function later(splash: Splash, seconds: number, callback: () -> ())
	local token = splash.token
	task.delay(seconds, function()
		if splash.token == token then
			callback()
		end
	end)
end

local function scaleOf(target: GuiObject?): UIScale?
	if not target then
		return nil
	end
	local existing = target:FindFirstChildOfClass("UIScale")
	if existing then
		return existing
	end
	local scale = Instance.new("UIScale")
	scale.Name = "Motion"
	scale.Parent = target
	return scale
end

local function guiChild(parent: Instance?, match: (Instance) -> boolean): GuiObject?
	if not parent then
		return nil
	end
	for _, child in parent:GetChildren() do
		if child:IsA("GuiObject") and match(child) then
			return child
		end
	end
	return nil
end

-- The splash has no CanvasGroup, so fading it means moving every part's own transparency from its authored value.
local function collectFaded(root: GuiObject): { Faded }
	local list: { Faded } = {}
	local function add(object: Instance)
		local keys: { string } = {}
		if object:IsA("UIStroke") then
			table.insert(keys, "Transparency")
		elseif object:IsA("ImageLabel") or object:IsA("ImageButton") then
			table.insert(keys, "ImageTransparency")
		elseif object:IsA("TextLabel") then
			table.insert(keys, "TextTransparency")
		end
		if object:IsA("GuiObject") and object.BackgroundTransparency < 1 then
			table.insert(keys, "BackgroundTransparency")
		end
		for _, key in keys do
			table.insert(list, { object = object, key = key, base = (object :: any)[key] })
		end
	end
	add(root)
	for _, descendant in root:GetDescendants() do
		add(descendant)
	end
	return list
end

local function stopLoops(splash: Splash)
	for _, loop in splash.loops do
		loop:Cancel()
	end
	table.clear(splash.loops)
end

-- `badgeName` is the level badge under `Background`; the ribbon is its `Title_Image` child (any capitalisation).
function ResultSplash.Bind(root: GuiObject, badgeName: string): Splash
	local backdrop = guiChild(root, function(child)
		return child.Name == "Background"
	end)
	local ribbon = guiChild(backdrop, function(child)
		return string.lower(child.Name) == "title_image"
	end)
	local badge = guiChild(backdrop, function(child)
		return child.Name == badgeName
	end)
	local bar = guiChild(backdrop, function(child)
		return child.Name == "ProgressBar/barbkg"
	end)
	local fade = Instance.new("NumberValue")
	fade.Value = 1
	local splash: Splash = {
		root = root,
		backdrop = backdrop,
		backdropScale = scaleOf(backdrop),
		ribbon = ribbon,
		ribbonHome = if ribbon then ribbon.Position else UDim2.new(),
		ribbonScale = scaleOf(ribbon),
		badge = badge,
		badgeScale = scaleOf(badge),
		bar = bar,
		barHome = if bar then bar.Position else UDim2.new(),
		faded = collectFaded(root),
		fade = fade,
		loops = {},
		token = 0,
	}
	fade.Changed:Connect(function(alpha: number)
		for _, item in splash.faded do
			(item.object :: any)[item.key] = 1 - (1 - item.base) * alpha
		end
	end)
	return splash
end

function ResultSplash.Hide(splash: Splash)
	splash.token += 1
	stopLoops(splash)
	splash.root.Visible = false
	splash.fade.Value = 1
	for _, scale in { splash.backdropScale, splash.ribbonScale, splash.badgeScale } :: { UIScale? } do
		if scale then
			scale.Scale = 1
		end
	end
	if splash.ribbon then
		splash.ribbon.Position = splash.ribbonHome
	end
	if splash.bar then
		splash.bar.Position = splash.barHome
	end
end

-- The backdrop fades in while settling from a zoom, the ribbon slams down onto it, then the level badge pops
-- and the XP bar rises. Returns the seconds until the bar is ready to fill.
function ResultSplash.Play(splash: Splash): number
	ResultSplash.Hide(splash)
	splash.fade.Value = 0
	local backdropScale, ribbonScale, badgeScale = splash.backdropScale, splash.ribbonScale, splash.badgeScale
	if backdropScale then
		backdropScale.Scale = BACKDROP_FROM
	end
	if ribbonScale then
		ribbonScale.Scale = RIBBON_FROM
	end
	if badgeScale then
		badgeScale.Scale = 0
	end
	if splash.bar then
		splash.bar.Position = splash.barHome + BAR_RISE
	end
	splash.root.Visible = true

	tween(splash.fade, FADE_IN_SECONDS, { Value = 1 }, Enum.EasingStyle.Quad)
	if backdropScale then
		tween(backdropScale, BACKDROP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Quint)
		later(splash, BACKDROP_SECONDS, function()
			local drift = TweenInfo.new(BACKDROP_DRIFT_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			local drifting = TweenService:Create(backdropScale, drift, { Scale = BACKDROP_DRIFT })
			drifting:Play()
			table.insert(splash.loops, drifting)
		end)
	end
	if ribbonScale then
		tween(ribbonScale, RIBBON_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		later(splash, RIBBON_SECONDS, function()
			local sine, inOut = Enum.EasingStyle.Sine, Enum.EasingDirection.InOut
			local info = TweenInfo.new(RIBBON_BREATHE_SECONDS, sine, inOut, -1, true)
			local breathing = TweenService:Create(ribbonScale, info, { Scale = RIBBON_BREATHE })
			breathing:Play()
			table.insert(splash.loops, breathing)
		end)
	end
	if badgeScale then
		later(splash, BADGE_DELAY, function()
			tween(badgeScale, BADGE_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end)
	end
	local bar = splash.bar
	if bar then
		later(splash, BAR_DELAY, function()
			tween(bar, BAR_SECONDS, { Position = splash.barHome }, Enum.EasingStyle.Quint)
		end)
	end
	return FILL_DELAY
end

-- A level-up: the badge jumps and settles.
function ResultSplash.Bump(splash: Splash)
	local scale = splash.badgeScale
	if not scale then
		return
	end
	scale.Scale = BADGE_BUMP
	tween(scale, BADGE_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
end

-- The ribbon lifts away while everything fades, then the splash hides.
function ResultSplash.Leave(splash: Splash)
	splash.token += 1
	stopLoops(splash)
	local style, direction = Enum.EasingStyle.Quad, Enum.EasingDirection.In
	tween(splash.fade, LEAVE_SECONDS, { Value = 0 }, style, direction)
	if splash.ribbon then
		tween(splash.ribbon, LEAVE_SECONDS, { Position = splash.ribbonHome + RIBBON_LIFT }, style, direction)
	end
	later(splash, LEAVE_SECONDS, function()
		ResultSplash.Hide(splash)
	end)
end

return ResultSplash
