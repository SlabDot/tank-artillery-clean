--!strict
local EDGE = 8

local HudStyle = {
	DisplayOrder = 20,
	Edge = EDGE,
	-- The authored bar masks (UIGradient transparency) turn clear at this point, so Offset = fill - MaskEdge.
	MaskEdge = 0.496,
	-- Degrees clockwise from straight up where the fuel arc art starts (E) and ends (F).
	-- POWER and ANGLE: each change punches the number; hitting the end of the range wiggles its box.
	Dials = {
		Punch = 1.12,
		LimitWiggle = 6,
	},
	-- Health and armor: the red damage chip waits ChipDelay then drains over ChipSeconds; health at or below Low
	-- (a fraction of max) keeps its number red and throbbing.
	Vitals = {
		ChipDelay = 0.35,
		ChipSeconds = 0.45,
		Low = 0.25,
		HealColor = Color3.fromRGB(120, 255, 130),
		PulseScale = 1.15,
		PulseSeconds = 0.45,
	},
	-- Fractions of a full tank where the fuel number turns yellow (Warn) and red with a throbbing gauge (Low).
	Fuel = {
		Low = 0.25,
		PulseScale = 1.08,
		PulseSeconds = 0.45,
	},
	-- The wind gauge lights one chevron per third of WindMax in the wind's direction, tinted by strength (the share of
	-- WindMax each colour starts at); a light runs along the lit ones every FlowSeconds, and a new wind punches the number.
	Wind = {
		Chevrons = 3,
		DimTransparency = 0.72,
		FlowSeconds = 0.9,
		FlowDim = 0.35,
		Punch = 1.25,
		PunchSeconds = 0.4,
		Colors = {
			{ from = 0, color = Color3.fromRGB(235, 245, 255) },
			{ from = 0.45, color = Color3.fromRGB(255, 186, 72) },
			{ from = 0.8, color = Color3.fromRGB(255, 84, 64) },
		},
	},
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
		WidestPanel = 300,
		AboveDock = 6,
	},

	Inventory = {
		RowGap = 0.05,
		EmptyFade = 0.55,
		SelectedScale = 1.06,
		DockGap = 4,
		HoverBrighten = 0.35,
		-- A tile's damage line is its rarity colour this far toward white, so it reads apart from the name.
		DamageTint = 0.62,
		EmptyWiggle = 6,
		WaveStep = 0.035,
		WaveSeconds = 0.35,
		CloseStep = 0.012,
		CloseSeconds = 0.14,
		ShineSeconds = 0.45,
		VisibleRows = 3,
		VividSaturation = 1.3,
		SelectedBrighten = 0.2,
		TextShadowShade = 0.75,
		StatsPop = 0.85,
		ButtonRestTint = 0.35,
		ButtonTextTint = 0.45,
	},

	Timing = {
		TurnBounceScale = 1.2,
		TurnBounceSeconds = 0.45,
		UrgentSeconds = 5,
		PressScale = 0.93,
		PressTime = 0.08,
		ActiveSlotScale = 1.08,
		FireReadyScale = 1.06,
		FirePulseSeconds = 0.7,
		FireFadeSeconds = 0.18,
		FireIdleTextSize = UDim2.fromScale(1.05, 0.6),
		FillSeconds = 0.25,
	},

	-- A header card's bar when its number changes: a hit shakes and punches the bar and flashes its fill white, a heal
	-- punches it softer and flashes it green; the number punches either way.
	CardBars = {
		HitPunch = 1.14,
		HealPunch = 1.08,
		HitShake = 3,
		ValuePunch = 1.35,
		HitFlash = Color3.new(1, 1, 1),
		HealFlash = Color3.fromRGB(150, 255, 160),
	},
	Motion = {
		SlideSeconds = 0.55,
		PopSeconds = 0.35,
		PanelPop = 0.85,
		PunchSeconds = 0.3,
		ShakeSteps = 6,
		ShakeStepSeconds = 0.03,
		FlashSeconds = 0.6,
		HoverSeconds = 0.12,
		HoverScale = 1.06,
		IconSeconds = 0.25,
		IconScale = 1.18,
		IconTilt = -10,
		TickPunch = 1.4,
		TickJoltFrom = 3,
		TickJolt = 4,
		CountSeconds = 0.45,
		EnterDrop = 220,
		EnterRise = 280,
		EnterDelay = 0.12,
		HitShake = 7,
		CardWiggle = 6,
		FirePunch = 0.82,
		LockPunch = 1.08,
		WeaponPunch = 1.12,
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
		LockedText = Color3.fromRGB(175, 180, 190),
		-- Which side a tank is on, wherever it shows: its nameplate, outline and the header cards. You, a teammate, or
		-- an enemy (everyone else in FFA).
		Me = Color3.fromRGB(255, 214, 60),
		Ally = Color3.fromRGB(90, 230, 110),
		Enemy = Color3.fromRGB(255, 95, 85),
	},
}

return HudStyle
