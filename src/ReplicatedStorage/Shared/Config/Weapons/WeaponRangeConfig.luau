--!strict

local WeaponRangeConfig = {}

-- The lobby's demo strip uses arena-local studs (ArenaConfig), so every weapon flies and blasts at match scale.
WeaponRangeConfig.ShooterX = 220
WeaponRangeConfig.TargetX = 270
-- Only this stretch is drawn; shells that leave it fly on out of view.
WeaponRangeConfig.DrawFrom = 156
WeaponRangeConfig.DrawTo = 340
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
WeaponRangeConfig.SelfHitWeight = 60
-- Penalty per stud the shot climbs, so among equal hits the flatter one wins and stays in the camera's frame.
WeaponRangeConfig.HeightWeight = 0.3
-- Score per stage of the weapon's trick the shot shows (extra projectiles, bounces, real blasts), capped, so a bouncer
-- bounces and a roller rolls instead of just hitting the dummy. A bounce is a dip within TouchStuds of the ground.
WeaponRangeConfig.StageWeight = 120
WeaponRangeConfig.MaxStages = 8
WeaponRangeConfig.TouchStuds = 1.5
-- Penalty per stud the shot goes past either end of the drawn strip.
WeaponRangeConfig.OffStripWeight = 15
-- Per weapon: where the dummy stands (`targetX`, else TargetX), its own `stageWeight`, and `extras`, the x of further
-- dummies a weapon needs to show its trick. Short reach weapons need the dummy close; weapons that travel after landing
-- need room to do it.
WeaponRangeConfig.Setups = {
	DragonSneeze = { targetX = 246 },
	ZapBug = { targetX = 258, extras = { 286 } },
	UnicornDart = { targetX = 260, extras = { 275, 290 } },
	BubblegumBoom = { targetX = 262, extras = { 290 } },
	YoYo = { targetX = 262 },
	TickTock = { targetX = 282 },
	DonutDash = { targetX = 282 },
	SpringChicken = { targetX = 288 },
	WheelieTrio = { targetX = 290 },
	DirtShark = { targetX = 286 },
	PiggyPlunge = { targetX = 284, stageWeight = 400 },
	ZippyZipper = { targetX = 284 },
	SteelStampede = { targetX = 300 },
	SpookySurprise = { targetX = 258, extras = { 284 } },
} :: { [string]: { targetX: number?, stageWeight: number?, extras: { number }? } }
WeaponRangeConfig.RequestGap = 0.2
-- Every weapon's level 1 preview is built in the background this long after the server starts, one per WarmGap, so
-- picking a weapon shows its shot at once.
WeaponRangeConfig.WarmDelay = 5
WeaponRangeConfig.WarmGap = 0.1
-- The client downloads every tank, weapon model, effect and sound this long after joining, in the background; before
-- a weapon's first shot it waits up to PreloadSeconds for that weapon's own models and effects.
WeaponRangeConfig.PreloadDelay = 3
WeaponRangeConfig.PreloadSeconds = 2
WeaponRangeConfig.RequestTries = 3
WeaponRangeConfig.RetrySeconds = 4

-- Client loop.
WeaponRangeConfig.DummySkin = "Scrapyard"
WeaponRangeConfig.DummyAngle = 150
WeaponRangeConfig.RestAngle = 12
WeaponRangeConfig.GlideSeconds = 1.1
WeaponRangeConfig.AimSeconds = 0.7
WeaponRangeConfig.HoldSeconds = 2.4
-- The Explosions tab lets each burst of the style over the dummy play out this long before the rest and the next one.
WeaponRangeConfig.ExplosionHoldSeconds = 2.5
-- After each reset the tanks idle this long before the next shot, blast or emote, so the loop never feels like spam.
WeaponRangeConfig.RestSeconds = 4
WeaponRangeConfig.FadeSeconds = 0.45
WeaponRangeConfig.RecoilStuds = 1.2
WeaponRangeConfig.RecoilSeconds = 0.25
WeaponRangeConfig.SettleSpeed = 10
-- Shots on the range play at this share of real time, so splits, bounces and drops can be read.
WeaponRangeConfig.TimeScale = 0.7
-- How fast a tank glides to a new spot (the next weapon's dummy spot, a loop reset, a pull) instead of popping there.
WeaponRangeConfig.SlideSpeed = 6
-- Camera framing: the shot's path, every blast and both tanks, padded, scaled by the margin, between the distances.
WeaponRangeConfig.FitPadding = 8
-- Studs above the ground the framing follows a lob; a taller apex leaves the frame for a moment instead of shrinking
-- the whole shot.
WeaponRangeConfig.FrameMaxHeight = 42
WeaponRangeConfig.FitMargin = 1.15
-- Share of the range window, from its bottom, left to the ground under the shot; the rest is sky for the shot.
WeaponRangeConfig.GroundShare = 0.2
-- The part of the screen the panels leave clear while the range shows (fractions of the screen from its left and top
-- edges); the shot is framed into it.
WeaponRangeConfig.ClearRegion = { Left = 0.31, Right = 0.97, Top = 0.1, Bottom = 0.68 }
WeaponRangeConfig.MinDistance = 48
WeaponRangeConfig.MaxDistance = 125
WeaponRangeConfig.FitSeconds = 0.8
-- A weapon's own camera move (a satellite overhead, a jet's run) may pull back this far, and is glided to this fast.
WeaponRangeConfig.KitMaxDistance = 230
WeaponRangeConfig.KitGlideSeconds = 0.35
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
	-- Degrees the camera looks down on the tank; the range's own view is nearly level, which sat it at track height.
	Pitch = 24,
	ClearRegion = { Left = 0.33, Right = 0.97, Top = 0.06, Bottom = 0.7 },
	Padding = 1.5,
	MinDistance = 10,
	MaxDistance = 32,
	DragDegreesPerPixel = 0.45,
	TurnSpeed = 14,
	ReturnDelay = 2.5,
	ReturnSpeed = 3,
	-- Entering the tab, the tank turns from side-on into its showcase angle at ReturnSpeed; leaving, it turns back
	-- side-on over UnturnSeconds.
	UnturnSeconds = 0.6,
	-- A new skin drives in along the dirt strip: the old tank turns side-on (over TurnShare of the drive out) and
	-- drives off to the right, then the new one drives in from the left, brakes in the middle and turns back to the
	-- showcase angle at ReturnSpeed. Tracks turn and the hull leans with the speed. The strip runs from DrawFrom to
	-- DrawTo, so DriveInDistance keeps the new tank on the ground (ShooterX - DrawFrom).
	DriveOutDistance = 40,
	DriveInDistance = 24,
	DriveOutSeconds = 0.8,
	DriveInSeconds = 1.0,
	TurnShare = 0.5,
	-- The garage turntable the showcased tank stands on: it rises out of the strip as the tab opens (RiseSpeed),
	-- turns with the tank, and sinks away for shots. The tank sits Lift studs up on it and rolls down off its edge over
	-- EdgeStuds when a skin drives out. Grass tufts under it are hidden while it shows.
	Pad = {
		Radius = 9,
		Lift = 0.45,
		Thickness = 0.7,
		TopThickness = 0.1,
		RimWidth = 0.7,
		EdgeStuds = 1.5,
		GlowWidth = 0.25,
		GlowThickness = 0.2,
		GlowTransparency = 0.35,
		Bolts = 12,
		BoltSize = 0.32,
		RiseSpeed = 8,
		RimColor = Color3.fromRGB(70, 76, 92),
		TopColor = Color3.fromRGB(128, 136, 152),
		BoltColor = Color3.fromRGB(190, 196, 208),
		GlowColor = Color3.fromRGB(90, 200, 255),
	},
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
