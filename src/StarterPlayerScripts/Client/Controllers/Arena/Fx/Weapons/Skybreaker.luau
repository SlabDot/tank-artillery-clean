--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local FxArena = require(script.Parent.Parent.FxArena)
local FxCamera = require(script.Parent.Parent.FxCamera)
local FxDraw = require(script.Parent.Parent.FxDraw)
local FxKitArt = require(script.Parent.Parent.FxKitArt)
local FxKitTypes = require(script.Parent.Parent.FxKitTypes)
local FxSound = require(script.Parent.Parent.FxSound)

local WEAPON_ID = "Skybreaker"
local SATELLITE_MODEL = "Skybreaker"
local DRONE_MODEL = "Skybreaker_Marker"
local CYAN = Color3.fromRGB(90, 190, 255)
local CORE = Color3.fromRGB(225, 245, 255)
local SPARKS = { CYAN, CORE }
local SATELLITE_STUDS = 26
-- The satellite hangs this far above where the strikes start falling.
local SATELLITE_ABOVE = 9
local ARRIVE_FROM = 70
local ARRIVE_SECONDS = 0.4
local UNFOLD_SECONDS = 0.25
local FOLDED = 0.15
local LEAVE_SECONDS = 0.5
local DRONE_STUDS = 3.5
local DRONE_HOVER = 2.5
local PING_EVERY = 0.45
local UPLINK_WIDTH = 0.25
local LOCK_WIDTH = 0.2
local RETICLE_FROM = 7
local BEAM_WIDTH = 3.2
local CORE_WIDTH = 1.2
-- The beam leaves the satellite this long before the strike lands, so it reaches the ground with the blast.
local BEAM_LEAD = 0.14
local BEAM_HOLD = 0.2
local BEAM_FADE = 0.25
local FLARE_SIZE = 3
local FRAME_WIDTH = 180
-- Rods of one wave start falling within this of each other, so only the first charges up.
local CHARGE_WAVE_GAP = 0.4
local CHARGE_PITCH_STEP = 0.12
local BEAM_PITCH_STEP = 0.05

local Kit: FxKitTypes.Kit = {}

local TUNE = WeaponConfig.Weapons.Skybreaker.tune

-- `beamTop` is the arena height of the satellite's emitter once it is in place.
type Satellite = { emitter: () -> Vector3, beamTop: number }

-- The satellite overhead for each shooter's strike, so its beams can fire from it.
local satellites: { [number]: Satellite } = {}
local lastCharge = -math.huge

local function strikeSeconds(): number
	local lastStart = TUNE.delay + (TUNE.waves - 1) * TUNE.waveGap + (TUNE.perWave - 1) * TUNE.dropGap
	return lastStart + FxKitArt.FallSeconds(TUNE.height)
end

local function neonParts(model: Model): { BasePart }
	local parts = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Material == Enum.Material.Neon then
			table.insert(parts, part)
		end
	end
	return parts
end

-- Stretches a part between two points.
local function span(part: BasePart, from: Vector3, to: Vector3, width: number)
	part.Size = Vector3.new(width, width, math.max((to - from).Magnitude, 0.1))
	part.CFrame = CFrame.lookAt((from + to) / 2, to)
end

local function panels(model: Model): { { part: BasePart, final: CFrame } }
	local pivot = model:GetPivot()
	local list = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Name:match("Wing") then
			local final = pivot:ToObjectSpace(part.CFrame)
			local p = final.Position
			part.CFrame = pivot * CFrame.new(p.X * FOLDED, p.Y, p.Z) * final.Rotation
			table.insert(list, { part = part, final = final })
		end
	end
	return list
end

-- Drops in from above with its panels folded, opens them and charges, then lifts away once the strikes land.
local function summon(userId: number, x: number, surface: number, level: number?, seconds: number)
	local model = FxKitArt.Prop(SATELLITE_MODEL, SATELLITE_STUDS, level, seconds + LEAVE_SECONDS)
	if not model then
		return
	end
	local rest = FxArena.World(x, surface + TUNE.height + SATELLITE_ABOVE, -1)
	model:PivotTo(CFrame.new(rest + Vector3.new(0, ARRIVE_FROM, 0)))
	local folded = panels(model)
	local emitterPart = model:FindFirstChild("DownNeon", true)
	local glowing: BasePart? = if emitterPart and emitterPart:IsA("BasePart") then emitterPart else nil
	local emitterDrop = if glowing then glowing.Position.Y - model:GetPivot().Position.Y else 0
	satellites[userId] = {
		emitter = function(): Vector3
			return if glowing then glowing.Position else model:GetPivot().Position
		end,
		beamTop = rest.Y - FxArena.origin.Y + emitterDrop,
	}
	FxSound.Cue(WEAPON_ID, "Arrive", rest)
	FxKitArt.Fly(model, ARRIVE_SECONDS, function(t: number): CFrame
		local eased = 1 - (1 - t) ^ 3
		return CFrame.new(rest + Vector3.new(0, ARRIVE_FROM * (1 - eased), 0))
	end)
	FxDraw.Later(ARRIVE_SECONDS, function()
		local pivot = model:GetPivot()
		for _, panel in folded do
			FxArena.Tween(panel.part, UNFOLD_SECONDS, { CFrame = pivot * panel.final }, Enum.EasingStyle.Back)
		end
		for _, part in neonParts(model) do
			FxArena.Tween(part, UNFOLD_SECONDS, { Color = CYAN })
		end
	end)
	FxDraw.Later(seconds, function()
		FxKitArt.Fly(model, LEAVE_SECONDS, function(t: number): CFrame
			return CFrame.new(rest + Vector3.new(0, ARRIVE_FROM * t * t, 0))
		end)
		FxKitArt.FadeModel(model, LEAVE_SECONDS)
		satellites[userId] = nil
	end)
end

-- The beacon hovers over its spot, pinging, with a faint uplink to the satellite once it is overhead.
local function deployDrone(userId: number, landing: Vector3, seconds: number)
	local hover = landing + Vector3.new(0, DRONE_HOVER, 0)
	local drone = FxKitArt.Prop(DRONE_MODEL, DRONE_STUDS, nil, seconds)
	if drone then
		drone:PivotTo(CFrame.new(hover))
		for _, part in neonParts(drone) do
			part.Color = CYAN
		end
		FxDraw.Later(seconds - BEAM_FADE, function()
			FxKitArt.FadeModel(drone, BEAM_FADE)
		end)
	end
	local arena = landing - FxArena.origin
	for index = 0, math.floor(seconds / PING_EVERY) do
		FxDraw.Later(index * PING_EVERY, function()
			FxDraw.Ring(arena.X, arena.Y, 0.5, 6, PING_EVERY, CYAN)
		end)
	end
	local linkAt = ARRIVE_SECONDS + UNFOLD_SECONDS
	FxDraw.Later(linkAt, function()
		local satellite = satellites[userId]
		local lasts = seconds - linkAt
		local uplink = FxKitArt.Piece("Uplink", Vector3.one, CYAN, CFrame.new(hover), lasts, {
			material = Enum.Material.Neon,
			transparency = 0.55,
		})
		if satellite and uplink then
			span(uplink, hover, satellite.emitter(), UPLINK_WIDTH)
			FxArena.Tween(uplink, BEAM_FADE, { Transparency = 1 }, nil, nil, math.max(0, FxArena.Real(lasts - BEAM_FADE)))
		end
	end)
end

local function markerRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	return {
		Finish = function(position: Vector3)
			local arena = position - FxArena.origin
			local surface = Terrain.HeightAt(FxArena.heights, arena.X)
			local seconds = strikeSeconds() + 0.3
			FxCamera.Frame(FxDraw.At(arena.X, surface + (TUNE.height + SATELLITE_ABOVE) / 2), FRAME_WIDTH, seconds)
			summon(info.userId, arena.X, surface, info.level, seconds)
			deployDrone(info.userId, position, seconds)
		end,
	}
end

local function flare(satellite: Satellite)
	local look = { material = Enum.Material.Neon, shape = Enum.PartType.Ball }
	local at = CFrame.new(satellite.emitter())
	local glow = FxKitArt.Piece("SkyFlare", Vector3.one * FLARE_SIZE, CORE, at, BEAM_LEAD + 0.3, look)
	if glow then
		FxArena.Tween(glow, 0.3, { Size = Vector3.one * FLARE_SIZE * 2.5, Transparency = 1, Color = CYAN })
	end
end

-- The beam slams down from the satellite's height to the ground, arriving as the strike lands, holds and thins out.
local function slam(x: number, ground: number, top: number)
	local length = top - ground
	local lead, hold = FxArena.Real(BEAM_LEAD), FxArena.Real(BEAM_HOLD)
	local lasts = lead + hold + BEAM_FADE
	local layers = {
		{ name = "SkyBeam", color = CYAN, width = BEAM_WIDTH, transparency = 0.15 },
		{ name = "SkyCore", color = CORE, width = CORE_WIDTH, transparency = 0 },
	}
	for _, layer in layers do
		local width = layer.width
		local look = { material = Enum.Material.Neon, transparency = layer.transparency }
		local start = CFrame.new(FxDraw.At(x, top))
		local part = FxKitArt.Piece(layer.name, Vector3.new(width, 0.1, width), layer.color, start, lasts, look)
		if part then
			local full = { Size = Vector3.new(width, length, width), CFrame = CFrame.new(FxDraw.At(x, (top + ground) / 2)) }
			FxArena.Tween(part, lead, full, Enum.EasingStyle.Linear)
			local gone = { Size = Vector3.new(0.05, length, 0.05), Transparency = 1 }
			FxArena.Tween(part, BEAM_FADE, gone, Enum.EasingStyle.Quad, Enum.EasingDirection.In, lead + hold)
		end
	end
end

-- Each strike: a thin lock-on line and a reticle closing on the spot while it falls, then the beam slams down.
local function strike(info: FxKitTypes.ShellInfo)
	local wave = info.variant or 1
	local last = info.samples[#info.samples]
	local x, ground = last[1], last[2]
	local satellite = satellites[info.userId]
	local top = if satellite then satellite.beamTop else ground + TUNE.height + SATELLITE_ABOVE
	local spot = FxDraw.At(x, ground)
	local now = os.clock()
	if now - lastCharge >= FxArena.Real(CHARGE_WAVE_GAP) then
		lastCharge = now
		FxSound.Cue(WEAPON_ID, "Charge", spot, 1 + (wave - 1) * CHARGE_PITCH_STEP)
	end
	local fire = math.max(0, info.flight - BEAM_LEAD)
	local lockSize = Vector3.new(LOCK_WIDTH, top - ground, LOCK_WIDTH)
	local lockAt = CFrame.new(FxDraw.At(x, (top + ground) / 2))
	local lockLook = { material = Enum.Material.Neon, transparency = 0.7 }
	local lock = FxKitArt.Piece("SkyLock", lockSize, CYAN, lockAt, FxArena.Real(fire), lockLook)
	if lock then
		FxArena.Tween(lock, FxArena.Real(fire), { Transparency = 0.25 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	FxDraw.Ring(x, ground, RETICLE_FROM, 1, fire, CYAN)
	FxDraw.Later(fire, function()
		FxSound.Cue(WEAPON_ID, "Beam", spot, 1 + FxArena.rng:NextNumber(-1, 1) * BEAM_PITCH_STEP)
		local overhead = satellites[info.userId]
		if overhead then
			flare(overhead)
		end
		slam(x, ground, top)
	end)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Marker" then
		return { spin = 0, trailColor = CYAN }
	end
	return if info.kind == "Drop" then { hidden = true } else nil
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind == "Marker" then
		return markerRider(info)
	end
	if info.kind == "Drop" then
		strike(info)
	end
	return nil
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxDraw.Ring(x, y, 0.5, radius * 1.8, 0.5, CYAN)
	FxDraw.Later(0.08, function()
		FxDraw.Ring(x, y, 0.5, radius * 1.2, 0.4, CORE)
	end)
	FxDraw.Later(0.16, function()
		FxDraw.Ring(x, y, 0.5, radius * 2.4, 0.6, CYAN)
	end)
	FxKitArt.Billow(center, center, Vector2.new(radius * 0.6, radius * 1.4), CORE, CYAN, 0.4)
	FxDraw.Spray(center, 12, SPARKS, 38, true, 0.6)
	FxCamera.Shake(0.8)
end

return Kit
