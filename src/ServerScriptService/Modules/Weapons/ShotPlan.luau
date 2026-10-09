--!strict
local FamilyAir = require(script.Parent.FamilyAir)
local FamilyCluster = require(script.Parent.FamilyCluster)
local FamilyGround = require(script.Parent.FamilyGround)
local PlanCore = require(script.Parent.PlanCore)

local BEHAVIORS: { [string]: (PlanCore.Ctx) -> () } = {
	Impact = FamilyAir.Impact,
	Spread = FamilyAir.Spread,
	Sequence = FamilyAir.Sequence,
	Mound = FamilyAir.Mound,
	Float = FamilyAir.Float,
	Bounce = FamilyAir.Bounce,
	Pierce = FamilyAir.Pierce,
	Seeker = FamilyAir.Seeker,
	Splitter = FamilyAir.Splitter,
	Cone = FamilyAir.Cone,
	Roller = FamilyGround.Roller,
	YoYo = FamilyGround.YoYo,
	Zipper = FamilyGround.Zipper,
	Burrow = FamilyGround.Burrow,
	Wheels = FamilyGround.Wheels,
	Drill = FamilyGround.Drill,
	Bore = FamilyGround.Bore,
	Breach = FamilyGround.Breach,
	Bloom = FamilyCluster.Bloom,
	Quills = FamilyCluster.Quills,
	Sticky = FamilyCluster.Sticky,
	Pull = FamilyCluster.Pull,
	Drops = FamilyCluster.Drops,
	Shower = FamilyCluster.Shower,
	Waves = FamilyCluster.Waves,
	Mines = FamilyCluster.Mines,
	Chain = FamilyCluster.Chain,
	Ring = FamilyCluster.Ring,
}

local ShotPlan = {}

local function hasBlast(plan: PlanCore.Plan): boolean
	for _, op in plan.ops do
		if op.blast then
			return true
		end
	end
	return false
end

function ShotPlan.Supports(behavior: string): boolean
	return BEHAVIORS[behavior] ~= nil
end

-- Simulates the whole shot on copies of the ground and tanks. The result is a timeline the server replays for real.
function ShotPlan.Build(input: PlanCore.Input): PlanCore.Plan
	local ctx = PlanCore.New(input)
	local behavior = BEHAVIORS[input.weapon.behavior] or FamilyAir.Impact
	behavior(ctx)
	local plan = PlanCore.Run(ctx)
	if not hasBlast(plan) then
		local last = plan.projectiles[#plan.projectiles]
		local point = if last then last.samples[#last.samples] else { input.originX, input.originY }
		ctx.now = plan.duration
		-- Radius 0: clients draw nothing for a shot that only fizzled out.
		PlanCore.Blast(ctx, { x = point[1], y = point[2], share = 0, radiusMul = 0, craterMul = 0, effect = "None" })
	end
	return plan
end

return ShotPlan
