--!strict
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local VIOLET = Color3.fromRGB(170, 110, 230)
local IVORY = Color3.fromRGB(250, 240, 215)
local TIP = Color3.fromRGB(90, 70, 60)
local WHITE = Color3.new(1, 1, 1)
local NOSE_ATTRIBUTE = "NoseAngle"
local ROLL_SPEED = 1.2
local OPEN_SECONDS = 0.25
local SPARK_SIZE = 1.6
local SPARK_SECONDS = 0.2
local SPARK_SPEED = 14
-- The last stretch of flight the porcupine spends puffing up, and how much bigger it gets.
local PUFF_FROM = 0.65
local PUFF_GROW = 0.4
local SHIVER_SPEED = 55
local SHIVER_ANGLE = math.rad(9)
local STUCK_SIZE = Vector3.new(2.4, 0.22, 0.22)
local STUCK_SINK = 0.7
local TWANG_ANGLE = math.rad(28)
local TWANG_SECONDS = 0.7
local STUCK_SECONDS = 1.4
local STUCK_FADE = 0.35

local Kit: FxKitTypes.Kit = {}

-- Points along +X with NoseAngle 0, so each quill flies point-first.
local function quill(): Model
	local model = Instance.new("Model")
	model.Name = "Quill"
	SceneryParts.Part("Shaft", Vector3.new(2.4, 0.22, 0.22), IVORY, CFrame.new(), model)
	SceneryParts.Part("Tip", Vector3.new(0.5, 0.16, 0.16), TIP, CFrame.new(1.4, 0, 0), model)
	model:SetAttribute(NOSE_ATTRIBUTE, 0)
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Quill" then
		return { build = quill, trailColor = IVORY }
	end
	return { spin = ROLL_SPEED, trailColor = VIOLET }
end

local function spark(position: Vector3)
	local flash = FxBlasts.GlowBall(position, SPARK_SIZE * 0.4, WHITE, SPARK_SECONDS)
	if flash then
		FxArena.Tween(flash, SPARK_SECONDS, { Size = Vector3.one * SPARK_SIZE, Transparency = 1 })
	end
	FxDraw.Spray(position, 3, { WHITE, IVORY }, SPARK_SPEED, false, 0.5)
end

-- A spent quill stays stuck where it landed, point first, and twangs like a ruler flicked on a desk.
local function stick(position: Vector3, heading: Vector3)
	local angle = math.atan2(heading.Y, heading.X)
	local rest = CFrame.new(position + Vector3.new(0, 0, FxDraw.FrontZ))
		* CFrame.Angles(0, 0, angle)
		* CFrame.new(-STUCK_SIZE.X / 2 + STUCK_SINK, 0, 0)
	local flicked = rest * CFrame.Angles(0, 0, TWANG_ANGLE)
	local shaft = FxKitArt.Piece("StuckQuill", STUCK_SIZE, IVORY, flicked, STUCK_SECONDS)
	if not shaft then
		return
	end
	FxArena.Tween(shaft, TWANG_SECONDS, { CFrame = rest }, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out)
	FxSound.Cue("PorcuPop", "Twang", position, FxArena.rng:NextNumber(0.9, 1.15))
	FxArena.Tween(shaft, STUCK_FADE, { Transparency = 1 }, nil, nil, STUCK_SECONDS - STUCK_FADE)
end

local function quillRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local grounded = not FxKitArt.EndedInAir(info.samples)
	local last: Vector3? = nil
	local heading = Vector3.xAxis
	return {
		Step = function(_elapsed: number, position: Vector3)
			local previous = last
			if previous and (position - previous).Magnitude > 1e-3 then
				heading = (position - previous).Unit
			end
			last = position
		end,
		Finish = function(position: Vector3)
			spark(position)
			if grounded then
				stick(position, heading)
			end
		end,
	}
end

-- It puffs up and shivers as it comes down, so the pop reads before it happens.
local function bodyRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local flight = math.max(info.flight, 1e-3)
	local scale: number? = nil
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			if not body then
				return
			end
			scale = scale or body:GetScale()
			local puff = math.clamp((elapsed / flight - PUFF_FROM) / (1 - PUFF_FROM), 0, 1)
			if puff <= 0 then
				return
			end
			body:ScaleTo((scale :: number) * (1 + PUFF_GROW * puff * puff))
			local shiver = math.sin(elapsed * SHIVER_SPEED) * SHIVER_ANGLE * puff
			body:PivotTo(body:GetPivot() * CFrame.Angles(0, 0, shiver))
		end,
		Finish = function(position: Vector3)
			FxSound.Cue(info.weaponId, "Open", position)
			FxSound.Cue(info.weaponId, "Quills", position)
			local shell = FxBlasts.GlowBall(position, 1.5, VIOLET, OPEN_SECONDS)
			if shell then
				FxArena.Tween(shell, OPEN_SECONDS, { Size = Vector3.one * 5, Transparency = 1 })
			end
			FxKitArt.Puff(position, 6, VIOLET:Lerp(WHITE, 0.4), 0.8)
			FxDraw.Spray(position, 6, { VIOLET, IVORY }, SPARK_SPEED, false, 0.8)
		end,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Quill" then
		return quillRider(info)
	end
	return bodyRider(info)
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.quill == true
end

return Kit
