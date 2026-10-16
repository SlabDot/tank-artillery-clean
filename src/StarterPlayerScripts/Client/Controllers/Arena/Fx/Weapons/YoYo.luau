--!strict
local RunService = game:GetService("RunService")

local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local OUT = 1
local BACK = 2
local SPARKS = {
	[OUT] = { Color3.fromRGB(255, 150, 40), Color3.fromRGB(255, 200, 90) },
	[BACK] = { Color3.fromRGB(60, 230, 255), Color3.fromRGB(170, 245, 255) },
}
local STRING_COLOR = Color3.fromRGB(255, 255, 255)
local STRING_WIDTH = 0.18
-- The model's disc faces sideways; turned a quarter it shows its face to the camera.
local FACE_TURN = CFrame.Angles(0, math.pi / 2, 0)
-- Rolling body radius for each stud of the weapon's shell size.
local ROLL_RADIUS = 1.1
local FLIGHT_SPIN = 6
local SPARK_COUNT = 10
local SPARK_SPEED = 28
local SPARK_LIFE = 0.24
local FLASH_SIZE = 3
local FLASH_SECONDS = 0.25
local LEG_CUES = { [OUT] = "Out", [BACK] = "Back" }
local HIT_PITCH = { [OUT] = 1, [BACK] = 1.25 }
local WHIRR_EVERY = 0.3
local WHIRR_PITCH = { [OUT] = 1, [BACK] = 1.2 }
local LAND_SQUASH_SECONDS = 0.3
local LAND_SQUASH = 0.3
local LOOP_SECONDS = 0.45
local LOOP_RADIUS = 2.6
local SLEEP_SECONDS = 0.35
local ZIP_SECONDS = 0.35
local ZIP_HEIGHT = 9
local SLEEP_SPIN = 30
local TWINKLES = { Color3.fromRGB(255, 255, 255), Color3.fromRGB(170, 245, 255) }

local Kit: FxKitTypes.Kit = {}

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.kind == "Skim" then { spin = 0, trail = false } else nil
end

local function stringRider(info: FxKitTypes.ShellInfo): Part?
	local folder = FxDraw.Folder()
	if info.kind ~= "Skim" or not folder then
		return nil
	end
	local start = FxArena.SamplePosition(info.samples, 1)
	return SceneryParts.Part("YoYoString", Vector3.one * STRING_WIDTH, STRING_COLOR, CFrame.new(start), folder, {
		material = Enum.Material.SmoothPlastic,
	})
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

-- The finale once it is home: the yo-yo "sleeps", spinning in place, then zips up out of sight with a twinkle.
local function sleeper(body: Model, position: Vector3)
	local folder = FxDraw.Folder()
	if not folder then
		return
	end
	local copy = body:Clone()
	copy.Parent = folder
	local scale = copy:GetScale()
	local total = SLEEP_SECONDS + ZIP_SECONDS
	task.delay(FxArena.Real(total) + 0.1, copy.Destroy, copy)
	animate(total, function(t: number): boolean
		if not copy.Parent then
			return false
		end
		local seconds = t * total
		local zip = math.max(0, (seconds - SLEEP_SECONDS) / ZIP_SECONDS)
		local lift = ZIP_HEIGHT * zip * zip
		copy:ScaleTo(scale * math.max(1 - zip * 0.85, 0.05))
		local spin = CFrame.Angles(0, 0, -seconds * SLEEP_SPIN)
		copy:PivotTo(CFrame.new(ArenaScale.Out(position + Vector3.new(0, lift, 0))) * spin * FACE_TURN)
		if t >= 1 then
			FxSound.Cue("YoYo", "Twinkle", position + Vector3.new(0, lift, 0))
			FxDraw.Spray(position + Vector3.new(0, lift, 0), 5, TWINKLES, 10, true, 0.22)
		end
		return true
	end)
end

-- Out and back it rolls on the ground with a glowing string running to the spot where it landed. It lands with a
-- squash, turns around with a loop-the-loop, and once home does a little sleeper trick before zipping away.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local radius = info.style.size * ROLL_RADIUS
	local anchorSample = if info.variant == BACK then info.samples[#info.samples] else info.samples[1]
	local anchor = FxArena.World(anchorSample[1], anchorSample[2], 0)
	local line = stringRider(info)
	local lastX: number? = nil
	local turned = 0
	local skim = info.kind == "Skim"
	local leg = info.variant or OUT
	local legCue = if skim then LEG_CUES[leg] else nil
	local nextWhirr = 0
	local loops = skim and info.variant == BACK and info.flight > LOOP_SECONDS
	local heading = if info.samples[#info.samples][1] >= info.samples[1][1] then 1 else -1
	local scale: number? = nil
	local lastBody: Model? = nil
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			turned += position.X - (lastX or position.X)
			lastX = position.X
			if legCue then
				if leg == OUT then
					FxSound.Cue(info.weaponId, "Land", position)
				end
				FxSound.Cue(info.weaponId, legCue, position)
				legCue = nil
			end
			if skim and elapsed >= nextWhirr then
				nextWhirr = elapsed + WHIRR_EVERY
				FxSound.Cue(info.weaponId, "Whirr", position, WHIRR_PITCH[leg])
			end
			local drawn = position
			local roll = if skim then -turned / radius else elapsed * FLIGHT_SPIN
			if loops and elapsed < LOOP_SECONDS then
				local theta = math.pi * 2 * elapsed / LOOP_SECONDS
				drawn += Vector3.new(heading * math.sin(theta), 1 - math.cos(theta), 0) * LOOP_RADIUS
				roll -= heading * theta
			end
			if body then
				lastBody = body
				body:PivotTo(CFrame.new(ArenaScale.Out(drawn)) * CFrame.Angles(0, 0, roll) * FACE_TURN)
				if skim and info.variant ~= BACK and elapsed <= LAND_SQUASH_SECONDS then
					scale = scale or body:GetScale()
					local t = elapsed / LAND_SQUASH_SECONDS
					body:ScaleTo((scale :: number) * (1 - LAND_SQUASH * math.sin(t * math.pi * 2) * (1 - t)))
				end
			end
			if line then
				local length = (drawn - anchor).Magnitude
				line.Size = ArenaScale.Vector(Vector3.new(STRING_WIDTH, STRING_WIDTH, math.max(length, STRING_WIDTH)))
				local frame = if length > 1e-3 then CFrame.lookAt((drawn + anchor) / 2, drawn) else CFrame.new(anchor)
				line.CFrame = ArenaScale.OutFrame(frame)
			end
		end,
		Finish = function(position: Vector3)
			if line then
				line:Destroy()
			end
			local body = lastBody
			if skim and info.variant == BACK and body and body.Parent then
				sleeper(body, position)
			end
		end,
	}
end

-- Contact hits only: no fireball, no scorch, just sparks in the colour of the leg it was on.
function Kit.Quiet(): boolean
	return true
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y = FxDraw.Number(data.x), FxDraw.Number(data.y)
	local fx = data.fx
	local colors = if type(fx) == "table" then SPARKS[fx.yoyo] else nil
	if not x or not y or not colors then
		return
	end
	local center = FxDraw.At(x, y)
	FxSound.Cue(data.weaponId, "Hit", center, HIT_PITCH[fx.yoyo])
	FxDraw.Spray(center, SPARK_COUNT, colors, SPARK_SPEED, true, SPARK_LIFE)
	local flash = FxBlasts.GlowBall(center, FLASH_SIZE * 0.4, colors[1], FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * FLASH_SIZE, Transparency = 1 })
	end
end

return Kit
