--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local function fallSeconds(height: number): number
	local speed, gravity = WeaponConfig.DropSpeed, ArenaConfig.Gravity
	return (-speed + math.sqrt(speed * speed + 2 * gravity * height)) / gravity
end

-- `shaftDepth` and `shaftRadius` tunes bore a shaft that deep, that wide, straight down under each strike's blast.
local function landFn(tune: { [string]: number }): PlanCore.LandFn
	local depth, radius = tune.shaftDepth, tune.shaftRadius
	if not depth or not radius or radius <= 0 then
		return PlanCore.ImpactFn(tune.share)
	end
	return function(ctx: Ctx, shot: Shot)
		local carves = {}
		for below = radius * 0.8, depth, radius * 0.8 do
			table.insert(carves, { shot.impactX, shot.impactY - below, radius })
		end
		PlanCore.Impact(ctx, shot, tune.share, { x = 0, y = 0, carves = carves })
	end
end

-- A `slant` tune drifts each strike sideways (toward `dir`) as it falls, starting upwind of its spot so it still
-- lands on it.
local function strike(ctx: Ctx, x: number, wave: number, dir: number)
	if not PlanCore.Inside(ctx, x) then
		return
	end
	local tune = ctx.tune
	local slant = (tune.slant or 0) * dir
	local startX = x - slant * fallSeconds(tune.height)
	if not PlanCore.Inside(ctx, startX) then
		startX, slant = x, 0
	end
	local options = PlanCore.Drop(ctx, startX, PlanCore.Surface(ctx, x) + tune.height)
	options.vx = slant
	PlanCore.Fly(ctx, options, "Drop", landFn(tune), wave)
end

-- Wave after wave across the whole marked area, every other wave offset by half a gap.
local function sweep(inner: Ctx, centre: number)
	local tune = inner.tune
	for wave = 0, tune.waves - 1 do
		local stagger = if wave % 2 == 1 then tune.spacing / 2 else 0
		for index = 0, tune.perWave - 1 do
			local x = centre + (index - (tune.perWave - 1) / 2) * tune.spacing + stagger
			PlanCore.At(inner, tune.delay + wave * tune.waveGap + index * tune.dropGap, function()
				strike(inner, x, wave + 1, 1)
			end)
		end
	end
end

-- One strip per wave, left to right, or with a `followShot` tune in the direction the marker flew; the strips show on
-- the ground (harmlessly) until their wave lands.
local function strips(inner: Ctx, centre: number, restX: number, restY: number, dir: number)
	local tune = inner.tune
	local marks = {}
	for wave = 0, tune.waves - 1 do
		local stripX = centre + dir * (wave - (tune.waves - 1) / 2) * tune.stripGap
		local start = tune.delay + wave * tune.waveGap
		table.insert(marks, { stripX, start + (tune.perWave - 1) * tune.dropGap + fallSeconds(tune.height) })
		for index = 0, tune.perWave - 1 do
			local x = stripX + dir * (index - (tune.perWave - 1) / 2) * tune.spacing
			PlanCore.At(inner, start + index * tune.dropGap, function()
				strike(inner, x, wave + 1, dir)
			end)
		end
	end
	PlanCore.Blast(inner, {
		x = restX,
		y = restY,
		shape = "Single",
		radiusMul = 0,
		craterMul = 0,
		effect = "None",
		fx = { marks = marks, markWidth = tune.spacing * (tune.perWave - 1) + inner.weapon.radius },
	})
end

return function(ctx: Ctx)
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Marker", function(inner: Ctx, shot: Shot)
		if inner.tune.stripGap then
			local x, y = PlanCore.Rest(inner, shot)
			local dir = if inner.tune.followShot == 1 then PlanCore.Direction(shot, inner.input.angle) else 1
			strips(inner, shot.impactX, x, y, dir)
		else
			sweep(inner, shot.impactX)
		end
	end)
end
