--!strict
--[[
	EffectRegistry: data for every one-shot VFX/SFX. EffectController plays them; server code
	names them through EffectService, e.g. EffectService:PlayAt("MaterialPickup", part).

	Sounds: SoundId 0 plays the `Library` sound from SoundService.SoundEffects instead, or
	nothing when there is no Library. Optional fields: Volume, PitchRange { min, max },
	Looped, RollOffMax (default 80).

	Effects: any of Sound (key into Sounds), Burst { rarity, count, spread, speed },
	Confetti { count, spread, speed }, Shake { magnitude, duration, radius }.

	RollOffMax doubles as the distance at which a diegetic effect stops being a perception
	cue for players; it is not what Joe hears. Joe's hearing comes from JoeConfig.Hearing.
--]]

local EffectRegistry = {}

EffectRegistry.RarityColors = {
	Common    = Color3.fromRGB(180, 180, 180),
	Uncommon  = Color3.fromRGB(80, 200, 120),
	Rare      = Color3.fromRGB(70, 130, 255),
	Secret    = Color3.fromRGB(255, 120, 220),
	Danger    = Color3.fromRGB(255, 70, 70),
	Escape    = Color3.fromRGB(255, 195, 40),
}

EffectRegistry.DefaultParticleTexture = "rbxasset://textures/particles/smoke_main.dds"

EffectRegistry.Sounds = {
	UIClick        = { SoundId = 0, Volume = 0.40, PitchRange = { 0.96, 1.06 } },
	UIOpen         = { SoundId = 0, Volume = 0.50 },
	UIClose        = { SoundId = 0, Volume = 0.50 },
	Purchase       = { SoundId = 0, Volume = 0.75, Library = "Purchase" },
	Error          = { SoundId = 0, Volume = 0.60, Library = "ErrorSound" },
	MaterialPickup = { SoundId = 0, Volume = 0.45, PitchRange = { 0.94, 1.08 }, RollOffMax = 30 },
	CraftComplete  = { SoundId = 0, Volume = 0.60, RollOffMax = 40 },
	CraftFail      = { SoundId = 0, Volume = 0.55, Library = "ErrorSound", RollOffMax = 30 },
	DoorOpen       = { SoundId = 0, Volume = 0.70, PitchRange = { 0.95, 1.05 }, RollOffMax = 55 },
	DoorSlam       = { SoundId = 0, Volume = 0.95, RollOffMax = 90 },
	GlassBreak     = { SoundId = 0, Volume = 1.00, PitchRange = { 0.92, 1.08 }, RollOffMax = 110 },
	ObjectDrop     = { SoundId = 0, Volume = 0.65, Library = "RockDebris", RollOffMax = 60 },
	JoeSpot        = { SoundId = 0, Volume = 1.00, RollOffMax = 160 },
	JoeGrab        = { SoundId = 0, Volume = 1.00, RollOffMax = 120 },
	JoeStun        = { SoundId = 0, Volume = 0.90, RollOffMax = 100 },
	JoeFootstep    = { SoundId = 0, Volume = 0.55, PitchRange = { 0.92, 1.08 }, RollOffMax = 70 },
	CarStart       = { SoundId = 0, Volume = 0.85, RollOffMax = 220 },
	TrapTrigger    = { SoundId = 0, Volume = 0.80, RollOffMax = 80 },
	Heartbeat      = { SoundId = 0, Volume = 0.50, Looped = true, RollOffMax = 0 },
	ObjectiveDone  = { SoundId = 0, Volume = 0.80, Library = "Prize" },
	RoundStart     = { SoundId = 0, Volume = 0.80 },
	RoundLost      = { SoundId = 0, Volume = 0.85 },
	EscapeSuccess  = { SoundId = 0, Volume = 0.95, Library = "Prize" },
	Revive         = { SoundId = 0, Volume = 0.65, RollOffMax = 35 },
}

EffectRegistry.Effects = {
	MaterialPickup = {
		Sound = "MaterialPickup",
		Burst = { rarity = "Uncommon", count = 10, spread = 1.5, speed = 6 },
	},
	MaterialPickupRare = {
		Sound = "MaterialPickup",
		Burst = { rarity = "Rare", count = 22, spread = 2.5, speed = 9 },
	},
	CraftComplete = {
		Sound = "CraftComplete",
		Burst = { rarity = "Uncommon", count = 18, spread = 2, speed = 8 },
	},
	CraftFail = {
		Sound = "CraftFail",
	},
	DoorSlam = {
		Sound = "DoorSlam",
		Shake = { magnitude = 0.35, duration = 0.2, radius = 45 },
	},
	GlassBreak = {
		Sound = "GlassBreak",
		Burst = { rarity = "Common", count = 30, spread = 3, speed = 16 },
		Shake = { magnitude = 0.3, duration = 0.18, radius = 40 },
	},
	ObjectDrop = {
		Sound = "ObjectDrop",
		Burst = { rarity = "Common", count = 8, spread = 1.5, speed = 5 },
	},
	JoeSpot = {
		Sound = "JoeSpot",
		Shake = { magnitude = 0.8, duration = 0.45, radius = 90 },
	},
	JoeGrab = {
		Sound = "JoeGrab",
		Shake = { magnitude = 1.4, duration = 0.6, radius = 60 },
	},
	JoeStun = {
		Sound = "JoeStun",
		Burst = { rarity = "Escape", count = 24, spread = 3, speed = 12 },
		Shake = { magnitude = 0.6, duration = 0.35, radius = 55 },
	},
	TrapTrigger = {
		Sound = "TrapTrigger",
		Burst = { rarity = "Danger", count = 20, spread = 2.5, speed = 12 },
		Shake = { magnitude = 0.45, duration = 0.25, radius = 45 },
	},
	CarStart = {
		Sound = "CarStart",
		Shake = { magnitude = 0.25, duration = 0.8, radius = 120 },
	},
	ObjectiveComplete = {
		Sound = "ObjectiveDone",
		Burst = { rarity = "Escape", count = 34, spread = 4, speed = 14 },
	},
	SecretFound = {
		Sound = "ObjectiveDone",
		Burst = { rarity = "Secret", count = 40, spread = 5, speed = 15 },
	},
	Revive = {
		Sound = "Revive",
		Burst = { rarity = "Uncommon", count = 16, spread = 2, speed = 7 },
	},
	RoundStart = {
		Sound = "RoundStart",
	},
	RoundLost = {
		Sound = "RoundLost",
		Shake = { magnitude = 0.5, duration = 0.9, radius = 200 },
	},
	EscapeSuccess = {
		Sound = "EscapeSuccess",
		Confetti = { count = 70, spread = 9, speed = 22 },
		Shake = { magnitude = 0.35, duration = 0.3, radius = 60 },
	},
	Purchase = {
		Sound = "Purchase",
		Burst = { rarity = "Escape", count = 40, spread = 6, speed = 16 },
		Shake = { magnitude = 0.4, duration = 0.22, radius = 50 },
	},
}

return EffectRegistry
