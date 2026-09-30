--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local GroundMotion = require(script.Parent.GroundMotion)
local PlanCore = require(script.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local FamilyGround = {}

local function pathEnd(ctx: Ctx, path: GroundMotion.Path, share: number?, bonus: number?)
	PlanCore.Blast(ctx, { x = path.endX, y = path.endY, share = share, bonus = bonus, directId = path.hitId })
end

-- Anything but a clean ground landing just blows where it stopped.
local function landedOnGround(ctx: Ctx, shot: Shot, share: number?): boolean
	if shot.kind == "Terrain" then
		return true
	end
	PlanCore.Impact(ctx, shot, share)
	return false
end

function FamilyGround.Roller(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if not landedOnGround(inner, shot) then
			return
		end
		local path = GroundMotion.Roll(inner.heights, {
			x = shot.impactX,
			vx = shot.vx * WeaponConfig.RollKeep,
			seconds = tune.fuse,
			stopWhenSlow = tune.stopWhenSlow == 1,
			targets = PlanCore.Targets(inner),
		})
		PlanCore.Follow(inner, path.samples, "Roll", function()
			local bonus = if tune.fullSpeed > 0 then path.peakSpeed / tune.fullSpeed else 0
			pathEnd(inner, path, 1, bonus)
		end)
	end)
end

local function skim(ctx: Ctx, x: number, dir: number, distance: number, speed: number): GroundMotion.Path
	return GroundMotion.Skim(ctx.heights, {
		x = x,
		dir = dir,
		distance = distance,
		speed = speed,
		targets = PlanCore.Targets(ctx),
	})
end

function FamilyGround.YoYo(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if not landedOnGround(inner, shot) then
			return
		end
		local dir = PlanCore.Direction(shot, inner.input.angle)
		local out = skim(inner, shot.impactX, dir, tune.distance, tune.speed)
		PlanCore.Follow(inner, out.samples, "Skim", function()
			pathEnd(inner, out, tune.share)
			local back = skim(inner, out.endX, -dir, math.abs(out.endX - shot.impactX), tune.speed)
			PlanCore.Follow(inner, back.samples, "Skim", function()
				pathEnd(inner, back, tune.share)
			end)
		end)
	end)
end

function FamilyGround.Zipper(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		local dir = PlanCore.Direction(shot, inner.input.angle)
		PlanCore.Impact(inner, shot, tune.share)
		for index = 1, tune.count - 1 do
			local x = shot.impactX + dir * tune.step * index
			if x < 0 or x > Terrain.Width() then
				break
			end
			PlanCore.At(inner, tune.gap * index, function()
				PlanCore.Blast(inner, { x = x, y = PlanCore.Surface(inner, x), share = tune.share })
			end)
		end
	end)
end

function FamilyGround.Burrow(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if not landedOnGround(inner, shot) then
			return
		end
		local path = GroundMotion.Skim(inner.heights, {
			x = shot.impactX,
			dir = PlanCore.Direction(shot, inner.input.angle),
			distance = tune.distance,
			speed = tune.speed,
			offset = -tune.depth,
			targets = PlanCore.Targets(inner),
			columnHit = true,
		})
		PlanCore.Follow(inner, path.samples, "Burrow", function()
			PlanCore.Blast(inner, { x = path.endX, y = PlanCore.Surface(inner, path.endX), directId = path.hitId })
		end)
	end)
end

function FamilyGround.Wheels(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		local dir = PlanCore.Direction(shot, inner.input.angle)
		local x = math.clamp(shot.impactX, 0, Terrain.Width())
		for _, side in { -1, 1 } do
			local path = skim(inner, x, side, tune.speed * tune.seconds, tune.speed)
			PlanCore.Follow(inner, path.samples, "Wheel", function()
				pathEnd(inner, path, tune.share)
			end)
		end
		PlanCore.Fly(inner, {
			x = x,
			y = PlanCore.Surface(inner, x) + WeaponConfig.SurfaceLift,
			vx = dir * tune.hopSpeed * tune.hopForward,
			vy = tune.hopSpeed,
			wind = inner.input.wind,
			windMul = 0,
			targets = {},
		}, "Wheel", function(last: Ctx, hop: Shot)
			PlanCore.Impact(last, hop, tune.share)
		end)
	end)
end

function FamilyGround.Drill(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		PlanCore.Impact(inner, shot, tune.share)
		for index = 1, tune.count - 1 do
			local y = math.max(ArenaConfig.MinHeight, shot.impactY - tune.step * index)
			PlanCore.At(inner, tune.gap * index, function()
				PlanCore.Blast(inner, { x = shot.impactX, y = y, share = tune.share })
			end)
		end
	end)
end

function FamilyGround.Bore(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		local speed = math.sqrt(shot.vx * shot.vx + shot.vy * shot.vy)
		if not landedOnGround(inner, shot) or speed < 1e-3 then
			return
		end
		local bore = Ballistics.Fly(inner.heights, {
			x = shot.impactX,
			y = shot.impactY,
			vx = shot.vx / speed * tune.speed,
			vy = shot.vy / speed * tune.speed,
			wind = 0,
			targets = PlanCore.Targets(inner),
			gravityMul = 0,
			maxDistance = tune.length,
			ignoreTerrain = true,
		})
		local endY = math.max(bore.impactY, ArenaConfig.MinHeight)
		local carves = {}
		local radius = tune.boreRadius * inner.input.blastMul
		local steps = math.max(1, math.floor(tune.length / tune.spacing))
		for index = 0, steps do
			local t = index / steps
			local x = shot.impactX + (bore.impactX - shot.impactX) * t
			local y = shot.impactY + (endY - shot.impactY) * t
			table.insert(carves, { x, y, radius })
		end
		PlanCore.Follow(inner, bore.samples, "Bore", function()
			PlanCore.Blast(inner, { x = bore.impactX, y = endY, directId = bore.hitId, carves = carves })
		end)
	end)
end

function FamilyGround.Breach(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		PlanCore.Impact(inner, shot, tune.firstShare)
		if shot.kind == "Out" then
			return
		end
		local skip = if shot.hitId then { [shot.hitId] = true } else nil
		PlanCore.At(inner, tune.gap, function()
			PlanCore.Fly(inner, {
				x = shot.impactX,
				y = shot.impactY,
				vx = shot.vx,
				vy = shot.vy,
				wind = inner.input.wind,
				targets = {},
				skip = skip,
			}, "Shell", function(last: Ctx, second: Shot)
				PlanCore.Impact(last, second, tune.secondShare, { x = 0, y = 0, craterMul = tune.secondCraterMul })
			end)
		end)
	end)
end

return FamilyGround
