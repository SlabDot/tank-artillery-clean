--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local EDGE = 8
local DOCK_PAD = 8
local CELL_GAP = 8
local CELL_HEIGHT = 96
local DOCK_HEIGHT = CELL_HEIGHT + DOCK_PAD * 2
local MOVE_WIDTH = 200
local WEAPON_WIDTH = 262
local DIAL_WIDTH = 160
local FIRE_WIDTH = 140
local TAB_HEIGHT = 26
local ARROW_WIDTH = 46
local SIDE_INSET = 6
local TOP_WIDTH = 420
local CHIP_SIZE = Vector2.new(132, 38)
local CHIP_COLUMNS = 2
local CHIP_GAP = 6
local CHIPS_WIDTH = CHIP_SIZE.X * CHIP_COLUMNS + CHIP_GAP * (CHIP_COLUMNS - 1)

local HudStyle = {
	DisplayOrder = 20,
	Edge = EDGE,
	KeyHints = "A/D move  ·  ←/→ angle  ·  ↑/↓ power  ·  Q/E weapon  ·  Space fire",

	View = {
		ReferenceWidth = 1000,
		ReferenceHeight = 600,
		MinScale = 0.6,
		MaxScale = 1.35,
		TouchMinScale = 0.8,
		DockMaxHeight = 0.3,
	},

	Dock = {
		Pad = DOCK_PAD,
		CellGap = CELL_GAP,
		CellHeight = CELL_HEIGHT,
		Height = DOCK_HEIGHT,
		Width = MOVE_WIDTH + WEAPON_WIDTH + DIAL_WIDTH * 2 + FIRE_WIDTH + CELL_GAP * 4 + DOCK_PAD * 2,
		TotalHeight = DOCK_HEIGHT + TAB_HEIGHT,
		MoveWidth = MOVE_WIDTH,
		WeaponWidth = WEAPON_WIDTH,
		DialWidth = DIAL_WIDTH,
		FireWidth = FIRE_WIDTH,
		TabHeight = TAB_HEIGHT,
		TabOverlap = 12,
		HealthTabWidth = 240,
		HintTabWidth = 410,
		HeaderHeight = 16,
		ContentY = 20,
		ContentHeight = 60,
		FootY = 85,
		FootHeight = 6,
		ArrowWidth = ARROW_WIDTH,
		SideInset = SIDE_INSET,
		CenterX = SIDE_INSET + ARROW_WIDTH + 4,
		WeaponCenterX = DOCK_PAD + MOVE_WIDTH + CELL_GAP + WEAPON_WIDTH / 2,
	},

	Top = {
		Width = TOP_WIDTH,
		Height = 50,
		WindWidth = 116,
		TimerSize = 40,
		ChipSize = CHIP_SIZE,
		ChipColumns = CHIP_COLUMNS,
		ChipGap = CHIP_GAP,
		ChipsWidth = CHIPS_WIDTH,
		LeaveSize = Vector2.new(100, 40),
		RowWidth = TOP_WIDTH + 2 * (CHIPS_WIDTH + EDGE * 3),
		CalloutSize = Vector2.new(460, 110),
		SpectateSize = Vector2.new(280, 36),
	},

	Grid = {
		TileSize = Vector2.new(128, 56),
		Columns = 4,
		Gap = 6,
		Pad = 10,
		Title = 22,
		Height = 320,
		SectionTitle = 18,
		ScrollBar = 6,
		RarityStripe = 4,
	},

	Timing = {
		BlurbSeconds = 4,
		CalloutSeconds = 1.4,
		UrgentSeconds = 5,
		UrgentFraction = 0.25,
		TurnBarSteps = 200,
		WindArrows = 3,
		PressScale = 0.93,
		PressTime = 0.08,
		HoverTransparency = 0.88,
		DisabledText = 0.55,
	},

	Health = {
		Warn = 0.5,
		Low = 0.25,
	},

	Radius = {
		Button = UDim.new(0, 8),
		Cell = UDim.new(0, 10),
		Panel = UDim.new(0, 14),
		Round = UDim.new(0.5, 0),
	},

	Palette = {
		Panel = Color3.fromRGB(38, 46, 66),
		PanelShade = Color3.fromRGB(135, 140, 158),
		Cell = Color3.fromRGB(28, 34, 50),
		CellStroke = Color3.fromRGB(78, 92, 124),
		Button = Color3.fromRGB(66, 80, 114),
		ButtonShade = Color3.fromRGB(175, 178, 192),
		Disabled = Color3.fromRGB(46, 52, 66),
		Black = Color3.new(0, 0, 0),
		White = Color3.new(1, 1, 1),
		Fire = Color3.fromRGB(246, 124, 36),
		FireGlow = Color3.fromRGB(255, 178, 64),
		Fuel = Color3.fromRGB(240, 190, 70),
		Health = Color3.fromRGB(96, 214, 120),
		HealthWarn = Color3.fromRGB(240, 190, 70),
		HealthLow = Color3.fromRGB(226, 84, 76),
		Power = Color3.fromRGB(255, 150, 70),
		Angle = Color3.fromRGB(90, 200, 250),
		Leave = Color3.fromRGB(120, 54, 58),
	},

	WindSteps = {
		{ at = 0, word = "calm", color = UiTheme.Colors.Muted },
		{ at = 4, word = "breezy", color = Color3.fromRGB(90, 200, 250) },
		{ at = 9, word = "gusty", color = Color3.fromRGB(240, 190, 70) },
		{ at = 13, word = "howling", color = Color3.fromRGB(226, 84, 76) },
	},
}

return HudStyle
