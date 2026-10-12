--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local RoundConfig = require(ReplicatedStorage.Shared.Config.Match.RoundConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)
local UiFocus = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("UiFocus"))

local TITLE = SceneryConfig.Scenery.Title
local GUI_NAME = "MatchMapTitle"
local ROOT_NAME = "Map_Title"
local JANITOR_KEY = "MapTitle"
-- The map gets the screen to itself: the battle HUD waits off screen until the title lifts away.
local FOCUS_KEY = "MapTitle"
-- The name slams down from big and tilted; on impact a shockwave rings out and sparks burst, then the caption and
-- the mode pop in. After the hold it all lifts away.
local SLAM_FROM = 2.5
local SLAM_TILT = 8
local SLAM_SECONDS = 0.3
local SLAM_FADE_SECONDS = 0.12
local RING_FROM = 0.3
local RING_TO = 1.7
local RING_SECONDS = 0.55
local SPARK_SECONDS = 0.45
local SPARK_FADE_SECONDS = 0.35
local CAPTION_DELAY = 0.35
local DETAIL_DELAY = 0.45
local POP_SECONDS = 0.25
local POP_RISE = UDim2.fromScale(0, 0.06)
local EXIT_RISE = UDim2.fromScale(0, -0.06)

type Line = { main: TextLabel, shadow: TextLabel?, home: UDim2, shadowHome: UDim2 }
type Spark = { frame: GuiObject, home: UDim2, stroke: UIStroke? }
type Parts = {
	root: GuiObject,
	home: UDim2,
	name: Line,
	nameScale: UIScale,
	nameTilt: number,
	caption: Line?,
	detail: Line?,
	ring: GuiObject?,
	ringStroke: UIStroke?,
	sparks: { Spark },
}

local SceneryTitle = {}

local parts: Parts? = nil
local showToken = 0

local function tween(
	target: Instance,
	seconds: number,
	props: { [string]: any },
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?
)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	TweenService:Create(target, info, props):Play()
end

local function line(root: Instance, name: string): Line?
	local main = root:FindFirstChild(name)
	if not main or not main:IsA("TextLabel") then
		return nil
	end
	local shadow = root:FindFirstChild(`{name}_shadow`)
	local shadowLabel = if shadow and shadow:IsA("TextLabel") then shadow else nil
	return {
		main = main,
		shadow = shadowLabel,
		home = main.Position,
		shadowHome = if shadowLabel then shadowLabel.Position else UDim2.new(),
	}
end

local function bind(): Parts?
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local gui = playerGui and playerGui:FindFirstChild(GUI_NAME)
	local root = gui and gui:FindFirstChild(ROOT_NAME)
	local name = root and line(root, "name_text")
	local scale = name and name.main:FindFirstChildOfClass("UIScale")
	if not root or not root:IsA("GuiObject") or not name or not scale then
		warn(`[SceneryTitle] {GUI_NAME}/{ROOT_NAME}/name_text with a UIScale is missing`)
		return nil
	end
	local ring = root:FindFirstChild("shockwave")
	local ringObject = if ring and ring:IsA("GuiObject") then ring else nil
	local sparks: { Spark } = {}
	local holder = root:FindFirstChild("sparks")
	for _, item in if holder then holder:GetChildren() else {} do
		if item:IsA("GuiObject") then
			table.insert(sparks, { frame = item, home = item.Position, stroke = item:FindFirstChildOfClass("UIStroke") })
		end
	end
	return {
		root = root,
		home = root.Position,
		name = name,
		nameScale = scale,
		nameTilt = name.main.Rotation,
		caption = line(root, "caption_text"),
		detail = line(root, "detail_text"),
		ring = ringObject,
		ringStroke = if ringObject then ringObject:FindFirstChildOfClass("UIStroke") else nil,
		sparks = sparks,
	}
end

local function setLineText(target: Line?, text: string)
	if not target then
		return
	end
	target.main.Text = text
	if target.shadow then
		target.shadow.Text = text
	end
end

-- Every label (shadows too) and its outline, faded together.
local function fadeLine(target: Line?, transparency: number, seconds: number)
	if not target then
		return
	end
	local labels: { TextLabel? } = { target.main, target.shadow }
	for _, label in labels do
		if label then
			local stroke = label:FindFirstChildOfClass("UIStroke")
			if seconds <= 0 then
				label.TextTransparency = transparency
				if stroke then
					stroke.Transparency = transparency
				end
			else
				tween(label, seconds, { TextTransparency = transparency })
				if stroke then
					tween(stroke, seconds, { Transparency = transparency })
				end
			end
		end
	end
end

local function placeLine(target: Line?, offset: UDim2)
	if not target then
		return
	end
	target.main.Position = target.home + offset
	if target.shadow then
		target.shadow.Position = target.shadowHome + offset
	end
end

local function popLine(target: Line?)
	if not target then
		return
	end
	placeLine(target, POP_RISE)
	fadeLine(target, 0, POP_SECONDS)
	tween(target.main, POP_SECONDS, { Position = target.home }, Enum.EasingStyle.Back)
	if target.shadow then
		tween(target.shadow, POP_SECONDS, { Position = target.shadowHome }, Enum.EasingStyle.Back)
	end
end

local function setNameTilt(current: Parts, rotation: number, seconds: number)
	local labels: { TextLabel? } = { current.name.main, current.name.shadow }
	for _, label in labels do
		if label then
			if seconds <= 0 then
				label.Rotation = rotation
			else
				tween(label, seconds, { Rotation = rotation }, Enum.EasingStyle.Back)
			end
		end
	end
end

local function hideBurst(current: Parts)
	if current.ring then
		current.ring.Visible = false
	end
	for _, spark in current.sparks do
		spark.frame.Visible = false
	end
end

local function burst(current: Parts)
	local ring = current.ring
	if ring then
		-- Its aspect-ratio constraint keeps it round, sized by its height.
		ring.Size = UDim2.fromScale(RING_FROM, RING_FROM)
		ring.Visible = true
		tween(ring, RING_SECONDS, { Size = UDim2.fromScale(RING_TO, RING_TO) }, Enum.EasingStyle.Quart)
		if current.ringStroke then
			current.ringStroke.Transparency = 0
			tween(current.ringStroke, RING_SECONDS, { Transparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end
	end
	for _, spark in current.sparks do
		local frame = spark.frame
		frame.Position = UDim2.fromScale(0.5, 0.5)
		frame.BackgroundTransparency = 0
		frame.Visible = true
		tween(frame, SPARK_SECONDS, { Position = spark.home }, Enum.EasingStyle.Quart)
		tween(frame, SPARK_FADE_SECONDS, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		if spark.stroke then
			spark.stroke.Transparency = 0
			tween(spark.stroke, SPARK_FADE_SECONDS, { Transparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end
	end
end

-- Shown once the match is live and the start splash and first weapon roll are gone; the janitor hides it if the
-- match ends first.
function SceneryTitle.Show(theme: SceneryConfig.Theme, janitor: typeof(Janitor.new()), mode: string?)
	local current = if parts and parts.root.Parent then parts else bind()
	parts = current
	if not current then
		return
	end
	showToken += 1
	local token = showToken
	local root = current.root
	janitor:Add(function()
		if showToken == token then
			root.Visible = false
			UiFocus.Unfocus(FOCUS_KEY)
		end
	end, true, JANITOR_KEY)
	UiFocus.Focus(FOCUS_KEY, nil, true)

	local modeInfo = if mode then RoundConfig.Modes[mode :: any] else nil
	setLineText(current.name, string.upper(theme.name))
	setLineText(current.detail, if modeInfo then string.upper(modeInfo.name) else "")
	local lines: { Line? } = { current.name, current.caption, current.detail }
	root.Position = current.home
	for _, target in lines do
		placeLine(target, UDim2.new())
		fadeLine(target, 1, 0)
	end
	current.nameScale.Scale = SLAM_FROM
	setNameTilt(current, current.nameTilt - SLAM_TILT, 0)
	hideBurst(current)
	root.Visible = true

	fadeLine(current.name, 0, SLAM_FADE_SECONDS)
	tween(current.nameScale, SLAM_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	setNameTilt(current, current.nameTilt, SLAM_SECONDS)
	task.delay(SLAM_SECONDS * 0.7, function()
		if showToken == token then
			Sfx.Play("Explosion")
			burst(current)
		end
	end)
	task.delay(CAPTION_DELAY, function()
		if showToken == token then
			popLine(current.caption)
		end
	end)
	task.delay(DETAIL_DELAY, function()
		if showToken == token and modeInfo then
			popLine(current.detail)
		end
	end)
	task.delay(TITLE.HoldSeconds, function()
		if showToken ~= token then
			return
		end
		UiFocus.Unfocus(FOCUS_KEY)
		for _, target in lines do
			fadeLine(target, 1, TITLE.FadeSeconds)
		end
		tween(root, TITLE.FadeSeconds, { Position = current.home + EXIT_RISE }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.delay(TITLE.FadeSeconds, function()
			if showToken == token then
				janitor:Remove(JANITOR_KEY)
			end
		end)
	end)
end

return SceneryTitle
