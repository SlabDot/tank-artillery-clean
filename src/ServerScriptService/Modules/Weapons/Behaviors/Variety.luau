--!strict
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")
local Bounce = require("./Bounce")
local Roller = require("./Roller")
local Spread = require("./Spread")

type Ctx = PlanCore.Ctx

-- Each shot is one of four Variety balls, picked by weight, and does what its face says: red grins and chomps,
-- yellow is happy and bounces, pink cries and bursts into tears, blue is angry and charges along the ground.
-- `ctx.variant` rides on every projectile and blast so clients draw that ball. Each ball's knobs are prefixed in the
-- weapon's tune and handed to the behaviour it borrows under that behaviour's names.
local RED, YELLOW, PINK, BLUE = 1, 2, 3, 4

local function pick(tune: { [string]: number }): number
	local weights = { tune.redWeight, tune.yellowWeight, tune.pinkWeight, tune.blueWeight }
	local total = 0
	for _, weight in weights do
		total += math.max(0, weight)
	end
	local roll = math.random() * total
	for variant, weight in weights do
		roll -= math.max(0, weight)
		if roll < 0 then
			return variant
		end
	end
	return RED
end

-- The red one bites: a direct tank hit goes all the way to maxDamage and a little past it.
local function chomp(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Ballistics.Shot)
		local bite = shot.kind == "Tank"
		local spec: PlanCore.BlastSpec = { x = 0, y = 0, bonus = if bite then 1 else 0, fx = { bite = bite } }
		PlanCore.Impact(inner, shot, if bite then tune.redBite else 1, spec)
	end)
end

return function(ctx: Ctx)
	local tune = ctx.tune
	local forced = ctx.input.variant
	local variant = if forced and forced >= RED and forced <= BLUE then forced else pick(tune)
	ctx.variant = variant
	if variant == YELLOW then
		ctx.tune = { bounces = tune.yellowBounces, keep = tune.yellowKeep }
		Bounce(ctx)
	elseif variant == PINK then
		ctx.tune = { count = tune.pinkCount, spread = tune.pinkSpread, share = tune.pinkShare }
		Spread(ctx)
	elseif variant == BLUE then
		ctx.tune = { fuse = tune.blueFuse, stopWhenSlow = 0, fullSpeed = tune.blueFullSpeed }
		Roller(ctx)
	else
		chomp(ctx)
	end
end
