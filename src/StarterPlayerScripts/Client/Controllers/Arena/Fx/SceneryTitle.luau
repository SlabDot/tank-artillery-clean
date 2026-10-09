--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)

local TITLE = SceneryConfig.Scenery.Title
local GUI_NAME = "MatchMapTitle"
local ROOT_NAME = "Map_Title"
local JANITOR_KEY = "MapTitle"
local WHITE = Color3.new(1, 1, 1)
-- The band sweeps open from the middle, the name punches in, the caption settles above it; then it all sweeps shut.
local OPEN_SECONDS = 0.35
local NAME_DELAY = 0.12
local NAME_FROM = 1.35
local NAME_SECONDS = 0.4
local CAPTION_DELAY = 0.25
local CAPTION_DROP = UDim2.fromScale(0, -0.12)
local CAPTION_SECONDS = 0.3
local TINT_LIGHTEN = 0.45

type Parts = {
	root: GuiObject,
	band: GuiObject,
	bandSize: UDim2,
	name: TextLabel,
	nameStroke: UIStroke?,
	nameScale: UIScale,
	nameTint: UIGradient?,
	caption: TextLabel?,
	captionStroke: UIStroke?,
	captionHome: UDim2,
	accents: { GuiObject },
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

local function bind(): Parts?
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local gui = playerGui and playerGui:FindFirstChild(GUI_NAME)
	local root = gui and gui:FindFirstChild(ROOT_NAME)
	local band = root and root:FindFirstChild("band")
	local name = root and root:FindFirstChild("name_text")
	if not root or not root:IsA("GuiObject") or not band or not band:IsA("GuiObject") then
		warn(`[SceneryTitle] {GUI_NAME}/{ROOT_NAME}/band is missing`)
		return nil
	end
	if not name or not name:IsA("TextLabel") then
		warn(`[SceneryTitle] {GUI_NAME}/{ROOT_NAME}/name_text is missing`)
		return nil
	end
	local caption = root:FindFirstChild("caption_text")
	local captionLabel = if caption and caption:IsA("TextLabel") then caption else nil
	local accents: { GuiObject } = {}
	for _, item in band:GetChildren() do
		if string.find(item.Name, "accent", 1, true) and item:IsA("GuiObject") then
			table.insert(accents, item)
		end
	end
	local scale = Instance.new("UIScale")
	scale.Name = "Pop"
	scale.Parent = name
	return {
		root = root,
		band = band,
		bandSize = band.Size,
		name = name,
		nameStroke = name:FindFirstChildOfClass("UIStroke"),
		nameScale = scale,
		nameTint = name:FindFirstChildOfClass("UIGradient"),
		caption = captionLabel,
		captionStroke = if captionLabel then captionLabel:FindFirstChildOfClass("UIStroke") else nil,
		captionHome = if captionLabel then captionLabel.Position else UDim2.new(),
		accents = accents,
	}
end

local function setText(current: Parts, transparency: number)
	current.name.TextTransparency = transparency
	if current.nameStroke then
		current.nameStroke.Transparency = transparency
	end
	if current.caption then
		current.caption.TextTransparency = transparency
	end
	if current.captionStroke then
		current.captionStroke.Transparency = transparency
	end
end

local function fadeText(current: Parts, transparency: number, seconds: number)
	local targets: { Instance? } = { current.name, current.nameStroke, current.caption, current.captionStroke }
	for _, target in targets do
		if target then
			local key = if target:IsA("UIStroke") then "Transparency" else "TextTransparency"
			tween(target, seconds, { [key] = transparency })
		end
	end
end

local function closedSize(current: Parts): UDim2
	return UDim2.new(0, 0, current.bandSize.Y.Scale, current.bandSize.Y.Offset)
end

-- Shown once the match is live and the start splash and first weapon roll are gone; the janitor hides it if the
-- match ends first.
function SceneryTitle.Show(theme: SceneryConfig.Theme, janitor: typeof(Janitor.new()))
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
		end
	end, true, JANITOR_KEY)

	current.name.Text = string.upper(theme.name)
	for _, line in current.accents do
		line.BackgroundColor3 = theme.grass
	end
	if current.nameTint then
		current.nameTint.Color = ColorSequence.new(WHITE, theme.grassEdge:Lerp(WHITE, TINT_LIGHTEN))
	end
	current.band.Size = closedSize(current)
	current.nameScale.Scale = NAME_FROM
	setText(current, 1)
	if current.caption then
		current.caption.Position = current.captionHome + CAPTION_DROP
	end
	root.Visible = true

	tween(current.band, OPEN_SECONDS, { Size = current.bandSize }, Enum.EasingStyle.Quint)
	task.delay(NAME_DELAY, function()
		if showToken ~= token then
			return
		end
		Sfx.Play("UI_Pop")
		tween(current.nameScale, NAME_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		fadeText(current, 0, NAME_SECONDS)
	end)
	task.delay(CAPTION_DELAY, function()
		if showToken == token and current.caption then
			tween(current.caption, CAPTION_SECONDS, { Position = current.captionHome }, Enum.EasingStyle.Back)
		end
	end)
	task.delay(TITLE.HoldSeconds, function()
		if showToken ~= token then
			return
		end
		fadeText(current, 1, TITLE.FadeSeconds)
		tween(current.band, TITLE.FadeSeconds, { Size = closedSize(current) }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		task.delay(TITLE.FadeSeconds, function()
			if showToken == token then
				janitor:Remove(JANITOR_KEY)
			end
		end)
	end)
end

return SceneryTitle
