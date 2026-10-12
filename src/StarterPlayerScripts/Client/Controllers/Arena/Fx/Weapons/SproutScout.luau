--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBits = require(script.Parent.Parent:WaitForChild("FxBits"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local GREEN = SceneryConfig.Fx.Special.GrowColor
local LEAF_COLORS = { GREEN, Color3.fromRGB(80, 170, 60), Color3.fromRGB(170, 230, 110) }
local ROOT_COLOR = Color3.fromRGB(120, 86, 50)
local FLECK_EVERY = 0.07
local FLECK_LIFE = 0.8
local PULSE_SPEED = 16
local PULSE_AMOUNT = 0.15
local GLOW_SIZE = 5
local ROOTS = 7
local ROOT_SECONDS = 0.9
local ROOT_WIDTH = 0.35

local Kit: FxKitTypes.Kit = {}

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return { spin = if info.resting then 0 else 1.5, trailColor = GREEN }
end

local function shedLeaves(): FxKitTypes.Rider
	local nextFleck = 0
	return {
		Step = function(elapsed: number, position: Vector3)
			if elapsed < nextFleck then
				return
			end
			nextFleck = elapsed + FLECK_EVERY
			local rng = FxArena.rng
			local size = rng:NextNumber(0.3, 0.55)
			FxBits.Spawn({
				position = position,
				velocity = Vector3.new(rng:NextNumber(-4, 4), rng:NextNumber(-1, 4), 0),
				size = Vector3.new(size, size * 0.25, size),
				color = FxArena.Pick(LEAF_COLORS),
				life = FLECK_LIFE,
				gravity = 8,
				neon = false,
				grounded = false,
			})
		end,
	}
end

local function plantPulse(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	local spot = info.samples[1]
	local where = FxDraw.At(spot[1], spot[2])
	FxSound.Cue(info.weaponId, "Plant", where)
	local glow = FxBlasts.GlowBall(where, GLOW_SIZE * 0.4, GREEN, info.flight + 0.1)
	local scale: number? = nil
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			local beat = 0.5 + 0.5 * math.sin(elapsed * PULSE_SPEED)
			if glow then
				glow.Size = Vector3.one * GLOW_SIZE * (0.4 + 0.6 * beat)
				glow.Transparency = 0.4 + 0.5 * (1 - beat)
			end
			if body then
				scale = scale or body:GetScale()
				body:ScaleTo((scale :: number) * (1 + PULSE_AMOUNT * beat))
			end
		end,
		Finish = function()
			if glow then
				glow.Transparency = 1
			end
		end,
	}
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	return if info.resting then plantPulse(info) else shedLeaves()
end

local function root(start: Vector3, angle: number, length: number)
	local rng = FxArena.rng
	local previous = start
	for segment = 1, 2 do
		local bend = angle + math.rad(rng:NextNumber(-20, 20))
		local point = previous + Vector3.new(math.cos(bend), math.sin(bend), 0) * length / 2
		local cframe = CFrame.lookAt((previous + point) / 2, point)
		local width = ROOT_WIDTH / segment
		local color = ROOT_COLOR:Lerp(GREEN, rng:NextNumber(0, 0.4))
		local part = FxDraw.Neon("Root", Vector3.new(width, width, 0.1), color, cframe, ROOT_SECONDS)
		if not part then
			return
		end
		part.Material = Enum.Material.SmoothPlastic
		FxArena.Tween(part, ROOT_SECONDS * 0.3, { Size = Vector3.new(width, width, length / 2) })
		FxArena.Tween(part, ROOT_SECONDS * 0.5, { Transparency = 1 }, nil, nil, ROOT_SECONDS * 0.5)
		previous = point
	end
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 or type(data.fx) ~= "table" or not data.fx.roots then
		return
	end
	local base = FxDraw.At(x, y)
	FxSound.Cue(data.weaponId, "Grow", base)
	local rng = FxArena.rng
	for index = 1, FxArena.Count(ROOTS) do
		local angle = math.rad(-180 + 180 * (index - 0.5) / ROOTS + rng:NextNumber(-8, 8))
		root(base, angle, radius * rng:NextNumber(0.5, 0.9))
	end
end

return Kit
