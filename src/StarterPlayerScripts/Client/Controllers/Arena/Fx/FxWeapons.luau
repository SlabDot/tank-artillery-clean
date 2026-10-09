--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local FxArena = require(script.Parent.FxArena)
local FxBits = require(script.Parent.FxBits)
local FxBlasts = require(script.Parent.FxBlasts)
local FxFlame = require(script.Parent.FxFlame)
local FxLabels = require(script.Parent.FxLabels)
local SceneryParts = require(script.Parent.SceneryParts)

local VISUALS = WeaponConfig.Visuals
local SPECIAL = SceneryConfig.Fx.Special
local DEBRIS = SceneryConfig.Fx.Debris
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local FRONT_Z = 2
local RING_THICKNESS = 8
local CHAIN_SEGMENTS = 6
local CHAIN_JITTER = 2.5
local CHAIN_WIDTH = 0.6
local HULL_LIFT = 1.5
local SPARKLE_SPEED = 30
local GOO_SPEED = 26
local QUAD = Enum.EasingStyle.Quad
local IN = Enum.EasingDirection.In
local OUT = Enum.EasingDirection.Out

local FxWeapons = {}

local parent: Folder? = nil

local function number(value: any): number?
	return if type(value) == "number" and value == value then value else nil
end

local function behaviorOf(weaponId: any): WeaponConfig.Behavior?
	local weapon = if type(weaponId) == "string" then WeaponConfig.Weapons[weaponId] else nil
	return if weapon then weapon.behavior else nil
end

local function hullOf(userId: any): Vector3?
	local spot = if type(userId) == "number" then FxArena.tankSpots[userId] else nil
	return if spot then FxArena.World(spot.x, spot.y + HULL_LIFT, FRONT_Z) else nil
end

local function neonPart(name: string, size: Vector3, color: Color3, cframe: CFrame, seconds: number): Part?
	local container = parent
	if not container then
		return nil
	end
	local part = SceneryParts.Part(name, size, color, cframe, container, { material = Enum.Material.Neon })
	task.delay(seconds + 0.1, part.Destroy, part)
	return part
end

local function spray(position: Vector3, count: number, colors: { Color3 }, speed: number, neon: boolean, life: number)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(count) do
		local theta = math.rad(rng:NextNumber(10, 170))
		local direction = Vector3.new(math.cos(theta), math.sin(theta), rng:NextNumber(-0.2, 0.2))
		FxBits.Spawn({
			position = position,
			velocity = direction * speed * rng:NextNumber(0.5, 1),
			size = Vector3.one * rng:NextNumber(0.35, 0.8),
			color = FxArena.Pick(colors),
			life = life * rng:NextNumber(0.8, 1.2),
			gravity = DEBRIS.Gravity * 0.6,
			neon = neon,
			grounded = not neon,
		})
	end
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
		local segment = neonPart("Zap", size, color:Lerp(WHITE, 0.4), cframe, VISUALS.ChainSeconds)
		if not segment then
			return
		end
		FxArena.Tween(segment, VISUALS.ChainSeconds, { Transparency = 1 })
		previous = point
	end
end

local function spook(x: number, delay: number, color: Color3)
	task.delay(delay, function()
		if not FxArena.active then
			return
		end
		local base = FxArena.World(x, Terrain.HeightAt(FxArena.heights, x), FRONT_Z)
		local ghost = FxBlasts.GlowBall(base, 1, color:Lerp(WHITE, 0.4), SPECIAL.SpookSeconds + 0.1)
		if ghost then
			ghost.Transparency = 0.3
			local goal = {
				Position = base + Vector3.new(0, SPECIAL.SpookRise, 0),
				Size = Vector3.one * SPECIAL.SpookSize,
				Transparency = 1,
			}
			FxArena.Tween(ghost, SPECIAL.SpookSeconds, goal, QUAD, OUT)
		end
	end)
end

-- Side-on, the ring is spooks racing both ways along the ground from the hollow edge to the outer edge.
local function spookWave(x: number, inner: number, outer: number, color: Color3)
	local span = math.max(outer - inner, 1)
	for _, side in { -1, 1 } do
		for distance = inner, outer, SPECIAL.SpookSpacing do
			local spot = x + side * distance
			if spot >= 0 and spot <= Terrain.Width() then
				spook(spot, (distance - inner) / span * VISUALS.RingSeconds, color)
			end
		end
	end
end

local function pullIn(x: number, y: number, radius: number, color: Color3, seconds: number)
	ring(x, y, radius, 1, seconds, color)
	local center = FxArena.World(x, y, FRONT_Z)
	local size = Vector3.new(SPECIAL.PullStreakWidth, SPECIAL.PullStreakWidth, SPECIAL.PullStreakLength)
	local count = FxArena.Count(SPECIAL.PullStreaks)
	local spin = FxArena.rng:NextNumber(0, math.pi * 2)
	for index = 1, count do
		local theta = spin + math.pi * 2 * index / count
		local start = center + Vector3.new(math.cos(theta), math.sin(theta), 0) * radius
		local streak = neonPart("Pull", size, color:Lerp(WHITE, 0.3), CFrame.lookAt(start, center), seconds)
		if not streak then
			return
		end
		local goal = { CFrame = CFrame.lookAt(center, center * 2 - start), Transparency = 1 }
		FxArena.Tween(streak, seconds, goal, QUAD, IN)
	end
end

local function pierceFlash(x: number, y: number)
	local position = FxArena.World(x, y, FRONT_Z)
	local flash = FxBlasts.GlowBall(position, SPECIAL.PierceFlash * 0.4, WHITE, VISUALS.PierceSeconds + 0.1)
	if flash then
		FxArena.Tween(flash, VISUALS.PierceSeconds, { Size = Vector3.one * SPECIAL.PierceFlash, Transparency = 1 })
	end
	spray(position, SPECIAL.PierceSparkles, SPECIAL.PierceColors, SPARKLE_SPEED, true, VISUALS.LanceSeconds * 2)
end

local function lance(pierced: { any }, x: number, y: number, color: Color3)
	local points: { Vector3 } = {}
	for _, userId in pierced do
		local hull = hullOf(userId)
		if hull then
			table.insert(points, hull)
		end
	end
	if #points == 0 then
		return
	end
	table.insert(points, FxArena.World(x, y, FRONT_Z))
	for index = 1, #points - 1 do
		local a, b = points[index], points[index + 1]
		local length = (b - a).Magnitude
		local size = Vector3.new(SPECIAL.LanceWidth, SPECIAL.LanceWidth, length)
		local beam = if length > 1e-3
			then neonPart("Lance", size, color:Lerp(WHITE, 0.5), CFrame.lookAt((a + b) / 2, b), VISUALS.LanceSeconds)
			else nil
		if beam then
			local goal = { Size = Vector3.new(0.05, 0.05, length), Transparency = 1 }
			FxArena.Tween(beam, VISUALS.LanceSeconds, goal)
		end
	end
end

local function gooSplat(x: number, y: number, color: Color3)
	local position = FxArena.World(x, y, FRONT_Z)
	local blob = FxBlasts.GlowBall(position, SPECIAL.GooSplat * 0.3, color, VISUALS.GooSplatSeconds + 0.1)
	if blob then
		blob.Material = Enum.Material.Glass
		FxArena.Tween(blob, VISUALS.GooSplatSeconds, { Size = Vector3.one * SPECIAL.GooSplat * 2, Transparency = 1 })
	end
	local goo = { color, color:Lerp(WHITE, 0.3), color:Lerp(BLACK, 0.3) }
	spray(position, SPECIAL.GooDrops, goo, GOO_SPEED, false, DEBRIS.Life)
end

local function caughtTank(rest: Vector3): boolean
	for _, spot in FxArena.tankSpots do
		local hull = FxArena.World(spot.x, spot.y + HULL_LIFT, FRONT_Z)
		if spot.alive and (hull - rest).Magnitude <= SPECIAL.GooReach then
			return true
		end
	end
	return false
end

local function gooStuck(samples: { { number } }, color: Color3)
	local container = parent
	local first = samples[1]
	local rest = FxArena.World(first[1], first[2], FRONT_Z)
	if not container or not caughtTank(rest) then
		return
	end
	local full = Vector3.new(SPECIAL.GooSplat, SPECIAL.GooSplat * 0.55, SPECIAL.GooSplat)
	local splat = SceneryParts.Blob("Goo", full * 0.2, color, CFrame.new(rest), container, {
		material = Enum.Material.Glass,
		transparency = 0.15,
	})
	FxArena.Tween(splat, VISUALS.GooSplatSeconds, { Size = full }, Enum.EasingStyle.Back, OUT)
	task.delay(Ballistics.Duration(samples), splat.Destroy, splat)
end

function FxWeapons.Reset(folder: Folder?)
	parent = folder
	FxFlame.Reset(folder)
end

-- Extra drawing for a weapon's special blast; the ordinary blast effect still plays for every blast.
function FxWeapons.Blast(data: { [string]: any }, style: FxArena.Style)
	local x, y = number(data.x), number(data.y)
	-- A dart passing through a tank is a Single blast that carries no hint of its own.
	if x and y and data.shape == "Single" and behaviorOf(data.weaponId) == "Pierce" then
		pierceFlash(x, y)
	end
	local fx = data.fx
	if type(fx) ~= "table" then
		return
	end
	local shape = fx.ring
	if type(shape) == "table" and x and y then
		local inner, outer = number(shape.inner), number(shape.outer)
		if inner and outer then
			ring(x, y, inner, outer, VISUALS.RingSeconds, style.color)
			ring(x, y, inner * 0.5, outer * 0.8, VISUALS.RingSeconds * 0.8, WHITE)
			spookWave(x, inner, outer, style.color)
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
		FxFlame.Sneeze(fx.cone, data.weaponId)
	end
	if x and y and number(fx.stuck) then
		gooSplat(x, y, style.color)
	end
	if x and y and type(fx.pierce) == "table" then
		lance(fx.pierce, x, y, style.color)
	end
	local pull = fx.pull
	if type(pull) == "table" and y then
		local pullX, radius = number(pull.x), number(pull.radius)
		if pullX and radius then
			pullIn(pullX, y, radius, style.color, VISUALS.SnapSeconds)
		end
	end
end

-- Resting shots: a Bubblegum Boom shows its pull closing in, a Goo Boo shows the goo on the tank it caught,
-- a Dragon Sneeze winds up at the barrel.
function FxWeapons.Launch(weaponId: any, samples: { { number } }, style: FxArena.Style)
	local weapon = if type(weaponId) == "string" then WeaponConfig.Weapons[weaponId] else nil
	local first, last = samples[1], samples[#samples]
	if not weapon or first[1] ~= last[1] or first[2] ~= last[2] then
		return
	end
	if weapon.behavior == "Pull" then
		pullIn(first[1], first[2], weapon.tune.pullRadius or weapon.radius, style.color, VISUALS.PullSeconds)
	elseif weapon.behavior == "Sticky" then
		gooStuck(samples, style.color)
	elseif weapon.behavior == "Cone" then
		FxFlame.Inhale(first[1], first[2], Ballistics.Duration(samples), style.color)
	end
end

return FxWeapons
