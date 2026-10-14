--!strict
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxCamera = require("../FxCamera")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local FxVfx = require("../FxVfx")

local WEAPON_ID = "Skybreaker"
local SATELLITE_MODEL = "Skybreaker"
local DRONE_MODEL = "Skybreaker_Marker"
local CYAN = Color3.fromRGB(90, 190, 255)
local CORE = Color3.fromRGB(225, 245, 255)
local SPARKS = { CYAN, CORE }
local SATELLITE_STUDS = 96
-- The satellite hangs this far above where the strike starts falling, high in the sky.
local SATELLITE_ABOVE = 55
local ARRIVE_FROM = 70
local ARRIVE_SECONDS = 0.4
local UNFOLD_SECONDS = 0.25
local FOLDED = 0.15
local LEAVE_SECONDS = 0.5
local DRONE_STUDS = 3.5
local DRONE_HOVER = 2.5
local PING_EVERY = 0.45
local UPLINK_WIDTH = 0.25
local RETICLE_FROM = 7
local BEAM_WIDTH = 5
local CORE_WIDTH = 2
local FLICKER = 0.18
local FLICKER_SPEED = 40
-- The laser leaves the satellite this long before the strike lands, so it reaches the ground with the blast.
local BEAM_LEAD = 0.14
local SPARK_EVERY = 0.06
local HOTSPOT_SIZE = 4
-- After the strike lands the laser keeps burning the spot this long, then thins out over BEAM_FADE.
local BEAM_HOLD = 2.5
local BEAM_FADE = 0.5
local SINK_SECONDS = 0.4
local FLARE_SIZE = 4
local FRAME_WIDTH = 320
-- The laser's tip glides between strike spots at this speed (studs per second of shot time), so the strikes read as
-- one continuous ray sweeping the ground rather than separate shots; the authored beam is drawn this much thicker.
local SWEEP_SPEED = 80
local BEAM_STRENGTH = 2.6
-- While the satellite charges, rings close in on the marked area from this wide, one every CHARGE_EVERY seconds.
local CHARGE_FROM = 26
local CHARGE_EVERY = 0.3
local CHARGE_RING_SECONDS = 0.45
-- The authored laser (Assets/WeaponFx/SkybreakerBeam): Origin sits on the satellite, End on the ground and the
-- AreaBeam column, built lying along its X axis, is stretched between them.
local BEAM_FX = "SkybreakerBeam"
-- The laser hums for as long as it is on: an existing SFXController sound looped low, faded out when the beam ends.
local LASER_HUM = "Energy_Surge"
local LASER_HUM_PITCH = 0.6
local LASER_HUM_VOLUME = 0.8
local LASER_HUM_FADE = 0.3

local Kit: FxKitTypes.Kit = {}

local TUNE = WeaponConfig.Weapons.Skybreaker.tune

-- `target` is the marked spot on the ground the laser fires at.
type Satellite = { emitter: () -> Vector3, target: Vector3 }

-- The satellite overhead for each shooter's strike, so its beams can fire from it.
local satellites: { [number]: Satellite } = {}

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
	part.Size = ArenaScale.Vector(Vector3.new(width, width, math.max((to - from).Magnitude, 0.1)))
	part.CFrame = ArenaScale.OutFrame(CFrame.lookAt((from + to) / 2, to))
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
	model:PivotTo(CFrame.new(ArenaScale.Out(rest + Vector3.new(0, ARRIVE_FROM, 0))))
	local folded = panels(model)
	local emitterPart = model:FindFirstChild("DownNeon", true)
	local glowing: BasePart? = if emitterPart and emitterPart:IsA("BasePart") then emitterPart else nil
	satellites[userId] = {
		emitter = function(): Vector3
			return ArenaScale.In(if glowing then glowing.Position else model:GetPivot().Position)
		end,
		target = FxArena.World(x, surface, rest.Z - FxArena.origin.Z),
	}
	FxSound.Cue(WEAPON_ID, "Arrive", rest)
	FxKitArt.Fly(model, ARRIVE_SECONDS, function(t: number): CFrame
		local eased = 1 - (1 - t) ^ 3
		return CFrame.new(rest + Vector3.new(0, ARRIVE_FROM * (1 - eased), 0))
	end)
	FxDraw.Later(ARRIVE_SECONDS, function()
		local pivot = model:GetPivot()
		for _, panel in folded do
			local unfolded = ArenaScale.InFrame(pivot * panel.final)
			FxArena.Tween(panel.part, UNFOLD_SECONDS, { CFrame = unfolded }, Enum.EasingStyle.Back)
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
		drone:PivotTo(CFrame.new(ArenaScale.Out(hover)))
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
			FxSound.Cue(WEAPON_ID, "Ping", landing)
			FxDraw.Ring(arena.X, arena.Y, 0.5, 6, PING_EVERY, CYAN)
		end)
	end
	local linkAt = ARRIVE_SECONDS + UNFOLD_SECONDS
	FxDraw.Later(linkAt, function()
		local satellite = satellites[userId]
		local lasts = seconds - linkAt
		local uplink = FxKitArt.Piece("Uplink", Vector3.one, CYAN, CFrame.new(hover), lasts, {
			material = Enum.Material.SmoothPlastic,
			transparency = 0.55,
		})
		if satellite and uplink then
			span(uplink, hover, satellite.emitter(), UPLINK_WIDTH)
			FxArena.Tween(uplink, BEAM_FADE, { Transparency = 1 }, nil, nil, math.max(0, FxArena.Real(lasts - BEAM_FADE)))
		end
	end)
end

-- Rings tighten over the strike zone from the moment the panels open until the first beam lands.
local function chargeUp(x: number, surface: number)
	local from = ARRIVE_SECONDS + UNFOLD_SECONDS
	local untilAt = TUNE.delay + FxKitArt.FallSeconds(TUNE.height) - CHARGE_RING_SECONDS
	local wide = CHARGE_FROM + TUNE.spacing * (TUNE.perWave - 1) / 2
	local count = math.max(0, math.floor((untilAt - from) / CHARGE_EVERY))
	for index = 0, count do
		FxDraw.Later(from + index * CHARGE_EVERY, function()
			FxDraw.Ring(x, surface, wide, 1, CHARGE_RING_SECONDS, if index % 2 == 0 then CYAN else CORE)
		end)
	end
end

local function markerRider(info: FxKitTypes.ShellInfo): FxKitTypes.Rider
	return {
		Finish = function(position: Vector3)
			local arena = position - FxArena.origin
			local surface = Terrain.HeightAt(FxArena.heights, arena.X)
			local seconds = strikeSeconds() + BEAM_HOLD + BEAM_FADE + 0.3
			FxCamera.Frame(FxDraw.At(arena.X, surface + (TUNE.height + SATELLITE_ABOVE) / 2), FRAME_WIDTH, seconds)
			summon(info.userId, arena.X, surface, info.level, seconds)
			chargeUp(arena.X, surface)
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

-- One shooter's laser: on from the first strike landing to the last, in shot time, aimed at each strike in turn.
type Hit = { at: number, spot: Vector3 }
type Firing = { first: number, last: number, hits: { Hit }, tip: Vector3?, tipAt: number? }

local firings: { [number]: Firing } = {}

-- Where the laser points at `now`: the next strike to land, so the beam sweeps across them one by one; the marked
-- spot before the first.
local function aimOf(satellite: Satellite, firing: Firing, now: number): Vector3
	for _, hit in firing.hits do
		if hit.at >= now - BEAM_HOLD then
			return hit.spot
		end
	end
	local final = firing.hits[#firing.hits]
	return if final then final.spot else satellite.target
end

-- Moves the laser's tip toward `aim` at SWEEP_SPEED instead of jumping, so it sweeps from one strike to the next.
local function sweep(firing: Firing, aim: Vector3, now: number): Vector3
	local tip, last = firing.tip, firing.tipAt
	firing.tipAt = now
	if not tip or not last then
		firing.tip = aim
		return aim
	end
	local gap = aim - tip
	local step = SWEEP_SPEED * math.max(0, now - last)
	local moved = if gap.Magnitude <= step then aim else tip + gap.Unit * step
	firing.tip = moved
	return moved
end

-- Once the strike lands the beam bores down the shaft it digs (the weapon's `shaftDepth` tune), over SINK_SECONDS.
local function sinkOf(firing: Firing, now: number): number
	if now < firing.first then
		return 0
	end
	return (TUNE.shaftDepth or 0) * math.min(1, (now - firing.first) / SINK_SECONDS)
end

local function placeAt(part: Instance?, at: Vector3)
	if part and part:IsA("BasePart") then
		part.CFrame = CFrame.new(ArenaScale.Out(at)) * part.CFrame.Rotation
	end
end

local function startHum(): Sound?
	local sfx = Loader.SFXController
	local hum = if sfx then sfx:PlayLoop(LASER_HUM) else nil
	if hum then
		hum.PlaybackSpeed = LASER_HUM_PITCH
		hum.Volume *= LASER_HUM_VOLUME
	end
	return hum
end

local function stopHum(hum: Sound?)
	if not hum then
		return
	end
	TweenService:Create(hum, TweenInfo.new(LASER_HUM_FADE), { Volume = 0 }):Play()
	task.delay(LASER_HUM_FADE, hum.Destroy, hum)
end

-- The authored laser, reaching down from the satellite as the strike lands, burning the spot for BEAM_HOLD with
-- sparks, then thinning out.
local function holdLaser(userId: number, satellite: Satellite, firing: Firing, finished: () -> ()): boolean
	local folder = FxDraw.Folder()
	local laser = FxVfx.Hold(BEAM_FX, CFrame.new(satellite.emitter()))
	if not folder or not laser then
		return false
	end
	local origin, finish, column = laser:FindFirstChild("Origin"), laser:FindFirstChild("End"), laser:FindFirstChild("AreaBeam")
	local thickness = if column and column:IsA("BasePart") then Vector2.new(column.Size.Y, column.Size.Z) else Vector2.zero
	local beams: { { beam: Beam, width0: number, width1: number } } = {}
	for _, part in laser:GetDescendants() do
		if part:IsA("Beam") then
			table.insert(beams, { beam = part, width0 = part.Width0 * BEAM_STRENGTH, width1 = part.Width1 * BEAM_STRENGTH })
		end
	end
	local nextSpark = 0
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function()
		local now = FxArena.Clock()
		local endAt = firing.last + BEAM_HOLD
		if not FxArena.active or FxDraw.Folder() ~= folder or now > endAt + BEAM_FADE then
			(connection :: RBXScriptConnection):Disconnect()
			finished()
			FxVfx.Release(laser)
			if firings[userId] == firing then
				firings[userId] = nil
			end
			return
		end
		local from, to = satellite.emitter(), sweep(firing, aimOf(satellite, firing, now), now)
		to -= Vector3.new(0, sinkOf(firing, now), 0)
		local tip = from:Lerp(to, math.clamp((now - (firing.first - BEAM_LEAD)) / BEAM_LEAD, 0, 1))
		local pulse = (1 + math.sin(now * FLICKER_SPEED) * FLICKER) * (1 - math.clamp((now - endAt) / BEAM_FADE, 0, 1))
		for _, entry in beams do
			entry.beam.Width0 = entry.width0 * pulse
			entry.beam.Width1 = entry.width1 * pulse
		end
		placeAt(origin, from)
		placeAt(finish, tip)
		if now >= firing.first and now <= endAt and now >= nextSpark then
			nextSpark = now + SPARK_EVERY
			FxDraw.Spray(to, 3, SPARKS, 32, true, 0.4)
		end
		if column and column:IsA("BasePart") then
			local length = ArenaScale.Studs(math.max((tip - from).Magnitude, 0.1))
			column.Size = Vector3.new(length, thickness.X * BEAM_STRENGTH * pulse, thickness.Y * BEAM_STRENGTH * pulse)
			column.CFrame = ArenaScale.OutFrame(CFrame.lookAt((from + tip) / 2, tip) * CFrame.Angles(0, math.pi / 2, 0))
		end
	end)
	return true
end

-- The laser: straight out of the satellite's emitter onto the marked spot, flickering, until the last strike lands.
-- Drawn in code only when effects are turned down and the authored one is not shown.
local function fireLaser(userId: number, satellite: Satellite, firing: Firing)
	local hum = startHum()
	local function finished()
		stopHum(hum)
	end
	if holdLaser(userId, satellite, firing, finished) then
		return
	end
	local folder = FxDraw.Folder()
	local beam = FxKitArt.Piece("SkyLaser", Vector3.one, CYAN, CFrame.new(), 30, {
		material = Enum.Material.Neon,
		transparency = 0.2,
	})
	local core = FxKitArt.Piece("SkyLaserCore", Vector3.one, CORE, CFrame.new(), 30, { material = Enum.Material.Neon })
	local hotspot = FxKitArt.Piece("SkyHotspot", Vector3.one * HOTSPOT_SIZE, CORE, CFrame.new(satellite.target), 30, {
		material = Enum.Material.Neon,
		shape = Enum.PartType.Ball,
		transparency = 1,
	})
	if not folder or not beam or not core or not hotspot then
		finished()
		return
	end
	local nextSpark = 0
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function()
		local now = FxArena.Clock()
		local endAt = firing.last + BEAM_HOLD
		if not FxArena.active or FxDraw.Folder() ~= folder or now > endAt + BEAM_FADE then
			(connection :: RBXScriptConnection):Disconnect()
			finished()
			beam:Destroy()
			core:Destroy()
			hotspot:Destroy()
			if firings[userId] == firing then
				firings[userId] = nil
			end
			return
		end
		local from, to = satellite.emitter(), sweep(firing, aimOf(satellite, firing, now), now)
		to -= Vector3.new(0, sinkOf(firing, now), 0)
		local reach = math.clamp((now - (firing.first - BEAM_LEAD)) / BEAM_LEAD, 0, 1)
		local fade = math.clamp((now - endAt) / BEAM_FADE, 0, 1)
		local flicker = 1 + math.sin(now * FLICKER_SPEED) * FLICKER
		local width = flicker * (1 - fade * 0.9)
		local tip = from:Lerp(to, reach)
		span(beam, from, tip, BEAM_WIDTH * width)
		span(core, from, tip, CORE_WIDTH * width)
		beam.Transparency = 0.2 + 0.8 * fade
		core.Transparency = fade
		if reach < 1 then
			return
		end
		hotspot.Position = ArenaScale.Out(to)
		hotspot.Size = ArenaScale.Vector(Vector3.one * HOTSPOT_SIZE * width)
		hotspot.Transparency = 0.2 + 0.8 * fade
		if now >= nextSpark and fade == 0 then
			nextSpark = now + SPARK_EVERY
			FxDraw.Spray(to, 3, SPARKS, 32, true, 0.4)
		end
	end)
end

-- Every strike tells the laser how long to stay on, with a reticle closing on its spot; the first one fires it.
local function strike(info: FxKitTypes.ShellInfo)
	local last = info.samples[#info.samples]
	local lands = FxArena.Clock() + info.flight
	local hit: Hit = { at = lands, spot = FxDraw.At(last[1], last[2]) }
	FxDraw.Ring(last[1], last[2], RETICLE_FROM, 1, math.max(0, info.flight - BEAM_LEAD), CYAN)
	-- Each strike is a shot out of the satellite: a flash on its emitter as the beam reaches the spot.
	FxDraw.Later(math.max(0, info.flight - BEAM_LEAD * 0.5), function()
		local satellite = satellites[info.userId]
		if satellite then
			flare(satellite)
		end
	end)
	local firing = firings[info.userId]
	if firing then
		firing.first = math.min(firing.first, lands)
		firing.last = math.max(firing.last, lands)
		table.insert(firing.hits, hit)
		table.sort(firing.hits, function(a: Hit, b: Hit): boolean
			return a.at < b.at
		end)
		return
	end
	local fresh: Firing = { first = lands, last = lands, hits = { hit } }
	firings[info.userId] = fresh
	FxSound.Cue(WEAPON_ID, "Charge", FxDraw.At(last[1], last[2]))
	FxDraw.Later(math.max(0, info.flight - BEAM_LEAD), function()
		local satellite = satellites[info.userId]
		if not satellite then
			firings[info.userId] = nil
			return
		end
		FxSound.Cue(WEAPON_ID, "Beam", satellite.target)
		flare(satellite)
		fireLaser(info.userId, satellite, fresh)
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
