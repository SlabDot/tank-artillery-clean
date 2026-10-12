--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local OUT = 1
local BACK = 2
local SPARKS = {
	[OUT] = { Color3.fromRGB(255, 150, 40), Color3.fromRGB(255, 200, 90) },
	[BACK] = { Color3.fromRGB(60, 230, 255), Color3.fromRGB(170, 245, 255) },
}
local STRING_COLOR = Color3.fromRGB(255, 255, 255)
local STRING_WIDTH = 0.18
-- The model's disc faces sideways; turned a quarter it shows its face to the camera.
local FACE_TURN = CFrame.Angles(0, math.pi / 2, 0)
-- Rolling body radius for each stud of the weapon's shell size.
local ROLL_RADIUS = 1.1
local FLIGHT_SPIN = 6
local SPARK_COUNT = 10
local SPARK_SPEED = 28
local SPARK_LIFE = 0.5
local FLASH_SIZE = 3
local FLASH_SECONDS = 0.25
local WHIRR_CUES = { [OUT] = "Out", [BACK] = "Back" }
local HIT_PITCH = { [OUT] = 1, [BACK] = 1.25 }

local Kit: FxKitTypes.Kit = {}

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.kind == "Skim" then { spin = 0, trail = false } else nil
end

local function stringRider(info: FxKitTypes.ShellInfo): Part?
	local folder = FxDraw.Folder()
	if info.kind ~= "Skim" or not folder then
		return nil
	end
	local start = FxArena.SamplePosition(info.samples, 1)
	return SceneryParts.Part("YoYoString", Vector3.one * STRING_WIDTH, STRING_COLOR, CFrame.new(start), folder, {
		material = Enum.Material.Neon,
	})
end

-- Out and back it rolls on the ground with a glowing string running to the spot where it landed.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local radius = info.style.size * ROLL_RADIUS
	local anchorSample = if info.variant == BACK then info.samples[#info.samples] else info.samples[1]
	local anchor = FxArena.World(anchorSample[1], anchorSample[2], 0)
	local line = stringRider(info)
	local lastX: number? = nil
	local turned = 0
	local whirr = if info.kind == "Skim" then WHIRR_CUES[info.variant or OUT] else nil
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			turned += position.X - (lastX or position.X)
			lastX = position.X
			if whirr then
				FxSound.Cue(info.weaponId, whirr, position)
				whirr = nil
			end
			local roll = if info.kind == "Skim" then -turned / radius else elapsed * FLIGHT_SPIN
			if body then
				body:PivotTo(CFrame.new(position) * CFrame.Angles(0, 0, roll) * FACE_TURN)
			end
			if line then
				local length = (position - anchor).Magnitude
				line.Size = Vector3.new(STRING_WIDTH, STRING_WIDTH, math.max(length, STRING_WIDTH))
				line.CFrame = if length > 1e-3 then CFrame.lookAt((position + anchor) / 2, position) else CFrame.new(anchor)
			end
		end,
		Finish = function()
			if line then
				line:Destroy()
			end
		end,
	}
end

-- Contact hits only: no fireball, no scorch, just sparks in the colour of the leg it was on.
function Kit.Quiet(): boolean
	return true
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y = FxDraw.Number(data.x), FxDraw.Number(data.y)
	local fx = data.fx
	local colors = if type(fx) == "table" then SPARKS[fx.yoyo] else nil
	if not x or not y or not colors then
		return
	end
	local center = FxDraw.At(x, y)
	FxSound.Cue(data.weaponId, "Hit", center, HIT_PITCH[fx.yoyo])
	FxDraw.Spray(center, SPARK_COUNT, colors, SPARK_SPEED, true, SPARK_LIFE)
	local flash = FxBlasts.GlowBall(center, FLASH_SIZE * 0.4, colors[1], FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * FLASH_SIZE, Transparency = 1 })
	end
end

return Kit
