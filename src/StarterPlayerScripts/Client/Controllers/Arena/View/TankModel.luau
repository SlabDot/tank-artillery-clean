--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)

local ASSETS = "Assets"
local MODELS = "TankModels"
local MESH_NAME = "Mesh"
local TRACK_PART = "LeftWheel"
local JOINT_PART = "HeadCannon"
local CANNON_PART = "Cannon"

local CHAR_COLOR = Color3.fromRGB(38, 33, 31)
local SMOKE_COLOR = Color3.fromRGB(78, 74, 72)

local TRACK_FILL = 1.1
-- The tag and quip bubble were laid out against the old hull, which sat this far below the turret top.
local HULL_BELOW_TOP = 2.55
local MAX_TILT = math.rad(28)
local WRECK_DROOP = -20
local WRECK_SLUMP = math.rad(-6)
local BOB_HEIGHT = 0.07
local BOB_SPEED = 3.2
local LEAN_PER_SPEED = 0.012
local MAX_LEAN = math.rad(5)
local LEAN_RESPONSE = 8
local WHEEL_RADIUS = 0.65
local MAX_WHEEL_STEP = 5
local SMOKE_PUFFS = 3
local SMOKE_RATE = 0.45
local SMOKE_RISE = 5
local SMOKE_SIZE_MIN = 0.8
local SMOKE_SIZE_GROW = 2.2
local SMOKE_START_TRANSPARENCY = 0.25
local CHAR_BLEND = 0.8

type Kind = "root" | "body" | "joint" | "cannon" | "wheel"
type Rig = { part: BasePart, offset: CFrame, kind: Kind, color: Color3, material: Enum.Material }

export type Model = {
	instance: Model,
	hull: BasePart,
	origin: CFrame,
	skinId: string,
	trackStuds: number,
	recoil: number,
	rig: { Rig },
	parts: { BasePart },
	cframes: { CFrame },
	joint: Vector3,
	restPitch: number,
	top: number,
	smoke: { BasePart },
	phase: number,
	wrecked: boolean?,
	lastX: number?,
	lastTime: number,
	spin: number,
	lean: number,
}

local TankModel = {}

local function template(skinId: string): Model?
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local models = assets and assets:FindFirstChild(MODELS)
	local found = models and (models:FindFirstChild(skinId) or models:FindFirstChild(SkinConfig.Default))
	if found and found:IsA("Model") then
		return found
	end
	warn(`[TankModel] ReplicatedStorage.{ASSETS}.{MODELS}.{skinId} is missing`)
	return nil
end

local function makeBall(name: string, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one
	part.Parent = parent
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	return part
end

local function kindOf(part: BasePart, joint: Instance?): Kind
	if part == joint then
		return "joint"
	elseif joint and part:IsDescendantOf(joint) then
		return "cannon"
	elseif string.match(part.Name, "Wheel%d+$") then
		return "wheel"
	elseif string.find(part.Name, "Wheel", 1, true) then
		return "root"
	end
	return "body"
end

-- The authored model's pivot is the bottom centre of the tracks with the cannon along +X (docs/WORLD.md).
local function rigMesh(model: Model, skinId: string)
	model.skinId = skinId
	table.clear(model.rig)
	table.clear(model.parts)
	table.clear(model.cframes)
	local source = template(skinId)
	if not source then
		return
	end
	local mesh = source:Clone()
	mesh.Name = MESH_NAME
	local track = mesh:FindFirstChild(TRACK_PART, true)
	local length = if track and track:IsA("BasePart") then track.Size.X else mesh:GetExtentsSize().X
	mesh:ScaleTo(model.trackStuds / length)
	mesh:PivotTo(CFrame.identity)

	local joint = mesh:FindFirstChild(JOINT_PART, true)
	local cannon = mesh:FindFirstChild(CANNON_PART, true)
	for _, part in mesh:GetDescendants() do
		if part:IsA("BasePart") then
			local kind = kindOf(part, joint)
			table.insert(model.rig, {
				part = part,
				offset = part.CFrame,
				kind = kind,
				color = part.Color,
				material = part.Material,
			})
			table.insert(model.parts, part)
			table.insert(model.cframes, part.CFrame)
		end
	end
	model.joint = if joint and joint:IsA("BasePart") then joint.Position else Vector3.zero
	local reach = if cannon and cannon:IsA("BasePart") then cannon.Position - model.joint else Vector3.zero
	model.restPitch = if reach.Magnitude > 0.5 then math.atan2(reach.Y, reach.X) else 0
	local box, size = mesh:GetBoundingBox()
	model.top = box.Position.Y + size.Y / 2
	mesh.Parent = model.instance
end

local function applyState(model: Model, wrecked: boolean)
	model.wrecked = wrecked
	for _, rig in model.rig do
		rig.part.Color = if wrecked then rig.color:Lerp(CHAR_COLOR, CHAR_BLEND) else rig.color
		local glowing = rig.material == Enum.Material.Neon
		rig.part.Material = if wrecked and glowing then Enum.Material.SmoothPlastic else rig.material
	end
	for _, puff in model.smoke do
		puff.Transparency = 1
	end
end

-- `trackStuds` sizes the tank by its track length; the arena default matches TankConfig.BodySize.
function TankModel.Build(skinId: string, parent: Instance, name: string, trackStuds: number?): Model
	local instance = Instance.new("Model")
	instance.Name = name
	local hull = Instance.new("Part")
	hull.Name = "Hull"
	hull.Anchored = true
	hull.CanCollide = false
	hull.CanQuery = false
	hull.CanTouch = false
	hull.Transparency = 1
	hull.Size = Vector3.one
	hull.Parent = instance
	local smoke: { BasePart } = {}
	for _ = 1, SMOKE_PUFFS do
		local puff = makeBall("Smoke", instance)
		puff.Color = SMOKE_COLOR
		table.insert(smoke, puff)
	end

	local model: Model = {
		instance = instance,
		hull = hull,
		origin = CFrame.identity,
		skinId = skinId,
		trackStuds = trackStuds or TankConfig.BodySize.X * TRACK_FILL,
		recoil = 0,
		rig = {},
		parts = {},
		cframes = {},
		joint = Vector3.zero,
		restPitch = 0,
		top = TankConfig.BodySize.Y,
		smoke = smoke,
		phase = math.random() * 10,
		wrecked = nil,
		lastX = nil,
		lastTime = os.clock(),
		spin = 0,
		lean = 0,
	}
	rigMesh(model, skinId)
	applyState(model, false)
	instance.Parent = parent
	return model
end

function TankModel.SetSkin(model: Model, skinId: string)
	if model.skinId == skinId then
		return
	end
	local old = model.instance:FindFirstChild(MESH_NAME)
	if old then
		old:Destroy()
	end
	rigMesh(model, skinId)
	applyState(model, model.wrecked == true)
end

local function poseSmoke(model: Model, top: Vector3, now: number)
	for index, puff in model.smoke do
		local t = (now * SMOKE_RATE + index / SMOKE_PUFFS) % 1
		local drift = math.sin(now * 1.7 + index * 2) * 0.5
		puff.Position = top + Vector3.new(drift + t * 1.2, t * SMOKE_RISE, 0)
		puff.Size = Vector3.one * (SMOKE_SIZE_MIN + t * SMOKE_SIZE_GROW)
		puff.Transparency = SMOKE_START_TRANSPARENCY + (1 - SMOKE_START_TRANSPARENCY) * t
	end
end

-- The body follows the ground and turns to face the aim; the cannon keeps its world angle so aim reads the
-- same on a slope. `model.recoil` pushes the barrel back along its own axis; `model.origin` places the whole
-- pose (the arena leaves it at identity, the lobby stands the tank on its marker).
function TankModel.Pose(
	model: Model,
	base: Vector3,
	groundLeft: number,
	groundRight: number,
	angle: number,
	wrecked: boolean
)
	local now = os.clock()
	local dt = math.clamp(now - model.lastTime, 0, 0.1)
	model.lastTime = now
	if model.wrecked ~= wrecked then
		applyState(model, wrecked)
	end

	local facing = if angle > 90 then -1 else 1
	local dx = base.X - (model.lastX or base.X)
	model.lastX = base.X
	if math.abs(dx) > MAX_WHEEL_STEP then
		dx = 0
	end
	local forward = dx * facing
	model.spin -= forward / WHEEL_RADIUS
	local speed = if dt > 0 then forward / dt else 0
	local leanTarget = math.clamp(speed * LEAN_PER_SPEED, -MAX_LEAN, MAX_LEAN)
	model.lean += (leanTarget - model.lean) * (1 - math.exp(-LEAN_RESPONSE * dt))

	local tilt = math.clamp(math.atan2(groundRight - groundLeft, TankConfig.BodySize.X), -MAX_TILT, MAX_TILT)
	local flip = if facing == 1 then CFrame.identity else CFrame.Angles(0, math.pi, 0)
	local root = model.origin * CFrame.new(base) * CFrame.Angles(0, 0, tilt) * flip
	local bob = if wrecked then 0 else math.sin(now * BOB_SPEED + model.phase) * BOB_HEIGHT
	local slump = if wrecked then WRECK_SLUMP else model.lean
	local body = root * CFrame.new(0, bob, 0) * CFrame.Angles(0, 0, slump)

	local localAngle = if wrecked
		then WRECK_DROOP
		elseif facing == 1 then angle - math.deg(tilt)
		else 180 - angle + math.deg(tilt)
	local aim = body * CFrame.new(model.joint) * CFrame.Angles(0, 0, math.rad(localAngle))
	local unaim = CFrame.Angles(0, 0, -model.restPitch) * CFrame.new(-model.joint)
	local jointFrame = aim * unaim
	local cannonFrame = aim * CFrame.new(-model.recoil, 0, 0) * unaim

	local spin = CFrame.Angles(0, 0, model.spin)
	for index, rig in model.rig do
		local kind, offset = rig.kind, rig.offset
		model.cframes[index] = if kind == "root"
			then root * offset
			elseif kind == "wheel" then root * CFrame.new(offset.Position) * spin * offset.Rotation
			elseif kind == "joint" then jointFrame * offset
			elseif kind == "cannon" then cannonFrame * offset
			else body * offset
	end
	Workspace:BulkMoveTo(model.parts, model.cframes, Enum.BulkMoveMode.FireCFrameChanged)
	model.hull.CFrame = body * CFrame.new(0, model.top - HULL_BELOW_TOP, 0)

	if wrecked then
		poseSmoke(model, (body * CFrame.new(0, model.top, 0)).Position, now)
	end
end

return TankModel
