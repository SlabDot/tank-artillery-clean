--!strict

local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local FxBits = require("./FxBits")
local FxBursts = require("./FxBursts")
local FxCamera = require("./FxCamera")
local FxExplosionStyle = require("./FxExplosionStyle")
local FxLabels = require("./FxLabels")
local FxPartPool = require("./FxPartPool")
local FxSound = require("./FxSound")
local FxVfx = require("./FxVfx")

local FX = SceneryConfig.Fx
local BLAST = FX.Blast
local DEBRIS = FX.Debris
local KILL = FX.Kill
local SPECIAL = FX.Special
local VISUALS = WeaponConfig.Visuals
local WHITE = Color3.new(1, 1, 1)
local CORE_COLOR = Color3.fromRGB(255, 250, 230)
local SMOKE_DARK = Color3.fromRGB(70, 66, 64)
local SMOKE_LIGHT = Color3.fromRGB(150, 146, 142)
local MAX_LIGHT_RANGE = 60
local HULL_LIFT = 1.5
local QUAD = Enum.EasingStyle.Quad
local OUT = Enum.EasingDirection.Out

-- A blast is only handed its weapon's look, so the weapon is found back from it.
local WEAPON_OF_STYLE: { [FxArena.Style]: string } = {}
for _, weaponId in WeaponConfig.Order do
	local look = FxArena.StyleOf(weaponId)
	WEAPON_OF_STYLE[look] = WEAPON_OF_STYLE[look] or weaponId
end

local FxBlasts = {}

local pool: FxPartPool.Pool? = nil

local function behaviorOf(style: FxArena.Style): WeaponConfig.Behavior?
	local weaponId = WEAPON_OF_STYLE[style]
	local weapon = if weaponId then WeaponConfig.Weapons[weaponId] else nil
	return if weapon then weapon.behavior else nil
end

function FxBlasts.GlowBall(position: Vector3, diameter: number, color: Color3, lifetime: number): Part?
	local owner = pool
	if not owner then
		return nil
	end
	local size = Vector3.one * diameter
	local ball = FxPartPool.Take(owner, CFrame.new(position), size, color, Enum.Material.Neon, Enum.PartType.Ball)
	FxPartPool.GiveLater(owner, ball, lifetime)
	return ball
end

local function flashLight(flash: Part, radius: number, delay: number, hot: Color3)
	if FxArena.quality.low then
		return
	end
	local light = Instance.new("PointLight")
	light.Color = hot
	light.Range = ArenaScale.Studs(math.min(MAX_LIGHT_RANGE, radius * BLAST.LightRangePerRadius))
	light.Brightness = BLAST.LightBrightness
	light.Parent = flash
	FxArena.Tween(light, BLAST.LightSeconds, { Brightness = 0 }, QUAD, OUT, delay)
end

local function puffs(position: Vector3, radius: number, color: Color3, delay: number, hot: Color3)
	local rng = FxArena.rng
	for index = 1, FxArena.Count(BLAST.FireballPuffs) do
		local offset =
			Vector3.new(rng:NextNumber(-0.5, 0.5) * radius, rng:NextNumber(-0.2, 0.6) * radius, rng:NextNumber(-1, 1))
		local puffDelay = delay + index * 0.04
		local seconds = BLAST.FireballSeconds * rng:NextNumber(0.8, 1.2)
		local tint = color:Lerp(hot, rng:NextNumber())
		local puff = FxBlasts.GlowBall(position + offset, radius * 0.25, tint, puffDelay + seconds + 0.1)
		if puff then
			puff.Transparency = 0.1
			local goal = { Size = Vector3.one * radius * rng:NextNumber(0.8, 1.2), Transparency = 1 }
			FxArena.Tween(puff, seconds, goal, QUAD, OUT, puffDelay)
		end
	end
end

local function fireball(position: Vector3, radius: number, color: Color3, delay: number, hot: Color3?)
	local glow = hot or BLAST.FireballHot
	local flash = FxBlasts.GlowBall(position, radius * BLAST.FlashScale * 0.5, WHITE, delay + BLAST.LightSeconds + 0.1)
	if flash then
		local goal = { Size = Vector3.one * radius * BLAST.FlashScale, Transparency = 1 }
		FxArena.Tween(flash, BLAST.FlashSeconds, goal, QUAD, OUT, delay)
		flashLight(flash, radius, delay, glow)
	end

	local ball = FxBlasts.GlowBall(position, radius * 0.4, color, delay + BLAST.FireballSeconds + 0.1)
	if ball then
		ball.Transparency = 0.15
		local goal = { Size = Vector3.one * radius * 2.1, Transparency = 1 }
		FxArena.Tween(ball, BLAST.FireballSeconds, goal, QUAD, OUT, delay)
	end

	local core = FxBlasts.GlowBall(position, radius * 0.3, CORE_COLOR, delay + BLAST.FireballSeconds)
	if core then
		local goal = { Size = Vector3.one * radius * 1.2, Transparency = 1 }
		FxArena.Tween(core, BLAST.FireballSeconds * 0.6, goal, QUAD, OUT, delay)
	end
	puffs(position, radius, color, delay, glow)
end

local function smoke(position: Vector3, scale: number, count: number, tint: ColorSequence?)
	FxBursts.Emit(position, count, {
		color = tint or ColorSequence.new(SMOKE_DARK, SMOKE_LIGHT),
		size = FxArena.Fade(3 * scale, 9 * scale),
		transparency = FxArena.Fade(0.4, 1),
		lifetime = NumberRange.new(BLAST.SmokeLife * 0.6, BLAST.SmokeLife),
		speed = NumberRange.new(3, 9),
		spread = Vector2.new(40, 40),
		acceleration = Vector3.new(FxArena.wind * 0.5, 5, 0),
		drag = 1.5,
		rotation = NumberRange.new(0, 360),
		rotSpeed = NumberRange.new(-25, 25),
	}, Vector3.yAxis)
end

local function chunkColor(): Color3
	if FxArena.rng:NextNumber() < DEBRIS.GrassShare then
		return FxArena.grassColor
	end
	return FxArena.Pick(DEBRIS.Colors)
end

local function chunks(position: Vector3, radius: number, crater: number)
	local rng = FxArena.rng
	local count = FxArena.Count(math.min(DEBRIS.Max, math.floor(crater * DEBRIS.PerRadius)))
	for _ = 1, count do
		local theta = math.rad(rng:NextNumber(15, 165))
		local speed = rng:NextNumber(DEBRIS.SpeedMin, DEBRIS.SpeedMax) * (0.7 + radius / 40)
		local size = rng:NextNumber(DEBRIS.SizeMin, DEBRIS.SizeMax)
		local scatter =
			Vector3.new(rng:NextNumber(-0.5, 0.5) * crater, rng:NextNumber(-0.3, 0.3) * crater, rng:NextNumber(-1, 2))
		FxBits.Spawn({
			position = position + scatter,
			velocity = Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, rng:NextNumber(-3, 3)),
			size = Vector3.new(size, size * rng:NextNumber(0.6, 1), size),
			color = chunkColor(),
			life = DEBRIS.Life * rng:NextNumber(0.8, 1.2),
			gravity = DEBRIS.Gravity,
			neon = false,
			grounded = true,
		})
	end
end

local function embers(position: Vector3, colors: { Color3 }?)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(BLAST.EmberCount) do
		local theta = math.rad(rng:NextNumber(20, 160))
		local speed = rng:NextNumber(25, 55)
		FxBits.Spawn({
			position = position,
			velocity = Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, rng:NextNumber(-2, 2)),
			size = Vector3.one * rng:NextNumber(0.25, 0.45),
			color = if colors then FxArena.Pick(colors) else BLAST.EmberColor:Lerp(BLAST.FireballHot, rng:NextNumber()),
			life = rng:NextNumber(0.6, 1.1),
			gravity = 35,
			neon = true,
			grounded = false,
		})
	end
end

local function dust(position: Vector3, scale: number)
	local color = ColorSequence.new(DEBRIS.Colors[1]:Lerp(WHITE, 0.2))
	FxBursts.Emit(position, BLAST.DustPuff, {
		color = color,
		size = FxArena.Fade(2 * scale, 7 * scale),
		transparency = FxArena.Fade(0.3, 1),
		lifetime = NumberRange.new(0.6, 1.3),
		speed = NumberRange.new(10, 26),
		spread = Vector2.new(180, 180),
		drag = 3,
	})
	local skirt: FxBursts.Burst = {
		color = color,
		size = FxArena.Fade(1.5 * scale, 5 * scale),
		transparency = FxArena.Fade(0.35, 1),
		lifetime = NumberRange.new(0.7, 1.4),
		speed = NumberRange.new(18, 34),
		spread = Vector2.new(12, 12),
		drag = 4,
	}
	FxBursts.Emit(position, BLAST.DustSkirt, skirt, Vector3.new(-1, 0.15, 0))
	FxBursts.Emit(position, BLAST.DustSkirt, skirt, Vector3.new(1, 0.15, 0))
end

function FxBlasts.Reset(folder: Folder?)
	pool = if folder then FxPartPool.new(folder, "Glow") else nil
end

local function grow(position: Vector3, radius: number, crater: number, delay: number)
	local seconds = VISUALS.GrowSeconds
	local puff = FxBlasts.GlowBall(position, radius * 0.3, SPECIAL.GrowColor, delay + seconds + 0.1)
	if puff then
		puff.Transparency = 0.5
		FxArena.Tween(puff, seconds, { Size = Vector3.one * radius * 1.4, Transparency = 1 }, QUAD, OUT, delay)
	end
	FxLabels.Ring(position, {
		from = radius * 0.4,
		to = crater * 2.4,
		color = SPECIAL.GrowColor,
		seconds = seconds,
		thickness = BLAST.RingStroke,
		delay = delay,
	})
	FxBursts.Emit(position, SPECIAL.GrowPuff, {
		color = ColorSequence.new(DEBRIS.Colors[1]:Lerp(WHITE, 0.25)),
		size = FxArena.Fade(1.5, 5),
		transparency = FxArena.Fade(0.35, 1),
		lifetime = NumberRange.new(0.6, 1.2),
		speed = NumberRange.new(6, 14),
		spread = Vector2.new(50, 50),
		drag = 3,
	}, Vector3.yAxis)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(SPECIAL.GrowLeaves) do
		local size = rng:NextNumber(0.4, 0.8)
		FxBits.Spawn({
			position = position + Vector3.new(rng:NextNumber(-0.5, 0.5) * crater, crater * 0.5, rng:NextNumber(-1, 1)),
			velocity = Vector3.new(rng:NextNumber(-8, 8), rng:NextNumber(12, 22), 0),
			size = Vector3.new(size, size * 0.3, size),
			color = SPECIAL.GrowColor:Lerp(FxArena.grassColor, rng:NextNumber()),
			life = DEBRIS.Life,
			gravity = DEBRIS.Gravity * 0.3,
			neon = false,
			grounded = true,
		})
	end
end

local function hollowPuff(position: Vector3, radius: number, crater: number, color: Color3, delay: number)
	local size = radius * BLAST.RingPop
	local puff = FxBlasts.GlowBall(position, size * 0.4, color, delay + BLAST.FireballSeconds + 0.1)
	if puff then
		puff.Transparency = 0.35
		FxArena.Tween(puff, BLAST.FireballSeconds, { Size = Vector3.one * size * 2, Transparency = 1 }, QUAD, OUT, delay)
	end
	chunks(position, size, crater)
	dust(position, size / 12)
	smoke(position, size / 12, math.ceil(BLAST.SmokePuffs / 2), ColorSequence.new(color, SMOKE_LIGHT))
end

function FxBlasts.Blast(
	x: number,
	y: number,
	radius: number,
	crater: number,
	style: FxArena.Style,
	delay: number,
	mound: boolean?,
	accent: number?
)
	local behavior = behaviorOf(style)
	-- A cone's fire is drawn from the barrel by FxFlame, and a fizzled shot has nothing to show.
	if radius <= 0 or behavior == "Cone" then
		return
	end
	local position = FxArena.World(x, y, 0)
	if mound then
		grow(position, radius, crater, delay)
		return
	end
	if behavior == "Ring" then
		hollowPuff(position, radius, crater, style.color, delay)
		return
	end
	local share = accent or 1
	local full = share >= 1
	local burst = radius * share
	local look = FxExplosionStyle.Default(style.color, BLAST.FireballHot)
	local authored = FxVfx.Explosion(look.explosion.id, position, burst, delay)
	if not authored then
		fireball(position, burst, look.color, delay, look.hot)
	end
	if full then
		FxLabels.Ring(position, {
			from = radius * 0.4,
			to = radius * 3.6,
			color = look.ring,
			seconds = BLAST.RingSeconds,
			thickness = BLAST.RingStroke,
			delay = delay,
		})
	end
	FxLabels.Ring(position, {
		from = burst * 0.3,
		to = burst * 2.4,
		color = WHITE,
		seconds = BLAST.RingSeconds * 0.6,
		thickness = BLAST.RingStroke * 0.6,
		delay = delay,
	})
	chunks(position, radius, crater)
	local scale = radius / 12
	dust(position, scale * share)
	smoke(position, scale * share, math.ceil(BLAST.SmokePuffs * share), look.smoke)
	if not authored and full then
		embers(position, look.sparks)
		FxExplosionStyle.Glyphs(position, radius, look, delay)
	end
end

local function styleBurst(position: Vector3, look: FxExplosionStyle.Look)
	local styled = ExplosionConfig.DeathRadius
	if not FxVfx.Explosion(look.explosion.id, position, styled, 0) then
		fireball(position, styled, look.color, 0, look.hot)
		embers(position, look.sparks)
	end
	FxExplosionStyle.Glyphs(position, styled, look, 0)
	local sound = look.explosion.sound
	if sound then
		FxSound.Play(sound, position)
	end
end

-- Only the killer's explosion style going off over the tank, without the boom, scrap and shake of a real kill.
function FxBlasts.StyleBurst(spot: FxArena.TankSpot, killerId: number)
	local position = FxArena.World(spot.x, spot.y + HULL_LIFT, 1)
	styleBurst(position, FxExplosionStyle.For(killerId, BLAST.EmberColor, BLAST.FireballHot))
end

-- A destroyed tank goes up in its killer's explosion style.
function FxBlasts.KillBoom(spot: FxArena.TankSpot, killerId: number)
	local position = FxArena.World(spot.x, spot.y + HULL_LIFT, 1)
	local radius = KILL.BoomRadius
	local look = FxExplosionStyle.For(killerId, BLAST.EmberColor, BLAST.FireballHot)
	local styled = ExplosionConfig.DeathRadius
	styleBurst(position, look)
	FxSound.Play(ExplosionConfig.DeathBoom, position)
	FxLabels.Ring(position, {
		from = styled * 0.3,
		to = styled * 2.6,
		color = look.ring,
		seconds = BLAST.RingSeconds,
		thickness = BLAST.RingStroke,
		delay = 0,
	})
	FxLabels.StarBurst(FxArena.World(spot.x, spot.y + HULL_LIFT, 3))
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(KILL.Scrap) do
		local theta = math.rad(rng:NextNumber(30, 150))
		local speed = rng:NextNumber(20, 42)
		local size = rng:NextNumber(0.6, 1.5)
		FxBits.Spawn({
			position = position,
			velocity = Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, rng:NextNumber(-3, 3)),
			size = Vector3.new(size, size * 0.5, size * rng:NextNumber(0.8, 1.6)),
			color = FxArena.Pick(KILL.ScrapColors),
			life = DEBRIS.Life * 1.3,
			gravity = DEBRIS.Gravity,
			neon = false,
			grounded = true,
		})
	end
	smoke(position, radius / 12, math.ceil(BLAST.SmokePuffs / 2), look.smoke)
	FxCamera.Flash()
	FxCamera.Shake(styled * FX.Camera.ShakePerRadius * FX.Camera.ShakeBigBonus)
end

return FxBlasts
