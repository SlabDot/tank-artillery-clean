--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local VIOLET = Color3.fromRGB(170, 110, 230)
local IVORY = Color3.fromRGB(250, 240, 215)
local TIP = Color3.fromRGB(90, 70, 60)
local WHITE = Color3.new(1, 1, 1)
local NOSE_ATTRIBUTE = "NoseAngle"
local ROLL_SPEED = 1.2
local OPEN_SECONDS = 0.3
local SPARK_SIZE = 1.6
local SPARK_SECONDS = 0.25
local SPARK_SPEED = 14

local Kit: FxKitTypes.Kit = {}

-- Points along +X with NoseAngle 0, so each quill flies point-first.
local function quill(): Model
	local model = Instance.new("Model")
	model.Name = "Quill"
	SceneryParts.Part("Shaft", Vector3.new(2.4, 0.22, 0.22), IVORY, CFrame.new(), model)
	SceneryParts.Part("Tip", Vector3.new(0.5, 0.16, 0.16), TIP, CFrame.new(1.4, 0, 0), model)
	model:SetAttribute(NOSE_ATTRIBUTE, 0)
	model.WorldPivot = CFrame.new()
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Quill" then
		return { build = quill, trailColor = IVORY }
	end
	return { spin = ROLL_SPEED, trailColor = VIOLET }
end

local function spark(position: Vector3)
	local flash = FxBlasts.GlowBall(position, SPARK_SIZE * 0.4, WHITE, SPARK_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, SPARK_SECONDS, { Size = Vector3.one * SPARK_SIZE, Transparency = 1 })
	end
	FxDraw.Spray(position, 4, { WHITE, IVORY }, SPARK_SPEED, true, SPARK_SECONDS * 2)
end

-- The body's end pops its shell open in violet; every quill's end, hit or spent, is a tiny white spark.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Quill" then
		return { Finish = spark }
	end
	return {
		Finish = function(position: Vector3)
			FxSound.Cue(info.weaponId, "Open", position)
			FxSound.Cue(info.weaponId, "Quills", position)
			local shell =FxBlasts.GlowBall(position, 1.5, VIOLET, OPEN_SECONDS + 0.1)
			if shell then
				FxArena.Tween(shell, OPEN_SECONDS, { Size = Vector3.one * 5, Transparency = 1 })
			end
			FxDraw.Spray(position, 6, { VIOLET, IVORY }, SPARK_SPEED, false, 0.8)
		end,
	}
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.quill == true
end

return Kit
