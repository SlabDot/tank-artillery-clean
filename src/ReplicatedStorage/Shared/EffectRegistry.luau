--!strict
--[[
	EffectRegistry: data for every one-shot VFX/SFX. EffectController plays them; server code
	names them through EffectService, e.g. EffectService:PlayAt("Blast", part).

	Sounds: SoundId 0 plays the `Library` sound from SoundService.SoundEffects instead, or
	nothing when there is no Library. Optional fields: Volume, PitchRange { min, max },
	Looped, RollOffMax (default 80).

	Effects: any of Sound (key into Sounds), Burst { rarity, count, spread, speed },
	Confetti { count, spread, speed }, Shake { magnitude, duration, radius }.

--]]

local EffectRegistry = {}

EffectRegistry.RarityColors = {
	Common    = Color3.fromRGB(180, 180, 180),
	Uncommon  = Color3.fromRGB(80, 200, 120),
	Rare      = Color3.fromRGB(70, 130, 255),
	Danger    = Color3.fromRGB(255, 70, 70),
	Victory   = Color3.fromRGB(255, 195, 40),
}

EffectRegistry.DefaultParticleTexture = "rbxasset://textures/particles/smoke_main.dds"

EffectRegistry.Sounds = {
	UIClick     = { SoundId = 0, Volume = 0.40, PitchRange = { 0.96, 1.06 } },
	UIOpen      = { SoundId = 0, Volume = 0.50 },
	UIClose     = { SoundId = 0, Volume = 0.50 },
	Purchase    = { SoundId = 0, Volume = 0.75, Library = "Purchase" },
	Error       = { SoundId = 0, Volume = 0.60, Library = "ErrorSound" },
	CannonFire  = { SoundId = 0, Volume = 0.90, PitchRange = { 0.94, 1.06 }, RollOffMax = 400 },
	Blast       = { SoundId = 0, Volume = 1.00, PitchRange = { 0.92, 1.08 }, RollOffMax = 400 },
	TankHit     = { SoundId = 0, Volume = 0.85, RollOffMax = 300 },
	TankDestroy = { SoundId = 0, Volume = 1.00, RollOffMax = 500 },
	TurnStart   = { SoundId = 0, Volume = 0.60, RollOffMax = 0 },
	TurnWarning = { SoundId = 0, Volume = 0.55, RollOffMax = 0 },
	RoundStart  = { SoundId = 0, Volume = 0.80 },
	RoundWon    = { SoundId = 0, Volume = 0.95, Library = "Prize" },
	RoundLost   = { SoundId = 0, Volume = 0.85 },
}

EffectRegistry.Effects = {
	CannonFire = {
		Sound = "CannonFire",
		Burst = { rarity = "Common", count = 10, spread = 1.5, speed = 8 },
		Shake = { magnitude = 0.2, duration = 0.12, radius = 200 },
	},
	Blast = {
		Sound = "Blast",
		Burst = { rarity = "Danger", count = 30, spread = 3, speed = 16 },
		Shake = { magnitude = 0.45, duration = 0.25, radius = 300 },
	},
	TankHit = {
		Sound = "TankHit",
		Burst = { rarity = "Common", count = 14, spread = 2, speed = 10 },
	},
	TankDestroy = {
		Sound = "TankDestroy",
		Burst = { rarity = "Danger", count = 50, spread = 5, speed = 20 },
		Shake = { magnitude = 0.8, duration = 0.5, radius = 400 },
	},
	TurnStart = {
		Sound = "TurnStart",
	},
	RoundStart = {
		Sound = "RoundStart",
	},
	RoundWon = {
		Sound = "RoundWon",
		Confetti = { count = 70, spread = 9, speed = 22 },
	},
	RoundLost = {
		Sound = "RoundLost",
		Shake = { magnitude = 0.5, duration = 0.9, radius = 200 },
	},
	Purchase = {
		Sound = "Purchase",
		Burst = { rarity = "Victory", count = 40, spread = 6, speed = 16 },
		Shake = { magnitude = 0.4, duration = 0.22, radius = 50 },
	},
}

return EffectRegistry
