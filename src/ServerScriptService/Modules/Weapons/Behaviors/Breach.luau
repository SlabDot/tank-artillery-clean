--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- How far the ground before the first blast stood above the first impact anywhere between the two impacts.
local function coverHeight(ground: Terrain.Heights, first: Shot, second: Shot): number
	local fromX = math.clamp(math.min(first.impactX, second.impactX), 0, Terrain.Width(ground))
	local toX = math.clamp(math.max(first.impactX, second.impactX), 0, Terrain.Width(ground))
	local highest = Terrain.HeightAt(ground, fromX)
	local x = fromX
	while x < toX do
		x = math.min(toX, x + ArenaConfig.ColumnWidth)
		highest = math.max(highest, Terrain.HeightAt(ground, x))
	end
	return highest - first.impactY
end

-- Two tank-only tweaks, each off unless its tune is set: `directBonus` adds to the second charge's share after a
-- direct hit, and `coverMin` shrinks the second charge by `openRadiusMul` when the first only struck open ground.
local function secondSpec(ctx: Ctx, ground: Terrain.Heights?, first: Shot, second: Shot): (number, number)
	local tune = ctx.tune
	local share = tune.secondShare
	if tune.directBonus and first.kind == "Tank" then
		share += tune.directBonus
	end
	local radiusMul = 1
	if ground and first.kind == "Terrain" and coverHeight(ground, first, second) < tune.coverMin then
		radiusMul = tune.openRadiusMul
	end
	return share, radiusMul
end

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		local ground = if tune.coverMin then table.clone(inner.heights) else nil
		PlanCore.Impact(inner, shot, tune.firstShare, { x = 0, y = 0, fx = { charge = 1 } })
		if shot.kind == "Out" then
			return
		end
		local skip = if shot.hitId then { [shot.hitId] = true } else nil
		PlanCore.Record(inner, GroundMotion.Hold(shot.impactX, shot.impactY, tune.gap), "Shell", 2)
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
				local share, radiusMul = secondSpec(last, ground, shot, second)
				PlanCore.Impact(last, second, share, {
					x = 0,
					y = 0,
					radiusMul = radiusMul,
					craterMul = tune.secondCraterMul,
					fx = { charge = 2 },
				})
			end, 2)
		end)
	end, 1)
end
