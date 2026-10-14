--!strict
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")

local GOLD = Color3.fromRGB(255, 206, 60)
local GOLD_LIGHT = Color3.fromRGB(255, 240, 160)
local GOLD_DARK = Color3.fromRGB(200, 150, 40)
local CYAN = Color3.fromRGB(80, 230, 255)
local BACK = Enum.EasingStyle.Back
local OUT = Enum.EasingDirection.Out
local TEETH = 4
local TOOTH_SIZE = Vector3.new(0.9, 0.7, 0.4)
local TOOTH_GAP = 0.8
local TOOTH_RISE = 2.2
local TOOTH_SECONDS = 0.35
local FLASH_SECONDS = 0.25
local SPARK_COUNT = 6
local SPARK_SPEED = 22
local SPARK_LIFE = 0.22
local TOOTH_PITCH_STEP = 0.08
-- The slider stitches a track of teeth behind it that snap shut, like a zip being pulled closed.
local TRACK_STEP = 1.3
local TRACK_SIZE = Vector3.new(0.75, 0.45, 0.3)
local TRACK_SPLIT = 0.4
local TRACK_LIFT = 0.3
local TRACK_CLOSE_DELAY = 0.12
local TRACK_CLOSE_SECONDS = 0.15
local TRACK_SECONDS = 1.3
local TRACK_FADE = 0.35
local TAB_SPEED = 22
local TAB_ANGLE = math.rad(16)

local Kit: FxKitTypes.Kit = {}

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.kind == "Skim" then { spin = 0, trailColor = CYAN } else nil
end

local function trackTooth(position: Vector3, side: number)
	local shut = CFrame.new(position + Vector3.new(0, TRACK_LIFT, FxDraw.FrontZ))
	local open = shut + Vector3.new(0, side * TRACK_SPLIT, 0)
	local color = if side > 0 then GOLD else GOLD_DARK
	local tooth = FxKitArt.Piece("ZipTrack", TRACK_SIZE, color, open, TRACK_SECONDS)
	if not tooth then
		return
	end
	FxArena.Tween(tooth, TRACK_CLOSE_SECONDS, { CFrame = shut }, BACK, OUT, TRACK_CLOSE_DELAY)
	local gone = { Transparency = 1, Size = TRACK_SIZE * 0.4 }
	FxArena.Tween(tooth, TRACK_FADE, gone, nil, nil, TRACK_SECONDS - TRACK_FADE)
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Skim" then
		return nil
	end
	local last: Vector3? = nil
	local travelled = 0
	local laid = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local previous = last
			last = position
			if body then
				body:PivotTo(body:GetPivot() * CFrame.Angles(0, 0, math.sin(elapsed * TAB_SPEED) * TAB_ANGLE))
			end
			if not previous then
				return
			end
			travelled += math.abs(position.X - previous.X)
			while travelled >= (laid + 1) * TRACK_STEP and laid < FxArena.Count(40) do
				laid += 1
				trackTooth(position, if laid % 2 == 0 then 1 else -1)
				if laid % 3 == 1 then
					FxSound.Cue(info.weaponId, "Zip", position, 1 + (laid % 6) * 0.04)
				end
			end
		end,
	}
end

-- A row of interlocking teeth flies off each notch, alternating above and below like a zip closing.
function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	local fx = data.fx
	local notch = if type(fx) == "table" and type(fx.tooth) == "number" then fx.tooth else 1
	FxSound.Cue(data.weaponId, "Tooth", center, 1 + (notch - 1) * TOOTH_PITCH_STEP)
	for index = 1, TEETH do
		local side = if index % 2 == 0 then 1 else -1
		local offset = Vector3.new((index - (TEETH + 1) / 2) * TOOTH_GAP, side * TOOTH_SIZE.Y * 0.5, 0)
		local tooth = FxKitArt.Piece("ZipTooth", TOOTH_SIZE, GOLD, CFrame.new(center + offset), TOOTH_SECONDS)
		if tooth then
			local spin = CFrame.Angles(0, 0, side * math.rad(120))
			local rise = Vector3.new(0, TOOTH_RISE, 0)
			local goal = { CFrame = ArenaScale.InFrame(tooth.CFrame) * spin + rise, Transparency = 1 }
			FxArena.Tween(tooth, TOOTH_SECONDS, goal)
		end
	end
	local flash = FxBlasts.GlowBall(center, radius * 0.4, GOLD_LIGHT, FLASH_SECONDS)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius, Transparency = 1 })
	end
	FxDraw.Spray(center, SPARK_COUNT, { GOLD, GOLD_LIGHT }, SPARK_SPEED, true, SPARK_LIFE)
end

return Kit
