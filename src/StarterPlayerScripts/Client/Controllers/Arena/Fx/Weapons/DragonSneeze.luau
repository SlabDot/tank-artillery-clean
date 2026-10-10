--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local FxArena = require(script.Parent.Parent.FxArena)
local FxDraw = require(script.Parent.Parent.FxDraw)
local FxFlame = require(script.Parent.Parent.FxFlame)
local FxKitTypes = require(script.Parent.Parent.FxKitTypes)
local FxSound = require(script.Parent.Parent.FxSound)

local FLAME = SceneryConfig.Fx.Flame
local NOSE_ATTRIBUTE = "NoseAngle"
local HEAD_SCALE = 0.55
local CHEEK_PUFF = 0.3
local RECOIL = 1.5
local WEAPON_ID = "DragonSneeze"

local Kit: FxKitTypes.Kit = {}

-- Aimed left, the head is mirrored instead of rolled past vertical, so it never hangs upside down.
local function facing(position: Vector3, angle: number, nose: number): CFrame
	if math.cos(math.rad(angle)) < 0 then
		return CFrame.new(position) * CFrame.Angles(0, math.pi, 0) * CFrame.Angles(0, 0, math.rad(180 - angle) - nose)
	end
	return CFrame.new(position) * CFrame.Angles(0, 0, math.rad(angle) - nose)
end

local function noseOf(body: Model): number
	local nose = body:GetAttribute(NOSE_ATTRIBUTE)
	return if type(nose) == "number" then math.rad(nose) else 0
end

-- The head snaps back to size as it sneezes, jerks back from the blast and fades while the cloud spreads.
local function sneezeHead(head: Model, scale: number, angle: number)
	local container = FxDraw.Folder()
	if not container then
		return
	end
	local copy = head:Clone()
	copy.Parent = container
	copy:ScaleTo(scale)
	local back = -Vector3.new(math.cos(math.rad(angle)), math.sin(math.rad(angle)), 0) * RECOIL
	copy:PivotTo(copy:GetPivot() + back)
	for _, part in copy:GetDescendants() do
		if part:IsA("BasePart") then
			FxArena.Tween(part, FLAME.Seconds, { Transparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end
	end
	task.delay(FLAME.Seconds + 0.1, copy.Destroy, copy)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Cone" then
		return nil
	end
	return { scale = HEAD_SCALE, spin = 0 }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Cone" then
		return nil
	end
	local first = info.samples[1]
	FxFlame.Inhale(first[1], first[2], info.flight, info.style.color)
	FxSound.Cue(WEAPON_ID, "Inhale", FxDraw.At(first[1], first[2]))
	local angle = info.variant or 0
	local head: Model? = nil
	local scale = 1
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if not body then
				return
			end
			if head ~= body then
				head, scale = body, body:GetScale()
			end
			local progress = math.clamp(elapsed / math.max(info.flight, 1e-3), 0, 1)
			body:ScaleTo(scale * (1 + CHEEK_PUFF * progress * progress))
			body:PivotTo(facing(position, angle, noseOf(body)))
		end,
		Finish = function(position: Vector3)
			FxSound.Cue(WEAPON_ID, "Sneeze", position)
			if head then
				sneezeHead(head, scale, angle)
			end
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	if type(fx) == "table" and type(fx.cone) == "table" then
		FxFlame.Sneeze(fx.cone, data.weaponId)
	end
end

function Kit.Quiet(): boolean
	return true
end

return Kit
