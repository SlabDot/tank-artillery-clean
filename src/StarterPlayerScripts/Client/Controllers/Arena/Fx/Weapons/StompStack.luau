--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local PURPLE = Color3.fromRGB(170, 96, 240)
local PURPLE_LIGHT = Color3.fromRGB(220, 180, 255)
local DUST = Color3.fromRGB(200, 180, 150)
local DUST_BITS = { Color3.fromRGB(200, 180, 150), Color3.fromRGB(170, 150, 120) }
local FOOT_SIZE = Vector3.new(3, 1.6, 2.2)
local FOOT_DROP = 5
local FOOT_SECONDS = 0.12
local FLASH_SECONDS = 0.3
local COLUMN_WIDTH = 1.4
local COLUMN_RISE = 4
local COLUMN_SECONDS = 0.7
local DUST_COUNT = 6
local DUST_SPEED = 14
local DUST_LIFE = 0.9
local STOMP_PITCH_DROP = 0.07

local Kit: FxKitTypes.Kit = {}

-- Upright the whole way, so it lands standing and sinks down its shaft feet first.
function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return { spin = 0, trail = if info.kind == "Bore" then false else nil }
end

local function stamp(center: Vector3)
	local top = center + Vector3.new(0, FOOT_DROP, 0)
	local foot = FxDraw.Neon("StompFoot", FOOT_SIZE, PURPLE, CFrame.new(top), FOOT_SECONDS + FLASH_SECONDS)
	if foot then
		FxArena.Tween(foot, FOOT_SECONDS, { CFrame = CFrame.new(center) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		FxArena.Tween(foot, FLASH_SECONDS, { Transparency = 1 }, nil, nil, FOOT_SECONDS)
	end
end

-- A thin column of dust from the stomp up to the surface, rising as it fades.
local function dustColumn(x: number, y: number)
	local surface = math.max(Terrain.HeightAt(FxArena.heights, x), y)
	local height = surface - y + COLUMN_RISE
	local base = FxDraw.At(x, y)
	local size = Vector3.new(COLUMN_WIDTH, height, COLUMN_WIDTH)
	local column = FxDraw.Neon("StompDust", size, DUST, CFrame.new(base + Vector3.new(0, height / 2, 0)), COLUMN_SECONDS)
	if column then
		column.Material = Enum.Material.SmoothPlastic
		column.Transparency = 0.35
		local goal = {
			CFrame = column.CFrame + Vector3.new(0, COLUMN_RISE, 0),
			Size = Vector3.new(COLUMN_WIDTH * 0.3, height, COLUMN_WIDTH * 0.3),
			Transparency = 1,
		}
		FxArena.Tween(column, COLUMN_SECONDS, goal)
	end
	FxDraw.Spray(FxDraw.At(x, surface), DUST_COUNT, DUST_BITS, DUST_SPEED, false, DUST_LIFE)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	local fx = data.fx
	local stomp = if type(fx) == "table" and type(fx.stomp) == "number" then fx.stomp else 1
	stamp(center)
	FxDraw.Later(FOOT_SECONDS, function()
		FxSound.Cue(data.weaponId, "Stomp", center, 1 - (stomp - 1) * STOMP_PITCH_DROP)
		local flash = FxBlasts.GlowBall(center, radius * 0.4, PURPLE_LIGHT, FLASH_SECONDS + 0.1)
		if flash then
			FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius, Transparency = 1 })
		end
		dustColumn(x, y)
	end)
end

return Kit
