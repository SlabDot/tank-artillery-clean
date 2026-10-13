--!strict
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx

-- "Sharp pencil": with a `powerBonusFrom` tune (a fraction of max power), a direct tank hit fired at least that hard
-- deals `powerBonus` more.
local function land(ctx: Ctx, shot: Ballistics.Shot)
	local tune = ctx.tune
	local share = 1
	local hard = tune.powerBonusFrom and ctx.input.power >= tune.powerBonusFrom * TankConfig.PowerMax
	if hard and shot.kind == "Tank" then
		share += tune.powerBonus
	end
	PlanCore.Impact(ctx, shot, share)
end

return function(ctx: Ctx)
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx, 0, { windMul = ctx.tune.windMul }), "Shell", land)
end
