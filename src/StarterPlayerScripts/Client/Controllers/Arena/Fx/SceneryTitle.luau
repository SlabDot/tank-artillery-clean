--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local TITLE = SceneryConfig.Scenery.Title
local DISPLAY_ORDER = 15
local POP_SECONDS = 0.3
local PAD = 28
local HEIGHT = 46
local CAPTION_HEIGHT = 14
local JANITOR_KEY = "MapTitle"

local SceneryTitle = {}

-- A short toast between the HUD turn card and the kill feed; the janitor removes it if the match ends first.
function SceneryTitle.Show(theme: SceneryConfig.Theme, janitor: typeof(Janitor.new()))
	local screen = UiTheme.Screen("ArenaMapTitle", DISPLAY_ORDER, false)
	local gui = janitor:Add(screen, "Destroy", JANITOR_KEY) :: ScreenGui
	local width = #theme.name * TITLE.TextSize * 0.62 + PAD * 2
	local holder = UiTheme.Frame(gui, UDim2.fromOffset(width, HEIGHT), UDim2.new(0.5, 0, 0, TITLE.Y), nil, "Holder")
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.BackgroundTransparency = 1
	UiTheme.BindScale(holder)
	local card = UiTheme.Frame(holder, UDim2.fromScale(1, 1), nil, UiTheme.Colors.Ink, "Card")
	card.BackgroundTransparency = 0.25
	UiTheme.Corner(card, UDim.new(0.5, 0))
	local stroke = UiTheme.Stroke(card, theme.grass, 2, 0.1)
	local pop = UiTheme.New("UIScale", { Name = "Pop", Scale = 0.4 }, card) :: UIScale
	local caption = UiTheme.Label(card, {
		text = "MAP",
		size = UDim2.new(1, 0, 0, CAPTION_HEIGHT),
		position = UDim2.fromOffset(0, 3),
		textSize = 12,
		font = UiTheme.BodyFont,
		color = UiTheme.Colors.Muted,
	})
	local label = UiTheme.Label(card, {
		text = theme.name,
		size = UDim2.new(1, 0, 1, -CAPTION_HEIGHT),
		position = UDim2.fromOffset(0, CAPTION_HEIGHT - 2),
		textSize = TITLE.TextSize * 0.8,
		font = UiTheme.TitleFont,
		color = theme.grassEdge:Lerp(Color3.new(1, 1, 1), 0.5),
	})
	UiTheme.Tween(pop, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	task.delay(TITLE.HoldSeconds, function()
		if not gui.Parent then
			return
		end
		UiTheme.Tween(card, TITLE.FadeSeconds, { BackgroundTransparency = 1 })
		UiTheme.Tween(stroke, TITLE.FadeSeconds, { Transparency = 1 })
		UiTheme.Tween(caption, TITLE.FadeSeconds, { TextTransparency = 1 })
		UiTheme.Tween(label, TITLE.FadeSeconds, { TextTransparency = 1 })
		task.delay(TITLE.FadeSeconds, function()
			if gui.Parent then
				janitor:Remove(JANITOR_KEY)
			end
		end)
	end)
end

return SceneryTitle
