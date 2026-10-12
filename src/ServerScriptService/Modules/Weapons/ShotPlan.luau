--!strict
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type BehaviorFn = (PlanCore.Ctx) -> ()

local DEFAULT_BEHAVIOR = "Impact"

-- Every module in Behaviors is one behaviour, named after the file; WeaponConfig picks one per weapon.
local BEHAVIORS: { [string]: BehaviorFn } = {}
for _, module in script.Parent.Behaviors:GetChildren() do
	if module:IsA("ModuleScript") then
		BEHAVIORS[module.Name] = require(module) :: any
	end
end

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
	local behavior = BEHAVIORS[input.weapon.behavior] or BEHAVIORS[DEFAULT_BEHAVIOR]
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
