--!strict

local WeaponRangeConfig = {}

-- The lobby's demo strip uses arena-local studs (ArenaConfig), so every weapon flies and blasts at match scale.
WeaponRangeConfig.ShooterX = 220
WeaponRangeConfig.TargetX = 270
-- Only this stretch is drawn; shells that leave it fly on out of view.
WeaponRangeConfig.DrawFrom = 196
WeaponRangeConfig.DrawTo = 300
WeaponRangeConfig.GroundHeight = 20
-- Smooth humps added to the flat strip, so ground weapons and lobs have something to work with.
WeaponRangeConfig.Bumps = {
	{ x = 245, height = 4, halfWidth = 11 },
	{ x = 292, height = 3, halfWidth = 9 },
}
WeaponRangeConfig.Wind = 0
-- Negative ids never collide with a real account (BotConfig.UserId is -1).
WeaponRangeConfig.ShooterId = -10
WeaponRangeConfig.TargetId = -11

-- Shot search: elevations toward the dummy and a power sweep, then one refine pass around the best.
WeaponRangeConfig.AngleLow = 20
WeaponRangeConfig.AngleHigh = 80
WeaponRangeConfig.AngleSteps = 13
WeaponRangeConfig.PowerSteps = 12
WeaponRangeConfig.PlansPerFrame = 12
-- Score per point of damage on the dummy, and the penalty per point the shooter takes, so it never self-hits.
WeaponRangeConfig.DamageWeight = 10
WeaponRangeConfig.SelfHitWeight = 20
-- Penalty per stud the shot climbs, so among equal hits the flatter one wins and stays in the camera's frame.
WeaponRangeConfig.HeightWeight = 0.3
WeaponRangeConfig.RequestGap = 0.2
WeaponRangeConfig.RequestTries = 3
WeaponRangeConfig.RetrySeconds = 4

-- Client loop.
WeaponRangeConfig.DummySkin = "Scrapyard"
WeaponRangeConfig.DummyAngle = 150
WeaponRangeConfig.RestAngle = 12
WeaponRangeConfig.GlideSeconds = 1.1
WeaponRangeConfig.AimSeconds = 0.7
WeaponRangeConfig.HoldSeconds = 1.6
-- After each reset the tanks idle this long before the next shot, blast or emote, so the loop never feels like spam.
WeaponRangeConfig.RestSeconds = 4
WeaponRangeConfig.FadeSeconds = 0.45
WeaponRangeConfig.RecoilStuds = 1.2
WeaponRangeConfig.RecoilSeconds = 0.25
WeaponRangeConfig.SettleSpeed = 10
-- Camera framing: the shot's path, every blast and both tanks, padded, scaled by the margin, between the distances.
WeaponRangeConfig.FitPadding = 8
WeaponRangeConfig.FitMargin = 1.15
-- The part of the screen the panels leave clear while the range shows (fractions of the screen from its left and top
-- edges); the shot is framed into it.
WeaponRangeConfig.ClearRegion = { Left = 0.31, Right = 0.97, Top = 0.1, Bottom = 0.68 }
WeaponRangeConfig.MinDistance = 48
WeaponRangeConfig.MaxDistance = 80
WeaponRangeConfig.FitSeconds = 0.8
-- The dummy is knocked back this far per point of damage (capped) and flashes.
WeaponRangeConfig.KnockPerDamage = 0.03
WeaponRangeConfig.KnockMax = 1.6
WeaponRangeConfig.KnockSeconds = 0.35
WeaponRangeConfig.FlashSeconds = 0.3
WeaponRangeConfig.FlashColor = Color3.fromRGB(255, 80, 60)

-- The Weapons panel's TANKS tab: your tank alone on the strip in the previewed skin, turned three-quarters on (a
-- negative yaw swings its front toward the camera), filling ClearRegion (screen fractions: right of the info column,
-- above the dock) with no window around it. Dragging across that region turns it; it eases back to the showcase angle
-- a little after the drag ends.
WeaponRangeConfig.Showcase = {
	Yaw = -35,
	BarrelAngle = 22,
	ClearRegion = { Left = 0.33, Right = 0.97, Top = 0.06, Bottom = 0.7 },
	Padding = 1.5,
	MinDistance = 10,
	MaxDistance = 32,
	DragDegreesPerPixel = 0.45,
	TurnSpeed = 14,
	ReturnDelay = 2.5,
	ReturnSpeed = 3,
}

-- The lobby's depth of field is tuned for the close lobby camera and would blur the whole range, so while the range
-- shows the focus follows it: everything within FocusRadius studs of the strip stays sharp and only the far horizon
-- softens a little. The lobby's own values come back when the camera returns.
WeaponRangeConfig.FocusRadius = 40
WeaponRangeConfig.FocusFarIntensity = 0.12
WeaponRangeConfig.FocusNearIntensity = 0

-- Ground look: the colours, grass lip, scallops and tufts of this SceneryConfig.VectorGrounds entry, so the strip
-- reads like a match's ground.
WeaponRangeConfig.GroundStyle = "Meadow"
WeaponRangeConfig.SegmentStuds = 1
WeaponRangeConfig.GrassOverlap = 0.3
-- Heights (arena studs) of the style's strata lines, top stratum first, kept inside the dirt that shows above the
-- lobby's grass.
WeaponRangeConfig.StrataBases = { 17, 13.5 }
-- Ground that sank this far under a blast loses its grass for the scorched crust.
WeaponRangeConfig.DigDepth = 0.4
WeaponRangeConfig.DecorSeed = 4117
-- Rows of grass tufts across the strip's top: depth (+Z is the camera's side), spacing and blade scale.
WeaponRangeConfig.TuftRows = {
	{ Z = 4.6, Spacing = 2.6, Scale = 1 },
	{ Z = 1.5, Spacing = 5, Scale = 0.9 },
	{ Z = -2.5, Spacing = 6, Scale = 0.85 },
}

return WeaponRangeConfig
