--!strict

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local SPECIAL = SceneryConfig.Fx.Special
local SECONDS = WeaponConfig.Visuals.PierceSeconds
local WHITE = Color3.new(1, 1, 1)
local RAINBOW = {
	Color3.fromRGB(255, 92, 92),
	Color3.fromRGB(255, 170, 70),
	Color3.fromRGB(255, 230, 90),
	Color3.fromRGB(110, 220, 110),
	Color3.fromRGB(90, 170, 255),
	Color3.fromRGB(180, 120, 255),
}
local RIBBON_BAND = 0.32
local RIBBON_LIFETIME = 0.55
local GLITTER_EVERY = 0.05
local GLITTER_SIZE = 0.45
local SPARKLE_SPEED = 30
local STARS = 6
local STAR_SECONDS = 0.28
local PIERCE_PITCH_STEP = 0.15
local NEIGH_PITCH = 1.45
local NEIGH_GAP = 0.09
local ARC_RADIUS = 5
local ARC_PIECES = 9
local ARC_SECONDS = 0.9
local QUIVER_SECONDS = 0.45
local QUIVER_SPEED = 55
local QUIVER_ANGLE = math.rad(14)
-- Ground this close under the dart's last point means it dove into the dirt rather than stopping in a tank.
local GROUND_MARGIN = 1
-- In front of the tanks, so the dart is seen passing through each one instead of vanishing into the first.
local FLY_DEPTH = 4

local Kit: FxKitTypes.Kit = {}

function Kit.Look(): FxKitTypes.Look
	return { depth = FLY_DEPTH }
end

-- The dart never explodes: a pierce draws only its prismatic flash, and the ground simply swallows it.
function Kit.Quiet(): boolean
	return true
end

local function endedInGround(samples: { { number } }): boolean
	local last = samples[#samples]
	return last[2] <= Terrain.HeightAt(FxArena.heights, last[1]) + GROUND_MARGIN
end

-- Six thin trails stacked across the flight path: a rainbow ribbon that bends with the arc.
local function ribbon(): FxKitTypes.Rider
	local carriers: { Part } = {}
	local last: Vector3? = nil
	local function build(position: Vector3)
		local folder = FxDraw.Folder()
		if not folder then
			return
		end
		for _, color in RAINBOW do
			local look = { transparency = 1 }
			local part = SceneryParts.Part("Ribbon", Vector3.one * 0.1, color, CFrame.new(position), folder, look)
			local top = Instance.new("Attachment")
			top.Position = ArenaScale.Vector(Vector3.new(0, RIBBON_BAND / 2, 0))
			top.Parent = part
			local bottom = Instance.new("Attachment")
			bottom.Position = ArenaScale.Vector(Vector3.new(0, -RIBBON_BAND / 2, 0))
			bottom.Parent = part
			local trail = Instance.new("Trail")
			trail.Attachment0 = top
			trail.Attachment1 = bottom
			trail.Lifetime = RIBBON_LIFETIME
			trail.LightEmission = 0.15
			trail.FaceCamera = true
			trail.MinLength = ArenaScale.Studs(0.05)
			trail.Color = ColorSequence.new(color)
			trail.Transparency = FxArena.Fade(0.1, 1)
			trail.WidthScale = FxArena.Fade(1, 0.4)
			trail.Parent = part
			table.insert(carriers, part)
		end
	end
	return {
		Step = function(_elapsed: number, position: Vector3)
			if #carriers == 0 then
				build(position)
			end
			local previous = last or position
			last = position
			local heading = position - previous
			if heading.Magnitude < 1e-3 then
				return
			end
			local side = Vector3.new(-heading.Unit.Y, heading.Unit.X, 0)
			for index, part in carriers do
				part.CFrame = CFrame.new(ArenaScale.Out(position + side * (index - (#RAINBOW + 1) / 2) * RIBBON_BAND))
			end
		end,
		Finish = function()
			for _, part in carriers do
				task.delay(RIBBON_LIFETIME + 0.2, part.Destroy, part)
			end
		end,
	}
end

local function glitter(position: Vector3)
	if FxArena.quality.low then
		return
	end
	local rng = FxArena.rng
	local spot = position + Vector3.new(rng:NextNumber(-0.8, 0.8), rng:NextNumber(-0.8, 0.8), 0)
	local turn = CFrame.Angles(0, 0, math.pi / 4)
	local size = Vector3.new(GLITTER_SIZE, GLITTER_SIZE, 0.1)
	local bit = FxKitArt.Piece("Glitter", size, FxArena.Pick(RAINBOW), CFrame.new(spot) * turn, 0.5)
	if bit then
		local goal = { Size = Vector3.new(0.05, 0.05, 0.1), CFrame = CFrame.new(spot - Vector3.new(0, 1.2, 0)) * turn }
		FxArena.Tween(bit, 0.5, goal)
	end
end

-- A little rainbow arch pops up over the spot where the dart dove in, then fades.
local function rainbowArc(position: Vector3)
	for band, color in RAINBOW do
		local radius = ARC_RADIUS - (band - 1) * 0.45
		for index = 0, FxArena.Count(ARC_PIECES) - 1 do
			local theta = math.pi * (index + 0.5) / ARC_PIECES
			local spot = position + Vector3.new(math.cos(theta), math.sin(theta), 0) * radius
			local cframe = CFrame.new(spot) * CFrame.Angles(0, 0, theta + math.pi / 2)
			local chunk = FxKitArt.Piece("Arc", Vector3.new(0.1, 0.45, 0.2), color, cframe, ARC_SECONDS)
			if chunk then
				local width = 2 * radius * math.sin(math.pi / ARC_PIECES / 2) + 0.15
				local grow = { Size = Vector3.new(width, 0.45, 0.2) }
				FxArena.Tween(chunk, 0.18, grow, Enum.EasingStyle.Back, Enum.EasingDirection.Out, index * 0.015)
				FxArena.Tween(chunk, ARC_SECONDS * 0.4, { Transparency = 1 }, nil, nil, ARC_SECONDS * 0.6)
			end
		end
	end
end

-- Stuck nose-down in the dirt, the dart quivers like a struck ruler, then poofs into glitter under a rainbow.
local function stickAndVanish(weaponId: string, position: Vector3, heading: Vector3)
	local front = position + Vector3.new(0, 0, FxDraw.FrontZ)
	local tilt = if heading.Magnitude > 1e-3 then math.atan2(heading.Y, heading.X) else -math.pi / 2
	local stick = FxKitArt.Piece("StuckDart", Vector3.new(2.6, 0.35, 0.35), WHITE, CFrame.new(front), QUIVER_SECONDS)
	local start = os.clock()
	if stick then
		local tail = front - Vector3.new(math.cos(tilt), math.sin(tilt), 0) * 1.1
		stick.CFrame = CFrame.new(ArenaScale.Out(tail)) * CFrame.Angles(0, 0, tilt)
		task.spawn(function()
			while stick.Parent and os.clock() - start < QUIVER_SECONDS do
				local t = (os.clock() - start) / QUIVER_SECONDS
				local wobble = math.sin(t * QUIVER_SPEED) * QUIVER_ANGLE * (1 - t)
				local frame = CFrame.new(front) * CFrame.Angles(0, 0, tilt + wobble) * CFrame.new(-1.1, 0, 0)
				stick.CFrame = ArenaScale.OutFrame(frame)
				task.wait()
			end
		end)
	end
	FxSound.Cue(weaponId, "Vanish", position)
	FxDraw.Later(QUIVER_SECONDS, function()
		FxSound.Cue(weaponId, "Pierce", position, NEIGH_PITCH)
		FxKitArt.Puff(front, 5, Color3.fromRGB(255, 220, 245), 0.6)
		FxDraw.Spray(front, 10, RAINBOW, SPARKLE_SPEED * 0.4, false, 0.9)
		rainbowArc(front)
	end)
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local diving = endedInGround(info.samples)
	local heading = Vector3.zero
	local last: Vector3? = nil
	local track: FxKitTypes.Rider = {
		Step = function(_elapsed: number, position: Vector3)
			local previous = last
			if previous and (position - previous).Magnitude > 1e-3 then
				heading = position - previous
			end
			last = position
		end,
		Finish = function(position: Vector3)
			if diving then
				stickAndVanish(info.weaponId, position, heading)
			end
		end,
	}
	local trails = FxKitArt.Combine(ribbon(), FxKitArt.Every(GLITTER_EVERY, glitter))
	return FxKitArt.Combine(trails, track)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y = FxDraw.Number(data.x), FxDraw.Number(data.y)
	if not x or not y or data.shape ~= "Single" then
		return
	end
	local position = FxDraw.At(x, y)
	local pierce = if type(data.index) == "number" then data.index else 1
	local pitch = 1 + (pierce - 1) * PIERCE_PITCH_STEP
	FxSound.Cue(data.weaponId, "Pierce", position, pitch)
	FxDraw.Later(NEIGH_GAP, function()
		FxSound.Cue(data.weaponId, "Pierce", position, pitch * NEIGH_PITCH)
	end)
	local flash = FxBlasts.GlowBall(position, SPECIAL.PierceFlash * 0.4, WHITE, SECONDS * 0.6 + 0.1)
	if flash then
		FxArena.Tween(flash, SECONDS * 0.6, { Size = Vector3.one * SPECIAL.PierceFlash, Transparency = 1 })
	end
	local reach = SPECIAL.PierceFlash * (1 + pierce * 0.3)
	FxKitArt.Stars(position, STARS + pierce, RAINBOW, 0.9 + pierce * 0.15, reach, STAR_SECONDS)
	FxDraw.Spray(position, SPECIAL.PierceSparkles, RAINBOW, SPARKLE_SPEED, false, SECONDS * 3)
end

return Kit
