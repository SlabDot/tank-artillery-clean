--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ArenaScale = require("../Fx/ArenaScale")
local SkinFlair = require("./SkinFlair")

local ASSETS = "Assets"
local MODELS = "TankModels"
local MESH_NAME = "Mesh"
local TRACK_PART = "LeftWheel"
local JOINT_PART = "HeadCannon"
local TURRET_PART = "Head"
local CANNON_PART = "Cannon"
-- An Attachment authored at the barrel's opening, inside the Cannon part.
local MUZZLE_POINT = "Muzzle"

local CHAR_COLOR = Color3.fromRGB(38, 33, 31)
local SMOKE_COLOR = Color3.fromRGB(78, 74, 72)

local TRACK_FILL = 1.1
-- The tag and quip bubble were laid out against the old hull, which sat this far below the turret top.
local HULL_BELOW_TOP = 2.55 * TankConfig.Scale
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

-- A tank killed on screen shudders and flashes until the kill boom (FxBlasts.KillBoom), then chars: the hull
-- jolts up, the turret is blown off in a backflip and lands askew on the wreck, and the wreck burns a while.
local BOOM_DELAY = SceneryConfig.Fx.Kill.BoomDelay
local FLASH_TRANSPARENCY = 0.15
local OUTLINE_TRANSPARENCY = 0.1
local FLASH_STEP = 0.06
local SHUDDER_STUDS = 0.22
local SHUDDER_SPEED = 75
local JOLT_HEIGHT = 1.3
local JOLT_SECONDS = 0.4
local TOSS_HEIGHT = 6.5
local TOSS_SECONDS = 0.75
local TOSS_TURNS = 1
local BOUNCE_HEIGHT = 0.7
local BOUNCE_SECONDS = 0.22
local TURRET_SLIDE = -0.7
local TURRET_SINK = -0.15
local TURRET_TILT = math.rad(10)
local FLAME_PUFFS = 5
local FLAME_RATE = 1.6
local FLAME_RISE = 2.8
local FLAME_SIZE = 2.2
local FLAME_SPREAD = 0.7
local FLAME_HOT = Color3.fromRGB(255, 214, 90)
local FLAME_COOL = Color3.fromRGB(235, 70, 30)
local BURN_SECONDS = 5
local BURN_FADE = 1.5
-- A jump in recoil this big is a new shot.
local SHOT_RECOIL = 0.05

type Kind = "root" | "body" | "turret" | "joint" | "cannon" | "wheel"
type Look = "alive" | "flash" | "charred"
type Rig = { part: BasePart, offset: CFrame, kind: Kind, color: Color3, material: Enum.Material }

export type Model = {
	instance: Model,
	world: WorldRoot,
	hull: BasePart,
	origin: CFrame,
	skinId: string,
	trackStuds: number,
	recoil: number,
	rig: { Rig },
	parts: { BasePart },
	cframes: { CFrame },
	joint: Vector3,
	jointPart: BasePart?,
	cannon: BasePart?,
	-- Drawn shrunk through ArenaScale (TankModel.InArena); every pose and measure stays full size.
	inArena: boolean,
	restPitch: number,
	top: number,
	smoke: { BasePart },
	flames: { BasePart },
	phase: number,
	wrecked: boolean?,
	posed: boolean,
	diedAt: number?,
	look: Look?,
	flash: Highlight?,
	-- Which side the tank is on, drawn as its outline (TankModel.SetOutline); nil draws none.
	outline: Color3?,
	burning: boolean,
	lastX: number?,
	lastTime: number,
	spin: number,
	lean: number,
	flair: SkinFlair.State?,
	recoilSeen: number,
	firedAt: number?,
}

local TankModel = {}

local log = Log.new("TankModel")

-- An arena tank's track length, matching TankConfig.BodySize.
TankModel.TrackStuds = TankConfig.BodySize.X * TRACK_FILL

local function template(skinId: string): Model?
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local models = assets and assets:FindFirstChild(MODELS)
	local found = models and (models:FindFirstChild(skinId) or models:FindFirstChild(SkinConfig.Default))
	if found and found:IsA("Model") then
		return found
	end
	log:WarnOnce(
		`{MODELS}.{skinId}`,
		"ReplicatedStorage.%s.%s.%s and the default %s Model are missing; the tank is drawn without a model",
		ASSETS,
		MODELS,
		skinId,
		SkinConfig.Default
	)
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

local function kindOf(part: BasePart, joint: Instance?, turret: Instance?): Kind
	if part == joint then
		return "joint"
	elseif joint and part:IsDescendantOf(joint) then
		return "cannon"
	elseif turret and (part == turret or part:IsDescendantOf(turret)) then
		return "turret"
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
	local turret = mesh:FindFirstChild(TURRET_PART, true)
	for _, part in mesh:GetDescendants() do
		if part:IsA("BasePart") then
			local kind = kindOf(part, joint, turret)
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
	model.jointPart = if joint and joint:IsA("BasePart") then joint else nil
	model.cannon = if cannon and cannon:IsA("BasePart") then cannon else nil
	-- The barrel's rest pitch is read toward its Muzzle when it has one: a head-shaped cannon (the Dragon) has its part's
	-- centre well above the line shots leave along, and aiming from that would point the head into the ground.
	local point = cannon and cannon:FindFirstChild(MUZZLE_POINT)
	local tip = if point and point:IsA("Attachment")
		then point.WorldPosition
		elseif cannon and cannon:IsA("BasePart") then cannon.Position
		else model.joint
	local reach = tip - model.joint
	model.restPitch = if reach.Magnitude > 0.5 then math.atan2(reach.Y, reach.X) else 0
	local box, size = mesh:GetBoundingBox()
	model.top = box.Position.Y + size.Y / 2
	model.flair = SkinFlair.Rig(skinId, model.rig)
	if model.inArena then
		ArenaScale.Fit(mesh)
	end
	mesh.Parent = model.instance
end

local function hide(parts: { BasePart })
	for _, part in parts do
		part.Transparency = 1
	end
end

-- One Highlight per tank carries both its side outline and the white hit flash: two on one model fight over it.
-- The skins take their colour from the mesh art, so a white part colour would not show; a highlight does.
local function applyHighlight(model: Model)
	local flashing = model.look == "flash"
	local outline = model.outline
	local highlight = model.flash
	if not flashing and not outline then
		if highlight then
			highlight.Enabled = false
		end
		return
	end
	if not highlight then
		local made = Instance.new("Highlight")
		made.FillColor = Color3.new(1, 1, 1)
		made.DepthMode = Enum.HighlightDepthMode.Occluded
		made.Parent = model.instance
		model.flash, highlight = made, made
	end
	assert(highlight)
	highlight.Enabled = true
	highlight.FillTransparency = if flashing then FLASH_TRANSPARENCY else 1
	highlight.OutlineColor = outline or Color3.new(1, 1, 1)
	highlight.OutlineTransparency = if outline then OUTLINE_TRANSPARENCY else 1
end

local function paint(model: Model, look: Look)
	if model.look == look then
		return
	end
	model.look = look
	local charred = look == "charred"
	for _, rig in model.rig do
		rig.part.Color = if charred then rig.color:Lerp(CHAR_COLOR, CHAR_BLEND) else rig.color
		local glowing = rig.material == Enum.Material.Neon
		rig.part.Material = if charred and glowing then Enum.Material.SmoothPlastic else rig.material
	end
	if not charred then
		hide(model.smoke)
	end
	applyHighlight(model)
end

function TankModel.SetOutline(model: Model, color: Color3?)
	if model.outline == color then
		return
	end
	model.outline = color
	applyHighlight(model)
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
	local flames: { BasePart } = {}
	for _ = 1, FLAME_PUFFS do
		local flame = makeBall("Flame", instance)
		flame.Material = Enum.Material.Neon
		table.insert(flames, flame)
	end

	-- A tank can live in a ViewportFrame's WorldModel as well as in the Workspace; it is moved through its own world.
	local world = if parent:IsA("WorldRoot") then parent else parent:FindFirstAncestorWhichIsA("WorldRoot")
	local model: Model = {
		instance = instance,
		world = world or Workspace,
		hull = hull,
		origin = CFrame.identity,
		skinId = skinId,
		trackStuds = trackStuds or TankModel.TrackStuds,
		recoil = 0,
		rig = {},
		parts = {},
		cframes = {},
		joint = Vector3.zero,
		jointPart = nil,
		cannon = nil,
		inArena = false,
		restPitch = 0,
		top = TankConfig.BodySize.Y,
		smoke = smoke,
		flames = flames,
		phase = math.random() * 10,
		wrecked = nil,
		posed = false,
		diedAt = nil,
		look = nil,
		flash = nil,
		burning = false,
		lastX = nil,
		lastTime = os.clock(),
		spin = 0,
		lean = 0,
		flair = nil,
		recoilSeen = 0,
		firedAt = nil,
	}
	rigMesh(model, skinId)
	paint(model, "alive")
	instance.Parent = parent
	return model
end

-- Plays a head weapon's wind-up and sneeze on the skin's own jaws; false when the skin has none.
function TankModel.HasHead(model: Model): boolean
	local flair = model.flair
	return flair ~= nil and SkinFlair.HasJaw(flair)
end

function TankModel.Sneeze(model: Model, windup: number)
	local flair = model.flair
	if flair then
		SkinFlair.Sneeze(flair, os.clock(), windup)
	end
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
	local look: Look = model.look or "alive"
	model.look = nil
	paint(model, look)
end

-- Fades the tank out over `seconds`: its player left, so it goes off the field rather than being destroyed.
function TankModel.Vanish(model: Model, seconds: number)
	local fade = TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for _, part in model.instance:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 then
			TweenService:Create(part, fade, { Transparency = 1 }):Play()
		end
	end
	if model.flash then
		model.flash.Enabled = false
	end
end

-- Draws the tank in the arena, shrunk through ArenaScale.
function TankModel.InArena(model: Model)
	model.inArena = true
	local mesh = model.instance:FindFirstChild(MESH_NAME)
	if mesh then
		ArenaScale.Fit(mesh)
	end
end

local function drawnPoint(model: Model, at: Vector3): Vector3
	return if model.inArena then ArenaScale.Out(at) else at
end

local function drawnSize(model: Model, size: Vector3): Vector3
	return if model.inArena then ArenaScale.Vector(size) else size
end

local function poseSmoke(model: Model, top: Vector3, now: number)
	for index, puff in model.smoke do
		local t = (now * SMOKE_RATE + index / SMOKE_PUFFS) % 1
		local drift = math.sin(now * 1.7 + index * 2) * 0.5
		puff.Position = drawnPoint(model, top + Vector3.new(drift + t * 1.2, t * SMOKE_RISE, 0))
		puff.Size = drawnSize(model, Vector3.one * (SMOKE_SIZE_MIN + t * SMOKE_SIZE_GROW))
		puff.Transparency = SMOKE_START_TRANSPARENCY + (1 - SMOKE_START_TRANSPARENCY) * t
	end
end

local function poseFlames(model: Model, top: Vector3, now: number, burnt: number)
	local burning = burnt < BURN_SECONDS
	if not burning then
		if model.burning then
			model.burning = false
			hide(model.flames)
		end
		return
	end
	model.burning = true
	local heat = math.clamp((BURN_SECONDS - burnt) / BURN_FADE, 0, 1)
	for index, flame in model.flames do
		local t = (now * FLAME_RATE + index / FLAME_PUFFS) % 1
		local spread = (index - (FLAME_PUFFS + 1) / 2) * FLAME_SPREAD
		local flicker = math.sin(now * 9 + index * 1.7) * 0.25
		flame.Position = drawnPoint(model, top + Vector3.new(spread + flicker, t * FLAME_RISE, 0))
		flame.Size = drawnSize(model, Vector3.one * FLAME_SIZE * (1 - t * 0.6) * (0.4 + 0.6 * heat))
		flame.Color = FLAME_HOT:Lerp(FLAME_COOL, t)
		flame.Transparency = 1 - (1 - t) * heat
	end
end

-- 0 at both ends and 1 in the middle of a hop; 0 outside it.
local function arc(t: number): number
	return if t <= 0 or t >= 1 then 0 else 4 * t * (1 - t)
end

-- Where the turret sits on the joint `after` seconds past the kill boom: flipping through the air, then askew.
local function turretToss(after: number): CFrame
	if after < 0 then
		return CFrame.identity
	end
	local u = math.min(after / TOSS_SECONDS, 1)
	local lift = arc(u) * TOSS_HEIGHT + arc((after - TOSS_SECONDS) / BOUNCE_SECONDS) * BOUNCE_HEIGHT
	return CFrame.new(TURRET_SLIDE * u, lift + TURRET_SINK * u, 0)
		* CFrame.Angles(0, 0, (TURRET_TILT - math.pi * 2 * TOSS_TURNS) * u)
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
		model.wrecked = wrecked
		-- A tank seen alive dies on screen; one already wrecked when first posed (a resync, the victory stage)
		-- shows as the settled wreck.
		model.diedAt = if wrecked and model.posed then now else nil
	end
	model.posed = true
	local diedAt = model.diedAt
	local died = if not wrecked then -1 elseif diedAt then now - diedAt else math.huge
	local after = if wrecked then died - BOOM_DELAY else -1
	local exploded = after >= 0
	local flashing = wrecked and not exploded and (died // FLASH_STEP) % 2 == 0
	paint(model, if exploded then "charred" elseif flashing then "flash" else "alive")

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
	local shake = if wrecked and not exploded then math.sin(died * SHUDDER_SPEED) * SHUDDER_STUDS else 0
	local jolt = if exploded then arc(after / JOLT_SECONDS) * JOLT_HEIGHT else 0
	local slumped = if exploded then math.min(after / JOLT_SECONDS, 1) else 0
	local slump = model.lean + (WRECK_SLUMP - model.lean) * slumped
	local body = root * CFrame.new(shake, bob + jolt, 0) * CFrame.Angles(0, 0, slump)

	local localAngle = if exploded
		then WRECK_DROOP
		elseif facing == 1 then angle - math.deg(tilt)
		else 180 - angle + math.deg(tilt)
	local tossed = body * CFrame.new(model.joint) * turretToss(after)
	local turretFrame = tossed * CFrame.new(-model.joint)
	local aim = tossed * CFrame.Angles(0, 0, math.rad(localAngle))
	local unaim = CFrame.Angles(0, 0, -model.restPitch) * CFrame.new(-model.joint)
	local jointFrame = aim * unaim
	local cannonFrame = aim * CFrame.new(-model.recoil, 0, 0) * unaim

	local fired = model.recoil > model.recoilSeen + SHOT_RECOIL and not wrecked
	model.recoilSeen = model.recoil
	if fired then
		model.firedAt = now
	end
	local flair = model.flair
	local deltas = if flair then flair.deltas else nil
	if flair then
		SkinFlair.Step(flair, now, model.firedAt, not exploded)
	end

	local spin = CFrame.Angles(0, 0, model.spin)
	for index, rig in model.rig do
		local kind = rig.kind
		local offset = if deltas and deltas[index] then deltas[index] * rig.offset else rig.offset
		model.cframes[index] = if kind == "root"
			then root * offset
			elseif kind == "wheel" then root * CFrame.new(offset.Position) * spin * offset.Rotation
			elseif kind == "turret" then turretFrame * offset
			elseif kind == "joint" then jointFrame * offset
			elseif kind == "cannon" then cannonFrame * offset
			else body * offset
		if model.inArena then
			model.cframes[index] = ArenaScale.OutFrame(model.cframes[index])
		end
	end
	model.world:BulkMoveTo(model.parts, model.cframes, Enum.BulkMoveMode.FireCFrameChanged)
	local hull = body * CFrame.new(0, model.top - HULL_BELOW_TOP, 0)
	model.hull.CFrame = if model.inArena then ArenaScale.OutFrame(hull) else hull
	-- A tank in a ViewportFrame's world has no arena effects to throw.
	if fired and flair and model.world == Workspace then
		SkinFlair.Fire(flair, TankModel.Muzzle(model))
	end

	if exploded then
		poseSmoke(model, (body * CFrame.new(0, model.top, 0)).Position, now)
		poseFlames(model, (body * CFrame.new(0, model.joint.Y, 0)).Position, now, after)
	elseif model.burning then
		model.burning = false
		hide(model.flames)
	end
end

local function drawnMuzzle(model: Model): (Vector3?, Vector3?)
	local cannon, joint = model.cannon, model.jointPart
	if not cannon then
		return nil, nil
	end
	local point = cannon:FindFirstChild(MUZZLE_POINT)
	if point and point:IsA("Attachment") then
		local from = if joint then joint.Position else cannon.Position
		local direction = point.WorldPosition - from
		return point.WorldPosition, if direction.Magnitude > 0 then direction.Unit else nil
	end
	local size = cannon.Size
	local axis = if size.X >= size.Y and size.X >= size.Z
		then Vector3.xAxis
		elseif size.Y >= size.Z then Vector3.yAxis
		else Vector3.zAxis
	local half = axis * size / 2
	local a, b = cannon.CFrame:PointToWorldSpace(half), cannon.CFrame:PointToWorldSpace(-half)
	local from = if joint then joint.Position else cannon.Position
	local tip = if (a - from).Magnitude >= (b - from).Magnitude then a else b
	local direction = tip - from
	return tip, if direction.Magnitude > 0 then direction.Unit else nil
end

-- Where the barrel ends (full size) and the way it points, as last posed: the skin's Muzzle attachment, or failing
-- that the end of the cannon's long axis farthest from its joint.
function TankModel.Muzzle(model: Model): (Vector3?, Vector3?)
	local tip, direction = drawnMuzzle(model)
	if tip and model.inArena then
		tip = ArenaScale.In(tip)
	end
	return tip, direction
end

return TankModel
