--!strict
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxKitArt = require(script.Parent.Parent:WaitForChild("FxKitArt"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local SPARKS = { Color3.fromRGB(255, 214, 80), Color3.fromRGB(255, 240, 150), Color3.fromRGB(255, 170, 40) }
local STARS = { Color3.fromRGB(255, 222, 60), Color3.fromRGB(255, 236, 110) }
local BROWN_SMOKE = Color3.fromRGB(120, 86, 58)
local STAR_COUNT = 5

local Kit: FxKitTypes.Kit = {}

function Kit.Ride(): FxKitTypes.Rider?
	return FxKitArt.Sparks(SPARKS, 0.04, 4, 0.35)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y + radius * 0.3)
	FxKitArt.Stars(center, STAR_COUNT, STARS, radius * 0.22, radius * 1.1, 0.7)
	FxSound.Cue(data.weaponId, "Stars", center)
	FxKitArt.Smoke(FxDraw.At(x, y), 6, BROWN_SMOKE, radius / 12)
end

return Kit
