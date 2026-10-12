--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Match.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local PlanCore = require(script.Parent.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

-- A `fallSpeed` tune makes the drops sink at that steady speed, like a parachute, instead of falling.
local function dropOptions(ctx: Ctx, x: number): Ballistics.FlyOptions
	local tune = ctx.tune
	local options = PlanCore.Drop(ctx, x, PlanCore.Surface(ctx, x) + tune.height)
	if tune.fallSpeed then
		options.vy = -tune.fallSpeed
		options.gravityMul = 0
	end
	return options
end

local function fallSeconds(tune: { [string]: number }): number
	if tune.fallSpeed then
		return tune.height / tune.fallSpeed
	end
	local speed, gravity = WeaponConfig.DropSpeed, ArenaConfig.Gravity
	return (-speed + math.sqrt(speed * speed + 2 * gravity * tune.height)) / gravity
end

-- Shows where the drops will land, from the moment the marker settles until they get there; it hurts nothing.
local function mark(ctx: Ctx, x: number, y: number, spots: { number }, seconds: number)
	local marks = {}
	for _, spot in spots do
		table.insert(marks, { spot, seconds })
	end
	PlanCore.Blast(ctx, {
		x = x,
		y = y,
		shape = "Single",
		radiusMul = 0,
		craterMul = 0,
		effect = "None",
		fx = { marks = marks },
	})
end

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Marker", function(inner: Ctx, shot: Shot)
		local x, y = PlanCore.Rest(inner, shot)
		local spots = {}
		for index = 1, tune.count do
			local spot = shot.impactX + (index - (tune.count + 1) / 2) * tune.spacing
			if PlanCore.Inside(spot) then
				table.insert(spots, spot)
			end
		end
		mark(inner, x, y, spots, tune.delay + fallSeconds(tune))
		PlanCore.At(inner, tune.delay, function()
			for index, spot in spots do
				PlanCore.Fly(inner, dropOptions(inner, spot), "Drop", PlanCore.ImpactFn(tune.share), index)
			end
		end)
	end)
end
