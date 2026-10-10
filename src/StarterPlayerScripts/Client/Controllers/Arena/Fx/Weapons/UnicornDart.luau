--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local FxArena = require(script.Parent.Parent.FxArena)
local FxBlasts = require(script.Parent.Parent.FxBlasts)
local FxDraw = require(script.Parent.Parent.FxDraw)
local FxKitTypes = require(script.Parent.Parent.FxKitTypes)
local FxKitArt = require(script.Parent.Parent.FxKitArt)

local SPECIAL = SceneryConfig.Fx.Special
local SECONDS = WeaponConfig.Visuals.PierceSeconds
local WHITE = Color3.new(1, 1, 1)
local SPARKLE_SPEED = 30
local STARS = 5

local Kit: FxKitTypes.Kit = {}

-- The dart never explodes: a pierce draws only its prismatic flash, and the ground simply swallows it.
function Kit.Quiet(): boolean
	return true
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if FxKitArt.EndedOnTank(info.samples) then
		return nil
	end
	return {
		Finish = function(position: Vector3)
			FxDraw.Spray(position, 5, SPECIAL.PierceColors, SPARKLE_SPEED * 0.3, true, SECONDS * 2)
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y = FxDraw.Number(data.x), FxDraw.Number(data.y)
	if not x or not y or data.shape ~= "Single" then
		return
	end
	local position = FxDraw.At(x, y)
	local flash = FxBlasts.GlowBall(position, SPECIAL.PierceFlash * 0.4, WHITE, SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, SECONDS, { Size = Vector3.one * SPECIAL.PierceFlash, Transparency = 1 })
	end
	FxKitArt.Stars(position, STARS, SPECIAL.PierceColors, 0.9, SPECIAL.PierceFlash * 1.2, SECONDS * 1.5)
	FxDraw.Spray(position, SPECIAL.PierceSparkles, SPECIAL.PierceColors, SPARKLE_SPEED, true, SECONDS * 3)
end

return Kit
