--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBursts = require(script.Parent.Parent:WaitForChild("FxBursts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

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

local Kit: FxKitTypes.Kit = {}

-- A WedgePart's triangle lies in its Y-Z plane; turning it a quarter about Y shows the triangle to the camera.
local function wedge(): Model
	local model = Instance.new("Model")
	model.Name = "CookieWedge"
	local turned = CFrame.Angles(0, math.rad(90), 0)
	SceneryParts.Wedge("Wedge", Vector3.new(0.6, 1.6, 2), DOUGH, turned, model)
	SceneryParts.Ball("Chip", 0.35, CHIP, Vector3.new(0.25, -0.3, 0.35), model)
	SceneryParts.Ball("Chip", 0.3, CHIP, Vector3.new(-0.45, -0.55, 0.35), model)
	model.WorldPivot = CFrame.new()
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
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Mine" then
		return {
			Finish = function(position: Vector3)
				FxSound.Cue(info.weaponId, "Crack", position)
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
		material = Enum.Material.Neon,
	})
	local beeps = info.variant == BEEP_VARIANT
	local flight = math.max(info.flight, 1e-3)
	local phase = 0
	local last = 0
	local blinks = 0
	return {
		Step = function(elapsed: number)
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
	FxBursts.Emit(position, 6, {
		color = ColorSequence.new(CRUMBS[4], CRUMBS[2]),
		size = FxArena.Fade(1.2, 3.5),
		transparency = FxArena.Fade(0.3, 1),
		lifetime = NumberRange.new(0.5, 0.9),
		speed = NumberRange.new(3, 8),
		spread = Vector2.new(70, 70),
		drag = 3,
	}, Vector3.yAxis)
end

return Kit
