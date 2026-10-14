--!strict
local TweenService = game:GetService("TweenService")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("./ArenaScale")
local FxQuality = require("./FxQuality")

export type Style = { color: Color3, size: number, trailWidth: number, smoke: Color3 }
export type TankSpot = { x: number, y: number, alive: boolean }
export type Folders = {
	root: Folder,
	shells: Folder,
	ghosts: Folder,
	debris: Folder,
	blasts: Folder,
	emitters: Folder,
	labels: Folder,
	scorches: Folder,
	tunnels: Folder,
	wind: Folder,
}

local FX = SceneryConfig.Fx

local FxArena = {
	active = false,
	origin = Vector3.zero,
	heights = {} :: Terrain.Heights,
	tankSpots = {} :: { [number]: TankSpot },
	wind = 0,
	slowUntil = 0,
	-- Where each tank's barrel ends right now (world space), registered by whoever draws that tank.
	muzzles = {} :: { [number]: () -> Vector3? },
	-- Tanks whose skin has its own jaws, registered with the muzzles: `sneeze(windup)` opens the mouth slowly for the
	-- wind-up and snaps it wide at the end, so a dragon-head weapon uses the tank's head instead of a model.
	heads = {} :: { [number]: { has: () -> boolean, sneeze: (windup: number) -> () } },
	-- Shot time runs at this rate: the lobby range plays shots slower so they can be read; matches keep 1.
	timeScale = 1,
	lastShooter = 0,
	-- Explosion ids for shooters that are not players, such as the lobby range's demo tank.
	explosionFor = {} :: { [number]: string },
	rng = Random.new(),
	quality = { low = false, countScale = 1 } :: FxQuality.Profile,
	folders = nil :: Folders?,
	grassColor = FX.Debris.Colors[#FX.Debris.Colors],
	-- Painted-grass maps skip blast scorch tiles, which read as black blocks against the art.
	scorches = true,
}

local clockReal = os.clock()
local clockShot = 0

-- Seconds of shot time, which advances at timeScale. Use it for anything that follows a shot's timeline.
function FxArena.Clock(): number
	local now = os.clock()
	clockShot += (now - clockReal) * FxArena.timeScale
	clockReal = now
	return clockShot
end

function FxArena.SetTimeScale(scale: number)
	FxArena.Clock()
	FxArena.timeScale = math.max(scale, 0.05)
end

-- Real seconds until `seconds` of shot time have passed.
function FxArena.Real(seconds: number): number
	return seconds / FxArena.timeScale
end

function FxArena.World(x: number, y: number, z: number): Vector3
	return FxArena.origin + Vector3.new(x, y, z)
end

function FxArena.Pick<T>(list: { T }): T
	return list[FxArena.rng:NextInteger(1, #list)]
end

function FxArena.Count(count: number): number
	return FxQuality.Count(FxArena.quality, count)
end

function FxArena.StyleOf(weaponId: any): Style
	local key = if type(weaponId) == "string" and FX.Weapons[weaponId] then weaponId else FX.DefaultWeapon
	return FX.Weapons[key]
end

function FxArena.SamplePosition(samples: { { number } }, index: number): Vector3
	local low = math.clamp(math.floor(index), 1, #samples)
	local high = math.min(low + 1, #samples)
	local t = math.clamp(index - low, 0, 1)
	local a, b = samples[low], samples[high]
	return FxArena.World(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, 0)
end

-- Full-size goals (ArenaScale) for a part's or model's CFrame, Position and Size, an attachment's, or a light's
-- Range, converted to what is drawn.
local function drawnGoal(instance: Instance, goal: { [string]: any }): { [string]: any }
	if ArenaScale.scale == 1 then
		return goal
	end
	local drawn = table.clone(goal)
	local attached = instance:IsA("Attachment")
	for key, value in goal do
		if key == "CFrame" and typeof(value) == "CFrame" then
			drawn[key] = if attached then value.Rotation + ArenaScale.Vector(value.Position) else ArenaScale.OutFrame(value)
		elseif key == "Position" and typeof(value) == "Vector3" then
			drawn[key] = if attached then ArenaScale.Vector(value) else ArenaScale.Out(value)
		elseif key == "Size" and typeof(value) == "Vector3" then
			drawn[key] = ArenaScale.Vector(value)
		elseif key == "Range" and type(value) == "number" then
			drawn[key] = ArenaScale.Studs(value)
		end
	end
	return drawn
end

function FxArena.Tween(
	instance: Instance,
	seconds: number,
	goal: { [string]: any },
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?,
	delay: number?
)
	local info = TweenInfo.new(
		seconds,
		style or Enum.EasingStyle.Quad,
		direction or Enum.EasingDirection.Out,
		0,
		false,
		delay or 0
	)
	TweenService:Create(instance, info, drawnGoal(instance, goal)):Play()
end

function FxArena.Fade(from: number, to: number): NumberSequence
	return NumberSequence.new({ NumberSequenceKeypoint.new(0, from), NumberSequenceKeypoint.new(1, to) })
end

return FxArena
