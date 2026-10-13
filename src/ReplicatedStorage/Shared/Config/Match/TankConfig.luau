--!strict

local TankConfig = {}

TankConfig.MaxHealth = 150
-- Soaks damage before health does and never regenerates during a match.
TankConfig.MaxArmor = 50
-- Every this many full rounds (each living tank has had a turn) every tank's armor refreshes to its max.
TankConfig.ArmorRefreshRounds = 3
-- A tank on the smaller side of uneven teams (1v3 against bots, say) starts with this much more armor, and a higher
-- max, per tank it is short; each enemy it destroys gives it KillArmor back.
TankConfig.HeroArmorPerExtra = 25
TankConfig.KillArmor = 25
-- Every tank's size, drawn and hit alike: the body, hit radius, barrel and turret pivot below all grow with it.
TankConfig.Scale = 1.75
TankConfig.HitRadius = 4 * TankConfig.Scale
TankConfig.BodySize = Vector3.new(8, 3, 5) * TankConfig.Scale
-- What a shell or blast must reach to touch a tank: a box over the hull and turret, from the tracks up, with rounded
-- corners. Anything clearly over the turret or past the hull's ends misses.
TankConfig.Hitbox = {
	HalfWidth = 4 * TankConfig.Scale,
	Height = 3.5 * TankConfig.Scale,
	Round = 1.2 * TankConfig.Scale,
}
TankConfig.BarrelLength = 6 * TankConfig.Scale
TankConfig.MuzzleClearance = 1.5 * TankConfig.Scale
-- Where the turret pivots, from the top of the hull at the tank's centre: this high, and this far back from the way it
-- faces. Matches the skins' turrets (about 4.1-6.1 studs up, 0.3-1.8 behind centre), so shells leave near the barrel.
TankConfig.PivotLift = 1.5 * TankConfig.Scale
TankConfig.PivotBack = 1 * TankConfig.Scale

TankConfig.Fuel = 90
-- Extra maximum fuel once the account reaches each level; the bonuses add up (90 -> 120 at level 100).
TankConfig.FuelBonuses = {
	{ level = 30, fuel = 10 },
	{ level = 65, fuel = 10 },
	{ level = 100, fuel = 10 },
} :: { { level: number, fuel: number } }
TankConfig.MoveSpeed = 10
-- One fuel moves the tank 0.05 tank lengths, so 100 fuel is 5 tank lengths.
TankConfig.StudsPerFuel = 0.05 * TankConfig.BodySize.X
-- Steepest rise over run a tank can climb; anything steeper blocks movement. Set so every hill can be driven: only
-- a near-vertical crater wall stops a tank.
TankConfig.MaxSlope = 6
-- A tank whose ground is blown away drops onto what is left and is hurt by the fall: nothing for the first SafeStuds,
-- then DamagePerStud for every stud more, up to MaxDamage. Ground blasted down to within OutStuds of the bottom of
-- the map (ArenaConfig.MinHeight) drops the tank out of the map: it is destroyed. Standing still on a dug-out spot costs.
TankConfig.Fall = { SafeStuds = 3, DamagePerStud = 3, MaxDamage = 35, OutStuds = 1 }
-- Seconds of full-rate fuel a tank can hold; keeps the server from trusting a long held-key packet.
TankConfig.MoveIntentTimeout = 0.5

TankConfig.AngleMin = 0
TankConfig.AngleMax = 180
TankConfig.AngleStart = 55
TankConfig.PowerMin = 5
TankConfig.PowerMax = 100
TankConfig.PowerStart = 55
-- Client AimUpdate is cosmetic (barrel display for spectators); the server clamps it and ignores it off-turn.
TankConfig.AimSendGap = 0.1

TankConfig.KillFloorMargin = 30

return TankConfig
