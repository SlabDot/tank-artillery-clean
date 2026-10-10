--!strict
local FxArena = require(script.Parent.Parent.FxArena)
local FxBlasts = require(script.Parent.Parent.FxBlasts)
local FxDraw = require(script.Parent.Parent.FxDraw)
local FxKitTypes = require(script.Parent.Parent.FxKitTypes)

local PINK = Color3.fromRGB(255, 140, 190)
local PINK_LIGHT = Color3.fromRGB(255, 210, 230)
local GOLD = Color3.fromRGB(255, 200, 60)
local DIRT = { Color3.fromRGB(122, 90, 60), Color3.fromRGB(96, 70, 46), Color3.fromRGB(150, 116, 80) }
-- The model's snout points at the camera; a quarter turn about Y points it along +X (or -X going left).
local SNOUT_RIGHT = CFrame.Angles(0, math.pi / 2, 0)
local SNOUT_LEFT = CFrame.Angles(0, -math.pi / 2, 0)
local SPARKLE_EVERY = 0.07
local SPARKLE_COUNT = 2
local SPARKLE_SPEED = 6
local SPARKLE_LIFE = 0.5
local CHIP_EVERY = 0.06
local CHIP_COUNT = 3
local CHIP_SPEED = 16
local CHIP_LIFE = 0.8
local BLAST_PINK = 14
local BLAST_GOLD = 10
local BLAST_SPEED = 30
local BLAST_LIFE = 0.8
local FLASH_SECONDS = 0.3

local Kit: FxKitTypes.Kit = {}

function Kit.Look(_info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return { spin = 0, trailColor = PINK }
end

-- Nose-first along its path: pink sparkles in the air, dirt chips thrown back while it drills.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local drilling = info.kind == "Bore"
	local every = if drilling then CHIP_EVERY else SPARKLE_EVERY
	local last: Vector3? = nil
	local heading, facingLeft = 0, false
	local nextPuff = 0
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local delta = position - (last or position)
			last = position
			if delta.Magnitude > 1e-3 then
				facingLeft = delta.X < 0
				heading = math.atan2(delta.Y, delta.X) - (if facingLeft then math.pi else 0)
			end
			if body then
				local snout = if facingLeft then SNOUT_LEFT else SNOUT_RIGHT
				body:PivotTo(CFrame.new(position) * CFrame.Angles(0, 0, heading) * snout)
			end
			if elapsed < nextPuff then
				return
			end
			nextPuff = elapsed + every
			if drilling then
				FxDraw.Spray(position, CHIP_COUNT, DIRT, CHIP_SPEED, false, CHIP_LIFE)
			else
				FxDraw.Spray(position, SPARKLE_COUNT, { PINK, PINK_LIGHT }, SPARKLE_SPEED, true, SPARKLE_LIFE)
			end
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, BLAST_PINK, { PINK, PINK_LIGHT }, BLAST_SPEED, true, BLAST_LIFE)
	FxDraw.Spray(center, BLAST_GOLD, { GOLD }, BLAST_SPEED, true, BLAST_LIFE)
	local flash = FxBlasts.GlowBall(center, radius * 0.4, PINK_LIGHT, FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.1, Transparency = 1 })
	end
end

return Kit
