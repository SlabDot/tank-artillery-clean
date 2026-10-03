--!strict
local EDGE = 8

local HudStyle = {
	DisplayOrder = 20,
	Edge = EDGE,
	-- The authored bar masks (UIGradient transparency) turn clear at this point, so Offset = fill - MaskEdge.
	MaskEdge = 0.496,
	-- Degrees clockwise from straight up where the fuel arc art starts (E) and ends (F).
	FuelArc = { From = -140, To = 140 },
	NeutralPortrait = "rbxassetid://128698124210769",
	Headshot = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150",

	View = {
		ReferenceWidth = 1000,
		ReferenceHeight = 600,
		MinScale = 0.6,
		MaxScale = 1.35,
		TouchMinScale = 0.8,
	},

	Overlay = {
		SpectateSize = Vector2.new(280, 36),
		BlurbWidth = 300,
		WidestPanel = 300,
		AboveDock = 6,
	},

	Inventory = {
		RowGap = 0.05,
		EmptyFade = 0.55,
		SelectedScale = 1.06,
	},

	Timing = {
		BlurbSeconds = 4,
		TurnBounceScale = 1.2,
		TurnBounceSeconds = 0.45,
		UrgentSeconds = 5,
		UrgentFraction = 0.25,
		PressScale = 0.93,
		PressTime = 0.08,
		ActiveSlotScale = 1.08,
		FireReadyScale = 1.06,
		FillSeconds = 0.25,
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
		DimImage = Color3.fromRGB(120, 120, 120),
		PressedImage = Color3.fromRGB(170, 170, 170),
		Black = Color3.new(0, 0, 0),
		White = Color3.new(1, 1, 1),
		HealthLow = Color3.fromRGB(226, 84, 76),
	},
}

return HudStyle
