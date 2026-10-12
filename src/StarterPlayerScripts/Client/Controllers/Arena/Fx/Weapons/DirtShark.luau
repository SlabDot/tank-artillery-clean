--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Terrain = require(ReplicatedStorage.Shared.Util.Match.Terrain)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))
local FxTunnels = require(script.Parent.Parent:WaitForChild("FxTunnels"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))

local TEAL = Color3.fromRGB(60, 196, 200)
local TEAL_LIGHT = Color3.fromRGB(150, 236, 236)
local DIRT = { Color3.fromRGB(122, 90, 60), Color3.fromRGB(96, 70, 46), Color3.fromRGB(150, 116, 80) }
local FIN_SIZE = Vector3.new(0.35, 2.2, 2.4)
local RIDGE_SIZE = Vector3.new(3.6, 1.3, 2.6)
local SPRAY_EVERY = 0.08
local SPRAY_COUNT = 3
local SPRAY_SPEED = 12
local SPRAY_LIFE = 0.6
local LUNGE_SIZE = 4
local LUNGE_RISE = 6
local LUNGE_SECONDS = 0.35
local ERUPT_DIRT = 16
local ERUPT_TEAL = 8
local ERUPT_SPEED = 34
local ERUPT_LIFE = 1.1
local FLASH_SECONDS = 0.3
local TUNNEL_RADIUS = WeaponConfig.Weapons.DirtShark.tune.tunnel
local SWIM_EVERY = 0.6

local Kit: FxKitTypes.Kit = {}

local function surfaceAt(position: Vector3): number
	return Terrain.HeightAt(FxArena.heights, position.X - FxArena.origin.X)
end

-- The shark leaps out of the ground nose up, then is gone in the eruption.
local function lunge(position: Vector3, dir: number)
	local folder = FxDraw.Folder()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local models = assets and assets:FindFirstChild("WeaponModels")
	local source = models and models:FindFirstChild("DirtShark")
	if not folder or not source or not source:IsA("Model") then
		return
	end
	local shark = source:Clone()
	local extents = shark:GetExtentsSize()
	shark:ScaleTo(LUNGE_SIZE / math.max(extents.X, extents.Y, extents.Z, 0.1))
	shark.Parent = folder
	local facing = if dir < 0 then CFrame.Angles(0, math.pi, 0) else CFrame.identity
	local tilt = CFrame.Angles(0, 0, math.rad(60))
	local started = os.clock()
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function()
		local t = (os.clock() - started) / LUNGE_SECONDS
		if t >= 1 or not shark.Parent then
			if connection then
				connection:Disconnect()
			end
			shark:Destroy()
			return
		end
		shark:PivotTo(CFrame.new(position + Vector3.new(0, LUNGE_RISE * math.sin(t * math.pi / 2), 0)) * facing * tilt)
	end)
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	return if info.kind == "Burrow" then { spin = 0, trail = false, emitters = false } else nil
end

-- A fin and a ridge of dirt ride the surface above it, while below the shark swims through the tunnel it digs, seen in
-- the ground's cross-section.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local folder = FxDraw.Folder()
	if info.kind ~= "Burrow" or not folder then
		return nil
	end
	local first, last = info.samples[1], info.samples[#info.samples]
	local dir = if last[1] < first[1] then -1 else 1
	local start = FxArena.SamplePosition(info.samples, 1)
	local finTurn = CFrame.Angles(0, -dir * math.pi / 2, 0)
	local fin = SceneryParts.Wedge("SharkFin", FIN_SIZE, TEAL, CFrame.new(start) * finTurn, folder)
	local ridge = SceneryParts.Blob("SharkRidge", RIDGE_SIZE, DIRT[1], CFrame.new(start), folder)
	local facing = if dir < 0 then CFrame.Angles(0, math.pi, 0) else CFrame.identity
	local dig = FxTunnels.Start(first[1], first[2], TUNNEL_RADIUS)
	local front: number? = nil
	local nextSpray = 0
	local nextSwim: number? = nil
	local lastPosition = start
	return {
		Step = function(elapsed: number, position: Vector3, body: Model?)
			local at = position - FxArena.origin
			FxTunnels.Grow(dig, at.X, at.Y)
			if body then
				front = front or FxTunnels.BodyZ(body)
				body:PivotTo(CFrame.new(position + Vector3.new(0, 0, front or 0)) * facing)
			end
			local top = Vector3.new(position.X, FxArena.origin.Y + surfaceAt(position), position.Z)
			fin.CFrame = CFrame.new(top + Vector3.new(0, FIN_SIZE.Y / 2, 0)) * finTurn
			ridge.CFrame = CFrame.new(top)
			lastPosition = top
			if not nextSwim then
				nextSwim = elapsed + SWIM_EVERY / 2
				FxSound.Cue(info.weaponId, "Dive", top)
			elseif elapsed >= nextSwim then
				nextSwim = elapsed + SWIM_EVERY
				FxSound.Cue(info.weaponId, "Swim", top)
			end
			if elapsed >= nextSpray then
				nextSpray = elapsed + SPRAY_EVERY
				FxDraw.Spray(top, SPRAY_COUNT, DIRT, SPRAY_SPEED, false, SPRAY_LIFE)
			end
		end,
		Finish = function(position: Vector3)
			local at = position - FxArena.origin
			FxTunnels.Grow(dig, at.X, at.Y)
			fin:Destroy()
			ridge:Destroy()
			lunge(lastPosition, dir)
			FxSound.Cue(info.weaponId, "Leap", lastPosition)
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	FxDraw.Spray(center, ERUPT_DIRT, DIRT, ERUPT_SPEED, false, ERUPT_LIFE)
	FxDraw.Spray(center, ERUPT_TEAL, { TEAL, TEAL_LIGHT }, ERUPT_SPEED, true, ERUPT_LIFE * 0.6)
	local flash = FxBlasts.GlowBall(center, radius * 0.5, TEAL, FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius * 1.4, Transparency = 1 })
	end
end

return Kit
