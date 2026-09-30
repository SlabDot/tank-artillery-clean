--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local FxArena = require(script.Parent.FxArena)
local FxBlasts = require(script.Parent.FxBlasts)
local FxLabels = require(script.Parent.FxLabels)
local SceneryParts = require(script.Parent.SceneryParts)

local VISUALS = WeaponConfig.Visuals
local WHITE = Color3.new(1, 1, 1)
local FRONT_Z = 2
local RING_THICKNESS = 8
local CHAIN_SEGMENTS = 6
local CHAIN_JITTER = 2.5
local CHAIN_WIDTH = 0.6
local CONE_PUFFS = 6

local FxWeapons = {}

local parent: Folder? = nil

local function number(value: any): number?
	return if type(value) == "number" and value == value then value else nil
end

local function ring(x: number, y: number, from: number, to: number, seconds: number, color: Color3)
	FxLabels.Ring(FxArena.World(x, y, FRONT_Z), {
		from = from * 2,
		to = to * 2,
		color = color,
		seconds = seconds,
		thickness = RING_THICKNESS,
		delay = 0,
	})
end

local function bolt(a: Vector3, b: Vector3, color: Color3)
	local container = parent
	if not container then
		return
	end
	local rng = FxArena.rng
	local previous = a
	for index = 1, CHAIN_SEGMENTS do
		local point = a:Lerp(b, index / CHAIN_SEGMENTS)
		if index < CHAIN_SEGMENTS then
			point += Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 0) * CHAIN_JITTER
		end
		local length = (point - previous).Magnitude
		local cframe = CFrame.lookAt((previous + point) / 2, point)
		local size = Vector3.new(CHAIN_WIDTH, CHAIN_WIDTH, length)
		local segment = SceneryParts.Part("Zap", size, color:Lerp(WHITE, 0.4), cframe, container, {
			material = Enum.Material.Neon,
		})
		FxArena.Tween(segment, VISUALS.ChainSeconds, { Transparency = 1 })
		task.delay(VISUALS.ChainSeconds + 0.1, segment.Destroy, segment)
		previous = point
	end
end

local function cone(fx: { [string]: any }, color: Color3)
	local x, y, angle = number(fx.x), number(fx.y), number(fx.angle)
	local range, half = number(fx.range), number(fx.half)
	if not x or not y or not angle or not range or not half then
		return
	end
	local radians = math.rad(angle)
	local spread = math.tan(math.rad(half))
	for index = 1, CONE_PUFFS do
		local along = range * index / CONE_PUFFS
		local position = FxArena.World(x + math.cos(radians) * along, y + math.sin(radians) * along, FRONT_Z)
		local diameter = math.max(1.5, along * spread * 2)
		FxBlasts.GlowBall(position, diameter, color:Lerp(WHITE, index / CONE_PUFFS * 0.5), VISUALS.ConeSeconds)
	end
end

function FxWeapons.Reset(folder: Folder?)
	parent = folder
end

-- Extra drawing for a weapon's special blast; the ordinary blast effect still plays for every blast.
function FxWeapons.Blast(data: { [string]: any }, style: FxArena.Style)
	local fx = data.fx
	if type(fx) ~= "table" then
		return
	end
	local x, y = number(data.x), number(data.y)
	local shape = fx.ring
	if type(shape) == "table" and x and y then
		local inner, outer = number(shape.inner), number(shape.outer)
		if inner and outer then
			ring(x, y, inner, outer, VISUALS.RingSeconds, style.color)
			ring(x, y, inner * 0.5, outer * 0.8, VISUALS.RingSeconds * 0.8, WHITE)
		end
	end
	local chain = fx.chain
	if type(chain) == "table" then
		local x1, y1, x2, y2 = number(chain[1]), number(chain[2]), number(chain[3]), number(chain[4])
		if x1 and y1 and x2 and y2 then
			bolt(FxArena.World(x1, y1 + 1.5, FRONT_Z), FxArena.World(x2, y2 + 1.5, FRONT_Z), style.color)
		end
	end
	if type(fx.cone) == "table" then
		cone(fx.cone, style.color)
	end
end

-- A resting Bubblegum Boom shows its pull as a ring closing in on it.
function FxWeapons.Launch(weaponId: any, samples: { { number } }, style: FxArena.Style)
	local weapon = if type(weaponId) == "string" then WeaponConfig.Weapons[weaponId] else nil
	local first, last = samples[1], samples[#samples]
	if not weapon or weapon.behavior ~= "Pull" or first[1] ~= last[1] or first[2] ~= last[2] then
		return
	end
	local radius = weapon.tune.pullRadius or weapon.radius
	ring(first[1], first[2], radius, 1, VISUALS.PullSeconds, style.color)
end

return FxWeapons
