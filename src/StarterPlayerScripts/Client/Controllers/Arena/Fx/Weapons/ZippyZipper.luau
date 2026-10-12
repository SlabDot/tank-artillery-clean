--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local GOLD = Color3.fromRGB(255, 206, 60)
local GOLD_LIGHT = Color3.fromRGB(255, 240, 160)
local CYAN = Color3.fromRGB(80, 230, 255)
local TEETH = 4
local TOOTH_SIZE = Vector3.new(0.9, 0.7, 0.4)
local TOOTH_GAP = 0.8
local TOOTH_RISE = 2.2
local TOOTH_SECONDS = 0.35
local FLASH_SECONDS = 0.25
local SPARK_COUNT = 6
local SPARK_SPEED = 22
local SPARK_LIFE = 0.4
local TOOTH_PITCH_STEP = 0.08

local Kit: FxKitTypes.Kit = {}

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.kind == "Skim" then { spin = 0, trailColor = CYAN } else nil
end

-- A row of interlocking teeth flashes over each notch, alternating above and below like a zip closing.
function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	local fx = data.fx
	local notch = if type(fx) == "table" and type(fx.tooth) == "number" then fx.tooth else 1
	FxSound.Cue(data.weaponId, "Tooth", center, 1 + (notch - 1) * TOOTH_PITCH_STEP)
	for index = 1, TEETH do
		local side = if index % 2 == 0 then 1 else -1
		local offset = Vector3.new((index - (TEETH + 1) / 2) * TOOTH_GAP, side * TOOTH_SIZE.Y * 0.5, 0)
		local tooth = FxDraw.Neon("ZipTooth", TOOTH_SIZE, GOLD, CFrame.new(center + offset), TOOTH_SECONDS)
		if tooth then
			local goal = { CFrame = tooth.CFrame + Vector3.new(0, TOOTH_RISE, 0), Transparency = 1 }
			FxArena.Tween(tooth, TOOTH_SECONDS, goal)
		end
	end
	local flash = FxBlasts.GlowBall(center, radius * 0.4, GOLD_LIGHT, FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius, Transparency = 1 })
	end
	FxDraw.Spray(center, SPARK_COUNT, { GOLD, GOLD_LIGHT }, SPARK_SPEED, true, SPARK_LIFE)
end

return Kit
