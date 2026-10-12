--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local GroundMotion = require("@game/ServerScriptService/Modules/Weapons/GroundMotion")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

return function(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		local x, y = PlanCore.Rest(inner, shot)
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, tune.openDelay), "Pod", function()
			for index = 1, tune.petals do
				local angle = 90 - tune.petalSpread / 2 + tune.petalSpread * (index - 1) / math.max(1, tune.petals - 1)
				local radians = math.rad(angle)
				PlanCore.Fly(inner, {
					x = x,
					y = y + WeaponConfig.SurfaceLift,
					vx = math.cos(radians) * tune.petalSpeed,
					vy = math.sin(radians) * tune.petalSpeed,
					wind = inner.input.wind,
					targets = {},
					ignoreId = shot.hitId,
					graceSeconds = ArenaConfig.ShooterGraceSeconds,
				}, "Petal", PlanCore.ImpactFn(tune.share), index)
			end
		end)
	end)
end
