--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local CYAN = Color3.fromRGB(90, 225, 255)
local WATER = { CYAN, Color3.fromRGB(190, 245, 255), Color3.new(1, 1, 1) }
local WHITE = Color3.new(1, 1, 1)
local INK = Color3.fromRGB(30, 50, 70)
local FLIGHT_SCALE = 0.6
local HOVER_SCALE = 1.8
local GROW_SECONDS = 0.25
local BOB_SPEED = 4
local BOB_HEIGHT = 0.35
local RING_SIZE = Vector3.new(0.15, 8, 8)
local SPLASH_SPEED = 28
local POP_SECONDS = 0.6
local ARM_LEAD = 0.3
local ARM_GAP = 0.15

local HOVER = WeaponConfig.Weapons.BubbleTrouble.tune.hover

local Kit: FxKitTypes.Kit = {}

local function smilingBubble(): Model
	local model = Instance.new("Model")
	model.Name = "SmilingBubble"
	local glass = { material = Enum.Material.Glass, transparency = 0.45 }
	SceneryParts.Ball("Bubble", 4, CYAN, Vector3.zero, model, glass)
	SceneryParts.Ball("Shine", 0.7, WHITE, Vector3.new(-1, 1, 1.3), model, { material = Enum.Material.Neon })
	for _, side in { -1, 1 } do
		SceneryParts.Ball("Eye", 0.45, INK, Vector3.new(side * 0.6, 0.45, 1.8), model)
	end
	for index = 0, 4 do
		local theta = math.rad(210 + 30 * index)
		SceneryParts.Ball("Smile", 0.3, INK, Vector3.new(math.cos(theta) * 0.8, 0.1 + math.sin(theta) * 0.8, 1.8), model)
	end
	model.WorldPivot = CFrame.new()
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Bubble" then
		return { build = smilingBubble, scale = HOVER_SCALE, spin = 0, trail = false }
	end
	return { scale = FLIGHT_SCALE, trailColor = CYAN, spin = 1 }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local folder = FxDraw.Folder()
	if info.kind ~= "Bubble" or not folder then
		return nil
	end
	local spot = info.samples[1]
	local base = spot[2] - HOVER
	local ring = SceneryParts.Part(
		"BubbleRing",
		RING_SIZE * 0.3,
		CYAN,
		CFrame.new(FxArena.World(spot[1], base + 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		folder,
		{ material = Enum.Material.Neon, transparency = 0.35, shape = Enum.PartType.Cylinder }
	)
	FxArena.Tween(ring, GROW_SECONDS, { Size = RING_SIZE })
	local where = FxDraw.At(spot[1], spot[2])
	FxSound.Cue(info.weaponId, "Swell", where)
	local beeps = { GROW_SECONDS, math.max(GROW_SECONDS + ARM_GAP, info.flight - ARM_LEAD) }
	local beeped = 0
	local scale: number? = nil
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			local due = beeps[beeped + 1]
			if due and elapsed >= due and due < info.flight then
				beeped += 1
				FxSound.Cue(info.weaponId, "Arm", where, 1 + 0.2 * (beeped - 1))
			end
			if not body then
				return
			end
			scale = scale or body:GetScale()
			body:ScaleTo((scale :: number) * math.min(1, 0.25 + elapsed / GROW_SECONDS))
			body:PivotTo(body:GetPivot() + Vector3.new(0, math.sin(elapsed * BOB_SPEED) * BOB_HEIGHT, 0))
			ring.Transparency = 0.35 + 0.3 * (0.5 + 0.5 * math.sin(elapsed * BOB_SPEED * 2))
		end,
		Finish = function()
			ring:Destroy()
		end,
	}
end

function Kit.Quiet(data: FxKitTypes.BlastData): boolean
	return type(data.fx) == "table" and data.fx.bubble == true
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local position = FxDraw.At(x, y)
	local pop = FxBlasts.GlowBall(position, 4, CYAN, POP_SECONDS * 0.5)
	if pop then
		pop.Transparency = 0.4
		FxArena.Tween(pop, POP_SECONDS * 0.4, { Size = Vector3.one * radius * 0.8, Transparency = 1 })
	end
	FxDraw.Ring(x, y, 1, radius, POP_SECONDS, CYAN)
	FxDraw.Ring(x, y, 0.5, radius * 0.7, POP_SECONDS * 0.8, WHITE)
	FxDraw.Spray(position, 16, WATER, SPLASH_SPEED, false, 1)
end

return Kit
