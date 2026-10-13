--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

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
	options.windMul = tune.windMul or 0
	return options
end

-- With a `windMul` tune the drops drift, so each target is wherever its drop would come down on today's ground.
local function drifted(ctx: Ctx, spot: number): (number?, number)
	local shot = Ballistics.Fly(ctx.heights, dropOptions(ctx, spot))
	if shot.kind == "Out" then
		return nil, shot.flightSeconds
	end
	return shot.impactX, shot.flightSeconds
end

local function fallSeconds(tune: { [string]: number }): number
	if tune.fallSpeed then
		return tune.height / tune.fallSpeed
	end
	local speed, gravity = WeaponConfig.DropSpeed, ArenaConfig.Gravity
	return (-speed + math.sqrt(speed * speed + 2 * gravity * tune.height)) / gravity
end

-- Shows where the drops will land, from the moment the marker settles until each gets there; it hurts nothing.
local function mark(ctx: Ctx, x: number, y: number, spots: { number }, releases: { number }, fall: number)
	local marks = {}
	for index, spot in spots do
		local landX: number?, seconds = spot, fall
		if ctx.tune.windMul then
			landX, seconds = drifted(ctx, spot)
		end
		if landX then
			table.insert(marks, { landX, releases[index] + seconds })
		end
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
			if PlanCore.Inside(inner, spot) then
				table.insert(spots, spot)
			end
		end
		-- A `dropGap` tune releases the drops one after another in the direction the marker flew, like a strafing run.
		local dir = PlanCore.Direction(shot, inner.input.angle)
		local gap = tune.dropGap or 0
		local releases = {}
		for index in spots do
			local order = if dir > 0 then index - 1 else #spots - index
			releases[index] = tune.delay + order * gap
		end
		mark(inner, x, y, spots, releases, fallSeconds(tune))
		for index, spot in spots do
			PlanCore.At(inner, releases[index], function()
				PlanCore.Fly(inner, dropOptions(inner, spot), "Drop", PlanCore.ImpactFn(tune.share), index)
			end)
		end
	end)
end
