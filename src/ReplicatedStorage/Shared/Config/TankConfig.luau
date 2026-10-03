--!strict

local TankConfig = {}

TankConfig.MaxHealth = 100
-- Soaks damage before health does and never regenerates during a match.
TankConfig.MaxArmor = 50
TankConfig.HitRadius = 4
TankConfig.BodySize = Vector3.new(8, 3, 5)
TankConfig.BarrelLength = 6
TankConfig.MuzzleClearance = 1.5

TankConfig.Fuel = 60
TankConfig.MoveSpeed = 10
-- Steepest rise over run a tank can climb; anything steeper blocks movement.
TankConfig.MaxSlope = 1.1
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
