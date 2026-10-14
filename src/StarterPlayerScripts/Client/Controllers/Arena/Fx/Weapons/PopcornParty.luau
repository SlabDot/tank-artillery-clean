--!strict
local RunService = game:GetService("RunService")

local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local FxKitArt = require("../FxKitArt")
local FxSound = require("../FxSound")

local POPCORN = { Color3.fromRGB(255, 252, 240), Color3.fromRGB(255, 246, 220), Color3.fromRGB(255, 255, 250) }
local HULLS = { Color3.fromRGB(240, 190, 70), Color3.fromRGB(214, 150, 50) }
local GOLD = Color3.fromRGB(255, 205, 80)
local PUFFS = 6
local PUFF_SECONDS = 0.8
local POP_PITCH_STEP = 0.06
local LAUNCH_SQUASH_SECONDS = 0.2
local LAUNCH_SQUASH = 0.35
local HEAT_FROM = 0.45
local HEAT_SHAKE = 0.3
local HEAT_TILT = 0.4
local HEAT_SWELL = 0.25
local HOPPERS = 2
local HOP_SECONDS = 0.45
local BOUNCE_SECONDS = 0.25
local HOPPER_REST = 0.5
local STRAY_DELAY = 0.45
local STRAY_PITCH = 1.6

local Kit: FxKitTypes.Kit = {}

function Kit.Look(): FxKitTypes.Look?
	return { tint = GOLD }
end

local function animate(seconds: number, step: (t: number) -> boolean)
	local start = os.clock()
	local real = math.max(FxArena.Real(seconds), 1e-3)
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function()
		local t = math.min((os.clock() - start) / real, 1)
		if not step(t) or t >= 1 then
			(connection :: RBXScriptConnection):Disconnect()
		end
	end)
end

local function groundY(worldX: number): number
	return FxArena.origin.Y + Terrain.HeightAt(FxArena.heights, worldX - FxArena.origin.X)
end

-- Each kernel pops out of the barrel with a squash, then heats up on the way down: it shivers harder and swells,
-- itching to pop. The shot's own fire sound covers the first kernel; each later one gets its own little launch.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local launched = type(info.variant) ~= "number" or info.variant <= 1
	local scale: number? = nil
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			if not launched then
				launched = true
				FxSound.Cue(info.weaponId, "Launch", position)
			end
			if not body then
				return
			end
			scale = scale or body:GetScale()
			local progress = math.clamp(elapsed / math.max(info.flight, 1e-3), 0, 1)
			local heat = math.max(0, (progress - HEAT_FROM) / (1 - HEAT_FROM))
			local squash = 0
			if elapsed < LAUNCH_SQUASH_SECONDS then
				local t = elapsed / LAUNCH_SQUASH_SECONDS
				squash = math.sin(t * math.pi * 2) * (1 - t) * LAUNCH_SQUASH
			end
			body:ScaleTo((scale :: number) * (1 + squash + HEAT_SWELL * heat * heat))
			if heat > 0 then
				local rng = FxArena.rng
				local shake = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), 0) * HEAT_SHAKE * heat
				local tilt = CFrame.Angles(0, 0, rng:NextNumber(-1, 1) * HEAT_TILT * heat)
				body:PivotTo(body:GetPivot() * tilt + ArenaScale.Vector(shake))
			end
		end,
	}
end

local function blob(name: string, size: Vector3, cframe: CFrame, seconds: number): Part?
	local piece = FxKitArt.Piece(name, size, FxArena.Pick(POPCORN), cframe, seconds)
	if piece then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = piece
	end
	return piece
end

-- An oversized popped kernel: a lumpy cluster of white puffs that jumps up out of the hole it chips.
local function bigPop(ground: Vector3, center: Vector3, radius: number)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(PUFFS) do
		local offset = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.6, 1), 0) * radius * 0.6
		local full = Vector3.new(1, rng:NextNumber(0.8, 1.1), 1) * radius * rng:NextNumber(0.8, 1.1)
		local puff = blob("Popcorn", full * 0.15, CFrame.new(ground + offset * Vector3.new(1, 0, 1)), PUFF_SECONDS)
		if puff then
			local goal = { Size = full, Position = center + offset }
			FxArena.Tween(puff, PUFF_SECONDS * 0.3, goal, Enum.EasingStyle.Back)
			FxArena.Tween(puff, PUFF_SECONDS * 0.5, { Transparency = 1, Size = full * 0.7 }, nil, nil, PUFF_SECONDS * 0.5)
		end
	end
end

local function hop(part: BasePart, from: Vector3, toX: number, height: number, seconds: number, done: () -> ())
	local landY = groundY(toX) + ArenaScale.Unstuds(part.Size.Y) * 0.4
	animate(seconds, function(t: number): boolean
		if not part.Parent then
			return false
		end
		local x = from.X + (toX - from.X) * t
		local y = from.Y + (landY - from.Y) * t + height * 4 * t * (1 - t)
		part.CFrame = ArenaScale.OutFrame(CFrame.new(x, y, from.Z) * CFrame.Angles(0, 0, (from.X - x) * 0.8))
		if t >= 1 then
			done()
		end
		return true
	end)
end

-- The after-beat: a couple of popped kernels hop out of the pile, bounce once and sit there.
local function hoppers(center: Vector3, radius: number)
	local rng = FxArena.rng
	local seconds = FxArena.Real(HOP_SECONDS + BOUNCE_SECONDS) + HOPPER_REST + 0.4
	for index = 1, FxArena.Count(HOPPERS) do
		local size = Vector3.new(1, 0.85, 0.9) * math.max(radius * 0.22, 0.9)
		local kernel = blob("Hopper", size, CFrame.new(center), seconds)
		if kernel then
			local side = if index % 2 == 0 then -1 else 1
			local first = center.X + side * radius * rng:NextNumber(0.8, 1.2)
			hop(kernel, center, first, radius * rng:NextNumber(0.5, 0.8), HOP_SECONDS, function()
				local landed = ArenaScale.In(kernel.Position)
				hop(kernel, landed, first + side * radius * 0.3, radius * 0.2, BOUNCE_SECONDS, function()
					FxArena.Tween(kernel, 0.35, { Transparency = 1 }, nil, nil, HOPPER_REST)
				end)
			end)
		end
	end
end

-- The last kernel always has a straggler that pops a beat late, like the one at the bottom of the bag.
local function straggler(weaponId: any, center: Vector3, radius: number)
	FxDraw.Later(STRAY_DELAY, function()
		local spot = center + Vector3.new(FxArena.rng:NextNumber(-0.6, 0.6) * radius, 0, 0)
		local ground = Vector3.new(spot.X, groundY(spot.X), spot.Z)
		bigPop(ground, ground + Vector3.new(0, radius * 0.3, 0), radius * 0.45)
		FxSound.Cue(weaponId, "Pop", ground, STRAY_PITCH)
	end)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local ground = FxDraw.At(x, y)
	local center = FxDraw.At(x, y + radius * 0.5)
	local index = if type(data.index) == "number" then data.index else 1
	FxSound.Cue(data.weaponId, "Pop", center, 1 + (index - 1) * POP_PITCH_STEP)
	bigPop(ground, center, radius)
	FxDraw.Spray(center, 6, HULLS, radius * 2.5, false, 1)
	hoppers(center, radius)
	if data.final == true then
		straggler(data.weaponId, ground, radius)
	end
end

return Kit
