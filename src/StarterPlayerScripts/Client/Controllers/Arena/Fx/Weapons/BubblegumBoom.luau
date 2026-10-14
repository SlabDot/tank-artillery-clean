--!strict

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local SPECIAL = SceneryConfig.Fx.Special
local DEBRIS = SceneryConfig.Fx.Debris
local VISUALS = WeaponConfig.Visuals
local PULL_RADIUS = WeaponConfig.Weapons.BubblegumBoom.tune.pullRadius
local PINK = Color3.fromRGB(255, 110, 190)
local PINK_LIGHT = Color3.fromRGB(255, 170, 215)
local PINK_DARK = Color3.fromRGB(220, 70, 150)
local WHITE = Color3.new(1, 1, 1)
local QUAD = Enum.EasingStyle.Quad
local IN = Enum.EasingDirection.In
local OUT = Enum.EasingDirection.Out
local DOME_SCALE = 1.8
local DOME_LIFT = 2
local INFLATE_SECONDS = 0.4
local RIBBON_CURL = math.rad(70)
local STAR_SPIKES = 8
local STAR_SECONDS = 0.25
local PULL_SOUND_DELAY = 0.15
-- A gum string shoots out to every tank in reach, sticks, goes thin as it hauls them in, and snaps at the pop.
local STRING_WIDTH = 0.7
local STRING_MIN_WIDTH = 0.2
local STRING_SHOOT_SECONDS = 0.15
local STRING_WOBBLE = 0.35
local STRING_WOBBLE_SPEED = 18
local SNAP_SECONDS = 0.3
local NEAR_TANK = 2
local SHREDS = 12
local SHRED_SIZE = Vector3.new(1, 0.8, 0.2)
local SHRED_SPEED = 26
local SHRED_LIFE = 1.4

local Kit: FxKitTypes.Kit = {}

local function dome(): Model
	local model = Instance.new("Model")
	model.Name = "GumDome"
	SceneryParts.Blob("Dome", Vector3.new(6, 6, 6), PINK, CFrame.new(), model, {
		material = Enum.Material.Glass,
		transparency = 0.45,
	})
	SceneryParts.Ball("Shine", 0.9, WHITE, Vector3.new(-1.4, 1.6, 2.2), model, { material = Enum.Material.SmoothPlastic })
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

-- Gum ribbons swing in from the edge of the pull and curl into the centre.
local function ribbons(x: number, y: number, radius: number, seconds: number)
	FxDraw.Ring(x, y, radius, 1, seconds, PINK)
	local center = FxDraw.At(x, y)
	local size = Vector3.new(SPECIAL.PullStreakWidth, SPECIAL.PullStreakWidth, SPECIAL.PullStreakLength)
	local count = FxArena.Count(SPECIAL.PullStreaks)
	local spin = FxArena.rng:NextNumber(0, math.pi * 2)
	for index = 1, count do
		local theta = spin + math.pi * 2 * index / count
		local start = center + Vector3.new(math.cos(theta), math.sin(theta), 0) * radius
		local streak = FxKitArt.Piece("Gum", size, PINK_LIGHT, CFrame.lookAt(start, center), seconds)
		if not streak then
			return
		end
		local curled = theta + RIBBON_CURL
		local near = center + Vector3.new(math.cos(curled), math.sin(curled), 0) * SPECIAL.PullStreakLength * 0.5
		FxArena.Tween(streak, seconds, { CFrame = CFrame.lookAt(near, center), Transparency = 1 }, QUAD, IN)
	end
end

local function starburst(x: number, y: number, radius: number)
	local center = FxDraw.At(x, y)
	local pop = FxBlasts.GlowBall(center, radius * 0.4, PINK, STAR_SECONDS)
	if pop then
		FxArena.Tween(pop, STAR_SECONDS, { Size = Vector3.one * radius * 1.4, Transparency = 1 })
	end
	for index = 1, STAR_SPIKES do
		local theta = math.pi * 2 * (index - 0.5) / STAR_SPIKES
		local direction = Vector3.new(math.cos(theta), math.sin(theta), 0)
		local aim = CFrame.lookAt(center, center + direction)
		local spike = FxKitArt.Piece("Star", Vector3.new(0.6, 0.6, 1), PINK_LIGHT, aim, STAR_SECONDS)
		if spike then
			local tip = center + direction * radius * 0.6
			FxArena.Tween(spike, STAR_SECONDS, {
				Size = Vector3.new(0.1, 0.1, radius * 1.2),
				CFrame = CFrame.lookAt(tip, tip + direction),
				Transparency = 1,
			})
		end
	end
end

-- Torn bubble skin flutters down after the pop.
local function shreds(center: Vector3)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(SHREDS) do
		local theta = rng:NextNumber(0, math.pi * 2)
		local direction = Vector3.new(math.cos(theta), math.abs(math.sin(theta)) + 0.3, 0)
		FxBits.Spawn({
			position = center,
			velocity = direction * SHRED_SPEED * rng:NextNumber(0.4, 1),
			size = SHRED_SIZE * rng:NextNumber(0.7, 1.3),
			color = if rng:NextNumber() < 0.5 then PINK else PINK_DARK,
			life = SHRED_LIFE * rng:NextNumber(0.8, 1.2),
			gravity = DEBRIS.Gravity * 0.25,
			neon = false,
			grounded = true,
		})
	end
end

type GumString = { part: Part, userId: number }

local function placeString(part: Part, from: Vector3, to: Vector3, width: number, wobble: number)
	local length = math.max((to - from).Magnitude, 0.1)
	part.Size = ArenaScale.Vector(Vector3.new(width, width, length))
	local middle = (from + to) / 2 + Vector3.new(0, wobble, 0)
	part.CFrame = ArenaScale.OutFrame(CFrame.lookAt(middle, to))
end

local function snap(gum: GumString, from: Vector3)
	local part = gum.part
	local to = FxDraw.Hull(gum.userId) or ArenaScale.In(part.Position)
	local size, frame = ArenaScale.Unvector(part.Size), ArenaScale.InFrame(part.CFrame)
	local recoil = FxKitArt.Piece("GumSnap", size, PINK, frame, SNAP_SECONDS)
	local width = STRING_MIN_WIDTH
	local stub = Vector3.new(width, width, 0.2)
	if recoil then
		placeString(recoil, from, from:Lerp(to, 0.5), width, 0)
		FxArena.Tween(recoil, SNAP_SECONDS, { Size = stub, CFrame = CFrame.new(from), Transparency = 1 }, QUAD, OUT)
	end
	placeString(part, from:Lerp(to, 0.5), to, width, 0)
	FxArena.Tween(part, SNAP_SECONDS, { Size = stub, CFrame = CFrame.new(to), Transparency = 1 }, QUAD, OUT)
end

local function gumStrings(center: Vector3, seconds: number): { GumString }
	local strings = {}
	for userId, spot in FxArena.tankSpots do
		local hull = FxDraw.Hull(userId)
		if spot.alive and hull then
			local distance = (hull - center).Magnitude
			if distance > NEAR_TANK and distance <= PULL_RADIUS then
				local part = FxKitArt.Piece("GumString", Vector3.one * STRING_WIDTH, PINK, CFrame.new(center), seconds)
				if part then
					table.insert(strings, { part = part, userId = userId })
				end
			end
		end
	end
	return strings
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.resting then
		return { build = dome, spin = 0, scale = DOME_SCALE }
	end
	return { spin = 2, trailColor = PINK }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if not info.resting then
		return nil
	end
	local spot = info.samples[1]
	ribbons(spot[1], spot[2], PULL_RADIUS, VISUALS.PullSeconds)
	local where = FxDraw.At(spot[1], spot[2])
	local anchor = where + Vector3.new(0, DOME_LIFT, 0)
	FxSound.Cue(info.weaponId, "Inflate", where)
	FxDraw.Later(PULL_SOUND_DELAY, function()
		FxSound.Cue(info.weaponId, "Pull", where)
	end)
	local strings = gumStrings(anchor, info.flight + SNAP_SECONDS + 0.2)
	local lengths: { number } = {}
	local scale: number? = nil
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			local shot = math.min(1, elapsed / STRING_SHOOT_SECONDS)
			for index, gum in strings do
				local hull = FxDraw.Hull(gum.userId)
				if hull then
					local length = (hull - anchor).Magnitude
					lengths[index] = lengths[index] or length
					local thin = math.clamp(length / math.max(lengths[index], 0.1), 0, 1)
					local width = STRING_MIN_WIDTH + (STRING_WIDTH - STRING_MIN_WIDTH) * thin * thin
					local wobble = math.sin(elapsed * STRING_WOBBLE_SPEED + index) * STRING_WOBBLE * (1 - shot * 0.5)
					placeString(gum.part, anchor, anchor:Lerp(hull, shot), width, wobble)
				end
			end
			if not body or elapsed > INFLATE_SECONDS * 2 then
				return
			end
			scale = scale or body:GetScale()
			body:ScaleTo((scale :: number) * (0.2 + 0.8 * math.min(1, elapsed / INFLATE_SECONDS)))
		end,
		Finish = function()
			for _, gum in strings do
				snap(gum, anchor)
			end
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	starburst(x, y, radius)
	local pull = if type(data.fx) == "table" then data.fx.pull else nil
	local reach = if type(pull) == "table" then FxDraw.Number(pull.radius) else nil
	if reach then
		FxSound.Cue(data.weaponId, "Snap", FxDraw.At(x, y))
		ribbons(x, y, reach * 0.5, VISUALS.SnapSeconds)
		shreds(FxDraw.At(x, y + DOME_LIFT))
	end
end

return Kit
