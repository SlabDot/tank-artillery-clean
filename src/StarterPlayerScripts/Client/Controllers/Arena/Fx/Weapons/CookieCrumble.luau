--!strict
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBits = require("../FxBits")
local FxBursts = require("../FxBursts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local DOUGH = Color3.fromRGB(214, 160, 90)
local CHIP = Color3.fromRGB(70, 40, 25)
local AMBER = Color3.fromRGB(255, 180, 40)
local CRUMBS = { DOUGH, Color3.fromRGB(180, 120, 60), CHIP, Color3.fromRGB(240, 200, 140) }
local WEDGE_SPIN = 6
-- Resting shells are drawn larger by default; this keeps a landed wedge the size it flew at.
local RESTING_SCALE = 0.45
local BLINK_SLOW = 4
local BLINK_FAST = 14
local LIGHT_SIZE = 0.7
local CRUMB_SPEED = 18
local BEEP_VARIANT = 1
local BLINKS_PER_BEEP = 2
local BEEP_PITCH_RISE = 0.3
-- A waiting wedge trembles harder as its fuse runs down, like it can't hold itself together.
local SHIVER_SPEED = 40
local SHIVER_ANGLE = math.rad(14)
local SHIVER_HOP = 0.25
local CRACK_CRUMBS = 8
local CHIPS = 6
local CHIP_SIZE = 0.7
local CHIP_SPEED = 26
local CHIP_LIFE = 1.3
local CHIP_GRAVITY = 60
-- A little pile of crumbs is left behind on the ground where each wedge popped.
local PILE_PIECES = 3
local PILE_SECONDS = 1.8
local PILE_FADE = 0.5

local Kit: FxKitTypes.Kit = {}

-- A WedgePart's triangle lies in its Y-Z plane; turning it a quarter about Y shows the triangle to the camera.
local function wedge(): Model
	local model = Instance.new("Model")
	model.Name = "CookieWedge"
	local turned = CFrame.Angles(0, math.rad(90), 0)
	SceneryParts.Wedge("Wedge", Vector3.new(0.6, 1.6, 2), DOUGH, turned, model)
	SceneryParts.Ball("Chip", 0.35, CHIP, Vector3.new(0.25, -0.3, 0.35), model)
	SceneryParts.Ball("Chip", 0.3, CHIP, Vector3.new(-0.45, -0.55, 0.35), model)
	model.WorldPivot = ArenaScale.OutFrame(CFrame.new())
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Mine" then
		if info.resting then
			return { build = wedge, spin = 0, scale = RESTING_SCALE }
		end
		return { build = wedge, spin = WEDGE_SPIN, trailColor = DOUGH }
	end
	return { spin = 3, trailColor = DOUGH }
end

-- A resting wedge blinks amber, faster as its fuse runs down. Only one wedge beeps, so four never clatter out of step.
local function chips(position: Vector3, count: number, speed: number)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(count) do
		local theta = math.rad(rng:NextNumber(20, 160))
		FxBits.Spawn({
			position = position,
			velocity = Vector3.new(math.cos(theta), math.sin(theta), 0) * speed * rng:NextNumber(0.5, 1),
			size = Vector3.new(CHIP_SIZE, CHIP_SIZE * 0.8, CHIP_SIZE),
			color = CHIP,
			life = CHIP_LIFE * rng:NextNumber(0.8, 1.2),
			gravity = CHIP_GRAVITY,
			neon = false,
			grounded = true,
		})
	end
end

local function crumbPile(x: number)
	local rng = FxArena.rng
	for _ = 1, FxArena.Count(PILE_PIECES) do
		local spot = x + rng:NextNumber(-1.6, 1.6)
		local size = Vector3.new(rng:NextNumber(0.9, 1.5), rng:NextNumber(0.45, 0.7), 0.9)
		local at = FxDraw.At(spot, Terrain.HeightAt(FxArena.heights, spot) + size.Y * 0.3)
		local crumb = FxKitArt.Piece("CrumbPile", size, FxArena.Pick(CRUMBS), CFrame.new(at), PILE_SECONDS)
		if crumb then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = crumb
			FxArena.Tween(crumb, PILE_FADE, { Transparency = 1 }, nil, nil, PILE_SECONDS - PILE_FADE)
		end
	end
end

-- A resting wedge blinks amber, faster as its fuse runs down. Only one wedge beeps, so four never clatter out of step.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Mine" then
		return {
			Finish = function(position: Vector3)
				FxSound.Cue(info.weaponId, "Crack", position)
				FxDraw.Spray(position, CRACK_CRUMBS, CRUMBS, CRUMB_SPEED, false, 0.9)
				FxKitArt.Puff(position, 4, CRUMBS[4], 0.6)
			end,
		}
	end
	local folder = FxDraw.Folder()
	if not info.resting or not folder then
		return nil
	end
	local spot = info.samples[1]
	local where = FxDraw.At(spot[1], spot[2] + 1)
	FxSound.Cue(info.weaponId, "Land", where)
	local light = SceneryParts.Ball("Blink", LIGHT_SIZE, AMBER, where, folder, {
		material = Enum.Material.SmoothPlastic,
	})
	local beeps = info.variant == BEEP_VARIANT
	local flight = math.max(info.flight, 1e-3)
	local phase = 0
	local last = 0
	local blinks = 0
	return {
		Step = function(elapsed: number, _position: Vector3, body: Model?)
			local progress = math.min(1, elapsed / flight)
			local rate = BLINK_SLOW + (BLINK_FAST - BLINK_SLOW) * progress
			phase += (elapsed - last) * rate
			last = elapsed
			light.Transparency = if phase % 1 < 0.5 then 0 else 0.85
			if beeps and math.floor(phase) > blinks then
				blinks = math.floor(phase)
				if blinks % BLINKS_PER_BEEP == 0 then
					FxSound.Cue(info.weaponId, "Blink", where, 1 + BEEP_PITCH_RISE * progress)
				end
			end
			if body then
				local shake = progress * progress
				local wobble = math.sin(elapsed * SHIVER_SPEED + (info.variant or 0)) * SHIVER_ANGLE * shake
				local hop = math.abs(math.sin(elapsed * SHIVER_SPEED * 0.5)) * SHIVER_HOP * shake
				local lift = CFrame.new(ArenaScale.Vector(Vector3.new(0, hop, 0)))
				body:PivotTo(lift * body:GetPivot() * CFrame.Angles(0, 0, wobble))
			end
		end,
		Finish = function()
			light:Destroy()
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local position = FxDraw.At(x, y)
	FxDraw.Spray(position, 10, CRUMBS, CRUMB_SPEED, false, 1.2)
	chips(position, CHIPS, CHIP_SPEED)
	FxBursts.Emit(position, 6, {
		color = ColorSequence.new(CRUMBS[4], CRUMBS[2]),
		size = FxArena.Fade(1.2, 3.5),
		transparency = FxArena.Fade(0.3, 1),
		lifetime = NumberRange.new(0.5, 0.9),
		speed = NumberRange.new(3, 8),
		spread = Vector2.new(70, 70),
		drag = 3,
	}, Vector3.yAxis)
	crumbPile(x)
end

return Kit
