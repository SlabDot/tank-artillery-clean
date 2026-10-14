--!strict
local ContentProvider = game:GetService("ContentProvider")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponRangeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponRangeConfig")
local Maps = require("@game/ReplicatedStorage/Shared/Util/Match/Maps")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TankModel = require("../../Arena/View/TankModel")
local GaragePad = require("./GaragePad")
local RangeGround = require("./RangeGround")
local RangeSun = require("./RangeSun")
local FxArena = require("../../Arena/Fx/FxArena")
local FxCamera = require("../../Arena/Fx/FxCamera")

local RequestWeaponPreview = Packet("RequestWeaponPreview")
local WeaponPreview = Packet("WeaponPreview")
local RoundState = Packet("RoundState")

local RANGE = WeaponRangeConfig
local SHOWCASE = WeaponRangeConfig.Showcase
local PAD = SHOWCASE.Pad
-- The right stick turns the showcase on a gamepad, this many degrees a second when pushed all the way.
local PAD_SPIN_DEGREES = 220
local PAD_DEADZONE = 0.2
local SKIN_ATTRIBUTE = "SkinId"
local CAMERA_FOV_ATTRIBUTE = "CameraFov"
local CAMERA_BIND = "WeaponRangeCamera"
local VIEW_NAME = "WeaponRangeView"
local HALF_BODY = TankConfig.BodySize.X / 2
-- The Explosions preview fires this weapon's shot at the dummy, then sets off the explosion in place of its blast.
local EXPLOSION_WEAPON = WeaponConfig.Default
local CORNERS: { Vector3 } = {}
for _, x in { -1, 1 } do
	for _, y in { -1, 1 } do
		for _, z in { -1, 1 } do
			table.insert(CORNERS, Vector3.new(x, y, z))
		end
	end
end
-- The camera never travels between the lobby and the range in view: it cuts while the window's `doors` are shut,
-- and they slide open a beat later, like the match transition's doors.
local CUT_SECONDS = 0.001
local DOORS_HOLD = 0.15
local DOORS_SECONDS = 0.45
-- The range window is half the screen's height, so an emote pops at this share of its match size, kept in frame.
local EMOTE_SCALE = 0.55
local EMOTE_HEADROOM = 4
local SOUND_FOLDER = "SoundEffects"
-- Variety's balls, one preview timeline each after the party pack's (variant 0, WeaponPreviewService).
local VARIETY_LOOKS = 4

type Timeline = { [string]: any }
type RangeTank = {
	model: TankModel.Model,
	x: number,
	y: number,
	shownX: number,
	shownY: number,
	angle: number,
	alive: boolean,
	recoilAt: number?,
	knock: number,
	knockAt: number,
	flash: Highlight?,
}
type Shot = {
	from: CFrame,
	to: CFrame,
	fromFov: number,
	toFov: number,
	startedAt: number,
	seconds: number,
	focus: Vector3,
	weightFrom: number,
	weightTo: number,
}
type FocusHome = { effect: DepthOfFieldEffect, distance: number, radius: number, far: number, near: number }
type Region = { Left: number, Right: number, Top: number, Bottom: number }
type Showcase = {
	yaw: number,
	goal: number,
	dragging: boolean,
	lastX: number,
	touchedAt: number,
	swapAt: number?,
	-- The skin that drives in, put on once the old tank is out of shot.
	nextSkin: string?,
	-- How far along the strip the tank has driven from its spot (right is positive), and where and at what angle the
	-- current drive out started.
	driveX: number,
	driveFrom: number,
	yawFrom: number,
	-- The skin the camera was last fitted to; skins differ in size, so each is framed from its own parts.
	framedSkin: string?,
	cut: boolean,
}
type Stage = {
	folder: Folder,
	origin: Vector3,
	view: BasePart,
	ground: RangeGround.Ground,
	pad: GaragePad.Pad,
	shooter: RangeTank,
	target: RangeTank,
	-- Further dummies a weapon's preview needs (a chain to jump to, a row to pierce), by userId.
	extras: { [number]: RangeTank },
	fxId: number,
}

local WeaponRangeController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local stageJanitor = Janitor.new()
local timelines: { [string]: Timeline } = {}
local stage: Stage? = nil
local owner: string? = nil
local window: GuiObject? = nil
local doorsToken = 0
local wantedId: string? = nil
local stickerId: string? = nil
local lastTimeline: Timeline? = nil
local loopToken = 0
local inMatch = false
local shot: Shot? = nil
local homeFov: number? = nil
local focusHome: FocusHome? = nil
local focusWeight = 0
local showcase: Showcase? = nil
-- Leaving the showcase, the shooter turns back side-on from this angle instead of snapping.
local unturn: { yaw: number, at: number }? = nil
local reframeShowcase: (current: Stage, show: Showcase) -> ()

-- Waits until `instances` have downloaded or `seconds` pass, whichever is first.
local function preloadWithin(instances: { Instance }, seconds: number)
	if #instances == 0 then
		return
	end
	local thread = coroutine.running()
	local resumed = false
	local function finish()
		if not resumed then
			resumed = true
			task.spawn(thread)
		end
	end
	task.spawn(function()
		pcall(ContentProvider.PreloadAsync, ContentProvider, instances)
		finish()
	end)
	task.delay(seconds, finish)
	coroutine.yield()
end

local function assetFolder(name: string): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return if assets then assets:FindFirstChild(name) else nil
end

-- The weapon's own models (its shell and any `<id>_<Kind>` children), trail kit and impacts.
local function weaponAssets(weaponId: string): { Instance }
	local list: { Instance } = {}
	for _, name in { "WeaponModels", "ShellFx", "ImpactFx" } do
		local folder = assetFolder(name)
		for _, child in if folder then folder:GetChildren() else {} do
			if child.Name == weaponId or string.sub(child.Name, 1, #weaponId + 1) == `{weaponId}_` then
				table.insert(list, child)
			end
		end
	end
	return list
end

-- Only the sounds are warmed up front, so the first shot is never silent; the models and effects (about a thousand
-- assets) load per weapon as the range plays it (preloadWithin), rather than every one of them on every client.
local function preloadSounds()
	local sounds = SoundService:FindFirstChild(SOUND_FOLDER)
	if sounds then
		pcall(ContentProvider.PreloadAsync, ContentProvider, { sounds })
	end
end

local function easeInOut(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return 0.5 - math.cos(clamped * math.pi) / 2
end

local function scriptableCamera(): Camera?
	local camera = Workspace.CurrentCamera
	return if camera and camera.CameraType == Enum.CameraType.Scriptable then camera else nil
end

local function aimCamera(to: CFrame, fov: number, seconds: number, focus: Vector3)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	shot = {
		from = camera.CFrame,
		to = to,
		fromFov = camera.FieldOfView,
		toFov = fov,
		startedAt = os.clock(),
		seconds = seconds,
		focus = focus,
		weightFrom = focusWeight,
		weightTo = 1,
	}
end

local function holdFocus()
	if focusHome then
		return
	end
	local effect = Lighting:FindFirstChildWhichIsA("DepthOfFieldEffect")
	if not effect then
		return
	end
	focusHome = {
		effect = effect,
		distance = effect.FocusDistance,
		radius = effect.InFocusRadius,
		far = effect.FarIntensity,
		near = effect.NearIntensity,
	}
	focusWeight = 0
end

local function releaseFocus()
	local home = focusHome
	focusHome = nil
	focusWeight = 0
	if not home then
		return
	end
	local effect = home.effect
	effect.FocusDistance = home.distance
	effect.InFocusRadius = home.radius
	effect.FarIntensity = home.far
	effect.NearIntensity = home.near
end

-- `weight` blends the lobby's depth of field (0) into the range's (1), so the focus travels with the glide.
local function driveFocus(camera: Camera, focus: Vector3, weight: number)
	local home = focusHome
	if not home or not home.effect.Parent then
		return
	end
	local view = camera.CFrame
	local distance = math.max((focus - view.Position):Dot(view.LookVector), 0)
	local effect = home.effect
	effect.FocusDistance = home.distance + (distance - home.distance) * weight
	effect.InFocusRadius = home.radius + (RANGE.FocusRadius - home.radius) * weight
	effect.FarIntensity = home.far + (RANGE.FocusFarIntensity - home.far) * weight
	effect.NearIntensity = home.near + (RANGE.FocusNearIntensity - home.near) * weight
end

local function rangeFov(view: BasePart): number
	local fov = view:GetAttribute(CAMERA_FOV_ATTRIBUTE)
	return if type(fov) == "number" then fov else 50
end

local function stopCamera()
	RunService:UnbindFromRenderStep(CAMERA_BIND)
	shot = nil
	releaseFocus()
end

-- Runs before FxCamera's shake (RenderPriority.Last), so the shake lands on top of the framing every frame.
local function driveCamera()
	local camera, current = scriptableCamera(), shot
	if not camera or not current then
		stopCamera()
		return
	end
	local t = easeInOut((os.clock() - current.startedAt) / current.seconds)
	camera.CFrame = current.from:Lerp(current.to, t)
	camera.FieldOfView = current.fromFov + (current.toFov - current.fromFov) * t
	focusWeight = current.weightFrom + (current.weightTo - current.weightFrom) * t
	driveFocus(camera, current.focus, focusWeight)
end

local function bindCamera()
	RunService:UnbindFromRenderStep(CAMERA_BIND)
	RunService:BindToRenderStep(CAMERA_BIND, Enum.RenderPriority.Camera.Value + 1, driveCamera)
end

local function equippedSkin(): string
	local id = player:GetAttribute(SKIN_ATTRIBUTE)
	return if SkinConfig.Exists(id) then id :: string else SkinConfig.Default
end

local function newTank(skinId: string, parent: Instance, name: string, x: number, angle: number, ground: RangeGround.Ground): RangeTank
	local y = RangeGround.HeightAt(ground, x)
	return {
		model = TankModel.Build(skinId, parent, name),
		x = x,
		y = y,
		shownX = x,
		shownY = y,
		angle = angle,
		alive = true,
		recoilAt = nil,
		knock = 0,
		knockAt = 0,
		flash = nil,
	}
end

local function recoilOf(tank: RangeTank, now: number): number
	local at = tank.recoilAt
	if not at then
		return 0
	end
	local t = (now - at) / RANGE.RecoilSeconds
	return if t >= 1 then 0 else RANGE.RecoilStuds * (1 - t) ^ 2
end

local function knockOf(tank: RangeTank, now: number): number
	local t = (now - tank.knockAt) / RANGE.KnockSeconds
	return if t >= 1 then 0 else tank.knock * math.sin(math.min(t * 2, 1) * math.pi / 2) * (1 - t)
end

local function poseTank(current: Stage, tank: RangeTank, now: number, dt: number)
	tank.shownY += (tank.y - tank.shownY) * (1 - math.exp(-RANGE.SettleSpeed * dt))
	-- Tanks glide to a new spot (the next weapon's dummy spot, a reset, a pull) instead of popping there.
	tank.shownX += (tank.x - tank.shownX) * (1 - math.exp(-RANGE.SlideSpeed * dt))
	local x = tank.shownX + knockOf(tank, now)
	local model = tank.model
	model.recoil = recoilOf(tank, now)
	-- The shooter settles down off the garage pad as it sinks, instead of dropping onto the strip.
	local lift = if tank == current.shooter then GaragePad.LiftAt(current.pad, x - RANGE.ShooterX) else 0
	local base = current.origin + Vector3.new(x, tank.shownY + lift, 0)
	local turning = unturn
	if tank == current.shooter and turning then
		local t = (now - turning.at) / SHOWCASE.UnturnSeconds
		local yaw = if t >= 1 then 0 else turning.yaw * (1 - easeInOut(t))
		-- `origin` turns the tank about its own middle; the pose itself keeps its world position.
		model.origin = CFrame.new(base) * CFrame.Angles(0, math.rad(yaw), 0) * CFrame.new(-base)
		if t >= 1 then
			unturn = nil
		end
	end
	TankModel.Pose(
		model,
		base,
		RangeGround.HeightAt(current.ground, x - HALF_BODY) + lift,
		RangeGround.HeightAt(current.ground, x + HALF_BODY) + lift,
		tank.angle,
		not tank.alive
	)
end

-- Where the swapping tank is along the strip and which way it faces: turning side-on as it pulls away to the right
-- (speeding up), then the new skin driving in from the left and braking to a stop. TankModel turns the tracks and
-- leans the hull from this motion. Nil yaw means the showcase's own angle.
local function driveOffset(show: Showcase, model: TankModel.Model): (number, number?)
	local swapAt = show.swapAt
	if not swapAt then
		return 0, nil
	end
	local t = os.clock() - swapAt
	if t < SHOWCASE.DriveOutSeconds then
		local k = t / SHOWCASE.DriveOutSeconds
		local yaw = show.yawFrom * (1 - easeInOut(k / SHOWCASE.TurnShare))
		return show.driveFrom + (SHOWCASE.DriveOutDistance - show.driveFrom) * k * k, yaw
	end
	local nextSkin = show.nextSkin
	if nextSkin then
		show.nextSkin = nil
		TankModel.SetSkin(model, nextSkin)
	end
	local k = (t - SHOWCASE.DriveOutSeconds) / SHOWCASE.DriveInSeconds
	if k < 1 then
		return -SHOWCASE.DriveInDistance * (1 - k) ^ 2, 0
	end
	-- Parked side-on; the showcase angle eases back in from here.
	show.swapAt = nil
	show.yaw, show.goal, show.touchedAt = 0, 0, -math.huge
	return 0, nil
end

-- The showcased tank turns about its own middle: `origin` carries the turn and the pose itself stays at zero.
local function poseShowcase(current: Stage, show: Showcase, dt: number)
	if not show.dragging and os.clock() - show.touchedAt > SHOWCASE.ReturnDelay then
		show.goal += (SHOWCASE.Yaw - show.goal) * (1 - math.exp(-SHOWCASE.ReturnSpeed * dt))
	end
	show.yaw += (show.goal - show.yaw) * (1 - math.exp(-SHOWCASE.TurnSpeed * dt))
	local model = current.shooter.model
	local driveX, driveYaw = driveOffset(show, model)
	show.driveX = driveX
	local x = RANGE.ShooterX + driveX
	local base = current.origin + Vector3.new(RANGE.ShooterX, 0, 0)
	model.recoil = 0
	model.origin = CFrame.new(base) * CFrame.Angles(0, math.rad(driveYaw or show.yaw), 0)
	local lift = GaragePad.LiftAt(current.pad, driveX)
	TankModel.Pose(
		model,
		Vector3.new(driveX, RangeGround.HeightAt(current.ground, x) + lift, 0),
		RangeGround.HeightAt(current.ground, x - HALF_BODY) + lift,
		RangeGround.HeightAt(current.ground, x + HALF_BODY) + lift,
		SHOWCASE.BarrelAngle,
		false
	)
	if show.framedSkin ~= model.skinId then
		show.framedSkin = model.skinId
		reframeShowcase(current, show)
	end
end

local function stepPad(current: Stage, show: Showcase?, dt: number)
	local x = RANGE.ShooterX
	local spot = current.origin + Vector3.new(x, RangeGround.HeightAt(current.ground, x), 0)
	local yaw = if show then show.yaw else 0
	GaragePad.Step(current.pad, CFrame.new(spot) * CFrame.Angles(0, math.rad(yaw), 0), show ~= nil, dt)
end

local function animate(dt: number)
	local current = stage
	if not current then
		return
	end
	local show = showcase
	stepPad(current, show, dt)
	if show then
		poseShowcase(current, show, dt)
		return
	end
	local now = os.clock()
	poseTank(current, current.shooter, now, dt)
	poseTank(current, current.target, now, dt)
	for _, extra in current.extras do
		poseTank(current, extra, now, dt)
	end
end

local function flash(tank: RangeTank)
	local highlight = tank.flash
	if not highlight then
		return
	end
	highlight.FillTransparency = 0.25
	TweenService:Create(highlight, TweenInfo.new(RANGE.FlashSeconds), { FillTransparency = 1 }):Play()
end

local function tankOf(current: Stage, timeline: Timeline, userId: any): RangeTank?
	if userId == timeline.shooterId then
		return current.shooter
	elseif userId == timeline.targetId then
		return current.target
	end
	return if type(userId) == "number" then current.extras[userId] else nil
end

local function newDummy(current: Stage, name: string, x: number): RangeTank
	local tank = newTank(RANGE.DummySkin, current.folder, name, x, RANGE.DummyAngle, current.ground)
	local highlight = Instance.new("Highlight")
	highlight.FillColor = RANGE.FlashColor
	highlight.FillTransparency = 1
	highlight.OutlineTransparency = 1
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = tank.model.instance
	tank.flash = highlight
	return tank
end

local function clearExtras(current: Stage)
	for userId, extra in current.extras do
		extra.model.instance:Destroy()
		current.extras[userId] = nil
	end
end

-- Makes the extra dummies match the timeline's tanks: new ones drive in from the right edge, unused ones go.
local function syncExtras(current: Stage, timeline: Timeline)
	local wanted: { [number]: boolean } = {}
	for _, row in if type(timeline.tanks) == "table" then timeline.tanks else {} do
		local userId = if type(row) == "table" then row.userId else nil
		if type(userId) == "number" and userId ~= timeline.shooterId and userId ~= timeline.targetId then
			wanted[userId] = true
			if not current.extras[userId] and type(row.x) == "number" then
				local extra = newDummy(current, `RangeDummy{-userId}`, row.x)
				extra.shownX = RANGE.DrawTo
				current.extras[userId] = extra
			end
		end
	end
	for userId, extra in current.extras do
		if not wanted[userId] then
			extra.model.instance:Destroy()
			current.extras[userId] = nil
		end
	end
end

local function applyTanks(current: Stage, rows: any, timeline: Timeline)
	if type(rows) ~= "table" then
		return
	end
	for _, row in rows do
		if type(row) ~= "table" or type(row.x) ~= "number" or type(row.y) ~= "number" then
			continue
		end
		local tank = tankOf(current, timeline, row.userId)
		if tank then
			tank.x, tank.y = row.x, row.y
			tank.alive = row.alive ~= false
		end
		Loader.ProjectileFxController:UpdateTank(current.fxId, row)
	end
end

local function react(current: Stage, data: { [string]: any }, timeline: Timeline)
	if type(data.hits) ~= "table" then
		return
	end
	for _, hit in data.hits do
		if type(hit) ~= "table" or type(hit.damage) ~= "number" then
			continue
		end
		local tank = tankOf(current, timeline, hit.userId)
		if tank and hit.damage > 0 then
			local away = if tank.x >= (data.x or tank.x) then 1 else -1
			tank.knock = away * math.min(hit.damage * RANGE.KnockPerDamage, RANGE.KnockMax)
			tank.knockAt = os.clock()
			flash(tank)
		end
	end
end

local function playBlast(current: Stage, data: any, timeline: Timeline)
	if type(data) ~= "table" then
		return
	end
	local first, last, slice = data.first, data.last, data.slice
	if type(first) == "number" and type(last) == "number" and type(slice) == "table" then
		RangeGround.Apply(current.ground, first, last, slice)
	end
	applyTanks(current, data.tanks, timeline)
	Loader.ProjectileFxController:PlayBlast(current.fxId, data)
	react(current, data, timeline)
end

local function addPoint(bounds: { number }, x: number, y: number, pad: number)
	bounds[1] = math.min(bounds[1], x - pad)
	bounds[2] = math.max(bounds[2], x + pad)
	bounds[3] = math.min(bounds[3], y - pad)
	bounds[4] = math.max(bounds[4], y + pad)
end

-- The part of the screen the shot is framed into: the showing panel's window (fractions of the viewport) when it has
-- one, else ClearRegion.
local function clearRegion(camera: Camera?): Region
	if showcase then
		return SHOWCASE.ClearRegion
	end
	local frame = window
	if not frame or not camera or frame.AbsoluteSize.X <= 0 or frame.AbsoluteSize.Y <= 0 then
		return RANGE.ClearRegion
	end
	local viewport = camera.ViewportSize
	-- AbsolutePosition is measured from below the top bar even in a ScreenGui that ignores the inset.
	local topLeft = frame.AbsolutePosition + GuiService:GetGuiInset()
	local bottomRight = topLeft + frame.AbsoluteSize
	return {
		Left = topLeft.X / viewport.X,
		Right = bottomRight.X / viewport.X,
		Top = topLeft.Y / viewport.Y,
		Bottom = bottomRight.Y / viewport.Y,
	}
end

-- Fits `bounds` (arena x and y: left, right, bottom, top) into the clear region, along the authored view's direction.
-- With a `ground` height, that height sits GroundShare up from the region's bottom instead of centring the bounds.
local function fit(
	current: Stage,
	bounds: { number },
	minDistance: number,
	maxDistance: number,
	pitch: number?,
	ground: number?
): (CFrame, Vector3)
	local camera = Workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(16, 9)
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
	local clear = clearRegion(camera)
	local tanHeight = math.tan(math.rad(rangeFov(current.view)) / 2)
	local tanWidth = tanHeight * aspect
	local halfWidth, halfHeight = (bounds[2] - bounds[1]) / 2, (bounds[4] - bounds[3]) / 2
	local distance = math.max(
		halfWidth / (tanWidth * (clear.Right - clear.Left)),
		halfHeight / (tanHeight * (clear.Bottom - clear.Top))
	) * RANGE.FitMargin
	local groundLine = if ground then clear.Bottom - RANGE.GroundShare * (clear.Bottom - clear.Top) else nil
	if ground and groundLine then
		-- Far enough back that the top of the bounds still fits above the pinned ground line.
		local above = math.max(0, bounds[4] - ground)
		distance = math.max(distance, above / (2 * tanHeight * (groundLine - clear.Top)) * RANGE.FitMargin)
	end
	distance = math.clamp(distance, minDistance, maxDistance)
	local center = current.origin + Vector3.new((bounds[1] + bounds[2]) / 2, (bounds[3] + bounds[4]) / 2, 0)
	local look = current.view.CFrame.LookVector
	if pitch then
		local flat = Vector3.new(look.X, 0, look.Z).Unit
		look = flat * math.cos(math.rad(pitch)) - Vector3.yAxis * math.sin(math.rad(pitch))
	end
	local aim = CFrame.lookAt(Vector3.zero, look)
	-- Shifts the camera so the centre lands in the middle of the clear region instead of the screen's (or, with a
	-- ground, where the ground line lands on its share).
	local middle = (clear.Top + clear.Bottom) / 2
	if ground and groundLine then
		middle = groundLine + (ground - center.Y + current.origin.Y) / (2 * distance * tanHeight)
	end
	local across = (clear.Left + clear.Right - 1) * distance * tanWidth
	local up = (1 - 2 * middle) * distance * tanHeight
	local position = center - look * distance - aim.RightVector * across - aim.UpVector * up
	return CFrame.lookAt(position, position + look), center
end

-- The posed tank's widest reach from its middle (so it fits whichever way it is turned) and its lowest and highest
-- points, in its own frame.
local function extentsOf(model: TankModel.Model, offset: Vector3): (number, number, number)
	local toLocal = (model.origin * CFrame.new(offset)):Inverse()
	local reach, low, high = TankConfig.BodySize.X / 2, 0, TankConfig.BodySize.Y
	for _, part in model.parts do
		if part.Transparency >= 1 then
			continue
		end
		local half = part.Size / 2
		for _, corner in CORNERS do
			local point = toLocal * (part.CFrame * (half * corner))
			reach = math.max(reach, Vector2.new(point.X, point.Z).Magnitude)
			low, high = math.min(low, point.Y), math.max(high, point.Y)
		end
	end
	return reach, low, high
end

local function showcaseFraming(current: Stage): (CFrame, Vector3)
	local x, y = RANGE.ShooterX, RangeGround.HeightAt(current.ground, RANGE.ShooterX)
	local driveX = if showcase then showcase.driveX else 0
	local offset = Vector3.new(driveX, RangeGround.HeightAt(current.ground, x + driveX), 0)
	local reach, low, high = extentsOf(current.shooter.model, offset)
	local pad = SHOWCASE.Padding
	local bounds = { x - reach - pad, x + reach + pad, y + low - pad, y + high + pad }
	return fit(current, bounds, SHOWCASE.MinDistance, SHOWCASE.MaxDistance, SHOWCASE.Pitch)
end

-- Straight from the lobby the camera cuts; otherwise it glides, as when a bigger or smaller skin lands.
function reframeShowcase(current: Stage, show: Showcase)
	local view, focus = showcaseFraming(current)
	aimCamera(view, rangeFov(current.view), if show.cut then CUT_SECONDS else RANGE.FitSeconds, focus)
	show.cut = false
end

-- Frames the shot's whole path, every blast and both tanks into the clear region, along the authored view's direction.
local function framing(current: Stage, timeline: Timeline?, above: number?): (CFrame, Vector3)
	local bounds = { math.huge, -math.huge, math.huge, -math.huge }
	for _, tank in { current.shooter, current.target } do
		addPoint(bounds, tank.x, tank.y + TankConfig.BodySize.Y, RANGE.FitPadding)
	end
	-- The dummy stands where each weapon's timeline puts it, which may not be where it stands yet.
	for _, row in if timeline and type(timeline.tanks) == "table" then timeline.tanks else {} do
		if type(row) == "table" and type(row.x) == "number" and type(row.y) == "number" then
			addPoint(bounds, row.x, row.y + TankConfig.BodySize.Y, RANGE.FitPadding)
		end
	end
	if above then
		addPoint(bounds, current.shooter.x, current.shooter.y + above, 0)
	end
	local events = if timeline and type(timeline.events) == "table" then timeline.events else {}
	local projectiles = if timeline and type(timeline.shot) == "table" then timeline.shot.projectiles else nil
	for _, row in if type(projectiles) == "table" then projectiles else {} do
		for _, sample in if type(row) == "table" and type(row.samples) == "table" then row.samples else {} do
			if type(sample) == "table" and type(sample[1]) == "number" and type(sample[2]) == "number" then
				-- A tall lob may leave the top of the frame for a moment; framing its whole apex would shrink the shot.
				local y = math.min(sample[2], RANGE.GroundHeight + RANGE.FrameMaxHeight)
				addPoint(bounds, math.clamp(sample[1], RANGE.DrawFrom, RANGE.DrawTo), y, 0)
			end
		end
	end
	for _, event in events do
		local blast = if type(event) == "table" then event.blast else nil
		if type(blast) == "table" and type(blast.x) == "number" and type(blast.y) == "number" then
			addPoint(bounds, blast.x, blast.y, (tonumber(blast.radius) or 0) + RANGE.FitPadding)
		end
	end
	return fit(current, bounds, RANGE.MinDistance, RANGE.MaxDistance, nil, RANGE.GroundHeight)
end

-- A weapon's own camera moves (FxCamera.Frame: a strafing jet, a satellite, a charging tank) play on the range too:
-- the camera glides to each one, then back to the shot's framing.
local function followKitCamera(current: Stage, home: CFrame, homeFocus: Vector3, token: number, seconds: number)
	local untilTime = os.clock() + seconds
	local lastAt: Vector2? = nil
	local lastWidth: number? = nil
	while loopToken == token and stage == current and os.clock() < untilTime do
		local at, width = FxCamera.Framing()
		if at ~= lastAt or width ~= lastWidth then
			if at and width then
				local bounds = { at.X - width / 2, at.X + width / 2, at.Y, at.Y }
				local view, focus = fit(current, bounds, RANGE.MinDistance, RANGE.KitMaxDistance)
				aimCamera(view, rangeFov(current.view), RANGE.KitGlideSeconds, focus)
			else
				aimCamera(home, rangeFov(current.view), RANGE.FitSeconds, homeFocus)
			end
			lastAt, lastWidth = at, width
		end
		RunService.Heartbeat:Wait()
	end
	if lastAt and loopToken == token and stage == current then
		aimCamera(home, rangeFov(current.view), RANGE.FitSeconds, homeFocus)
	end
end

local function cached(weaponId: string): Timeline?
	local levels = Loader.WeaponLevelsController
	local level = if levels then levels:GetLevel(weaponId) else 1
	return timelines[`{weaponId}:{level}`] or timelines[weaponId]
end

-- A weapon with several looks (Variety's balls) has one timeline per look: each shot of the loop takes the next one
-- that has arrived, so the range shows every ball in turn.
local function nextLook(timeline: Timeline, shots: number): Timeline
	if type(timeline.variant) ~= "number" then
		return timeline
	end
	local looks: { Timeline } = {}
	for variant = 0, VARIETY_LOOKS do
		local look = timelines[`{timeline.weaponId}:{timeline.level}:v{variant}`]
		if look then
			table.insert(looks, look)
		end
	end
	return if #looks > 0 then looks[shots % #looks + 1] else timeline
end

local function resetStage(current: Stage, timeline: Timeline)
	if type(timeline.heights) == "table" then
		RangeGround.Refill(current.ground, timeline.heights, RANGE.FadeSeconds)
	end
	-- A new stage clears every shooter's explosion, so the one being previewed is put back for this loop's blast.
	local previewed = FxArena.explosionFor[RANGE.ShooterId]
	current.fxId = Loader.ProjectileFxController:BeginStage({
		timeScale = RANGE.TimeScale,
		origin = current.origin,
		heights = current.ground.heights,
		tanks = if type(timeline.tanks) == "table" then timeline.tanks else {},
		parent = current.folder,
	})
	FxArena.explosionFor[RANGE.ShooterId] = previewed
	syncExtras(current, timeline)
	for _, tank in { current.shooter, current.target } do
		tank.alive = true
		tank.knock = 0
		tank.recoilAt = nil
	end
	for _, extra in current.extras do
		extra.alive = true
		extra.knock = 0
	end
	applyTanks(current, timeline.tanks, timeline)
end

local function aim(tank: RangeTank, to: number, seconds: number, token: number)
	local from, started = tank.angle, os.clock()
	while loopToken == token do
		local t = easeInOut((os.clock() - started) / seconds)
		tank.angle = from + (to - from) * t
		if t >= 1 then
			return
		end
		task.wait()
	end
end

local function playLoop(timeline: Timeline, token: number)
	local current = stage
	if not current or type(timeline.shot) ~= "table" then
		return
	end
	if type(timeline.weaponId) == "string" then
		preloadWithin(weaponAssets(timeline.weaponId), RANGE.PreloadSeconds)
		if loopToken ~= token or stage ~= current then
			return
		end
	end
	local gliding = shot
	local remaining = if gliding then gliding.seconds - (os.clock() - gliding.startedAt) else 0
	local view, focus = framing(current, timeline)
	aimCamera(view, rangeFov(current.view), math.max(RANGE.FitSeconds, remaining), focus)
	lastTimeline = timeline
	local rest = 0
	local shots = 0
	local first = timeline
	while loopToken == token and stage == current do
		timeline = nextLook(first, shots)
		shots += 1
		resetStage(current, timeline)
		local fxId = current.fxId
		current.shooter.angle = RANGE.RestAngle
		task.wait(RANGE.FadeSeconds + rest)
		rest = RANGE.RestSeconds
		aim(current.shooter, tonumber(timeline.shot.angle) or TankConfig.AngleStart, RANGE.AimSeconds, token)
		if loopToken ~= token then
			return
		end
		current.shooter.recoilAt = os.clock()
		Loader.ProjectileFxController:PlayShot(fxId, timeline.shot)
		local shotSeconds = (tonumber(timeline.duration) or 0) / RANGE.TimeScale + RANGE.HoldSeconds
		task.spawn(followKitCamera, current, view, focus, token, shotSeconds)
		for _, event in timeline.events do
			if type(event) ~= "table" or type(event.at) ~= "number" then
				continue
			end
			task.delay(event.at / RANGE.TimeScale, function()
				if loopToken ~= token or stage ~= current or current.fxId ~= fxId then
					return
				end
				if event.blast then
					playBlast(current, event.blast, timeline)
				elseif event.tanks then
					applyTanks(current, event.tanks, timeline)
				end
			end)
		end
		task.wait(shotSeconds)
	end
end

local function startLoop()
	loopToken += 1
	local id = wantedId
	local timeline = if id then cached(id) else nil
	if timeline and stage then
		task.spawn(playLoop, timeline, loopToken)
	end
end

local function request(weaponId: string)
	task.spawn(function()
		for _ = 1, RANGE.RequestTries do
			if wantedId ~= weaponId or cached(weaponId) or not stage then
				return
			end
			RequestWeaponPreview:Fire({ weaponId = weaponId })
			task.wait(RANGE.RetrySeconds)
		end
	end)
end

local function onPreview(data: any)
	if type(data) ~= "table" or type(data.weaponId) ~= "string" or data.failed == true then
		return
	end
	if type(data.shot) ~= "table" or type(data.events) ~= "table" or type(data.heights) ~= "table" then
		return
	end
	local key = `{data.weaponId}:{tonumber(data.level) or 1}`
	local variant = tonumber(data.variant)
	if variant then
		timelines[`{key}:v{variant}`] = data
		-- The other balls join the running loop; only the first to arrive starts it.
		if timelines[key] then
			return
		end
	end
	timelines[key] = data
	timelines[data.weaponId] = data
	if data.weaponId == wantedId and stage then
		startLoop()
	end
end

local function buildStage(): Stage?
	local marker, view = Maps.LobbyWeaponRange()
	if not marker or not view then
		return nil
	end
	marker.Transparency = 1
	view.Transparency = 1
	local folder = Instance.new("Folder")
	folder.Name = VIEW_NAME
	stageJanitor:Add(folder, "Destroy")
	local origin = marker.Position - Vector3.new((RANGE.DrawFrom + RANGE.DrawTo) / 2, RANGE.GroundHeight, 0)
	local heights = table.create(ArenaConfig.Columns, RANGE.GroundHeight)
	local ground = RangeGround.Build(folder, origin, heights)
	local shooter = newTank(equippedSkin(), folder, "RangeShooter", RANGE.ShooterX, RANGE.RestAngle, ground)
	local built: Stage = {
		folder = folder,
		origin = origin,
		view = view,
		ground = ground,
		pad = GaragePad.Build(folder),
		shooter = shooter,
		target = shooter,
		extras = {},
		fxId = 0,
	}
	built.target = newDummy(built, "RangeDummy", RANGE.TargetX)
	FxArena.muzzles[RANGE.ShooterId] = function(): Vector3?
		return (TankModel.Muzzle(shooter.model))
	end
	FxArena.heads[RANGE.ShooterId] = {
		has = function(): boolean
			return TankModel.HasHead(shooter.model)
		end,
		sneeze = function(windup: number)
			TankModel.Sneeze(shooter.model, windup)
		end,
	}
	folder.Parent = Workspace
	return built
end

local function doorParts(): (GuiObject?, GuiObject?, GuiObject?)
	local doors = window and window:FindFirstChild("doors")
	local left = doors and doors:FindFirstChild("left_door")
	local right = doors and doors:FindFirstChild("right_door")
	if not doors or not doors:IsA("GuiObject") or not left or not left:IsA("GuiObject") then
		return nil, nil, nil
	end
	if not right or not right:IsA("GuiObject") then
		return nil, nil, nil
	end
	return doors, left, right
end

-- Shuts the window's doors at once and slides them open after the cut has landed.
local function openDoors()
	local doors, left, right = doorParts()
	if not doors or not left or not right then
		return
	end
	doorsToken += 1
	local token = doorsToken
	left.Position, right.Position = UDim2.fromScale(0.5, 0), UDim2.fromScale(0.5, 0)
	doors.Visible = true
	task.delay(DOORS_HOLD, function()
		if doorsToken ~= token then
			return
		end
		Sfx.Play("Transition_Open")
		local info = TweenInfo.new(DOORS_SECONDS, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		TweenService:Create(left, info, { Position = UDim2.fromScale(0, 0) }):Play()
		TweenService:Create(right, info, { Position = UDim2.fromScale(1, 0) }):Play()
		task.delay(DOORS_SECONDS, function()
			if doorsToken == token then
				doors.Visible = false
			end
		end)
	end)
end

local function enter(): boolean
	local camera = scriptableCamera()
	if stage then
		return true
	end
	if not camera then
		return false
	end
	local built = buildStage()
	if not built then
		return false
	end
	stage = built
	homeFov = homeFov or camera.FieldOfView
	local lobbyView = Maps.LobbyCameraView()
	if lobbyView then
		local sun = RangeSun.Match(lobbyView.CFrame, built.view.CFrame)
		stageJanitor:Add(function()
			RangeSun.Restore(sun)
		end, true)
	end
	holdFocus()
	stageJanitor:Add(RunService.RenderStepped:Connect(animate), "Disconnect")
	stageJanitor:Add(player:GetAttributeChangedSignal(SKIN_ATTRIBUTE):Connect(function()
		if not showcase then
			TankModel.SetSkin(built.shooter.model, equippedSkin())
		end
	end), "Disconnect")
	built.fxId = Loader.ProjectileFxController:BeginStage({
		timeScale = RANGE.TimeScale,
		origin = built.origin,
		heights = built.ground.heights,
		tanks = {},
		parent = built.folder,
	})
	local view, focus = framing(built, nil)
	openDoors()
	aimCamera(view, rangeFov(built.view), CUT_SECONDS, focus)
	bindCamera()
	return true
end

-- `restore` puts the camera back on the lobby view; a match starting leaves it alone, since it owns the camera.
local function leave(restore: boolean)
	loopToken += 1
	local current = stage
	stage = nil
	showcase = nil
	unturn = nil
	wantedId = nil
	stickerId = nil
	owner = nil
	FxArena.explosionFor[RANGE.ShooterId] = nil
	FxArena.muzzles[RANGE.ShooterId] = nil
	FxArena.heads[RANGE.ShooterId] = nil
	if current then
		Loader.ProjectileFxController:EndStage(current.fxId)
	end
	stageJanitor:Cleanup()
	doorsToken += 1
	local doors = doorParts()
	if doors then
		doors.Visible = false
	end
	local home = Maps.LobbyCameraView()
	local camera = scriptableCamera()
	stopCamera()
	if restore and camera and home then
		camera.CFrame = home.CFrame
		camera.FieldOfView = homeFov or camera.FieldOfView
	end
	homeFov = nil
end

-- Whether the lobby has a range to show; without one the panels keep their spinning ViewportFrame showcase.
function WeaponRangeController:Available(): boolean
	local marker, view = Maps.LobbyWeaponRange()
	return marker ~= nil and view ~= nil and not inMatch
end

local function emoteLoop(id: string, token: number)
	local current = stage
	if not current then
		return
	end
	if lastTimeline then
		resetStage(current, lastTimeline)
	end
	current.shooter.angle = RANGE.RestAngle
	local pop = StickerConfig.Pop
	local view, focus = framing(current, nil, (pop.StudsOffsetY + pop.FloatStuds) * EMOTE_SCALE + EMOTE_HEADROOM)
	aimCamera(view, rangeFov(current.view), RANGE.FitSeconds, focus)
	while loopToken == token and stage == current do
		local stickers = Loader.StickerController
		if stickers then
			stickers:Preview(id, current.shooter.model.hull, RANGE.ShooterId, EMOTE_SCALE)
		end
		task.wait(StickerConfig.ShowSeconds + RANGE.RestSeconds)
	end
end

local function explosionTimeline(token: number): Timeline?
	for _ = 1, RANGE.RequestTries do
		if cached(EXPLOSION_WEAPON) or loopToken ~= token or not stage then
			break
		end
		RequestWeaponPreview:Fire({ weaponId = EXPLOSION_WEAPON })
		task.wait(RANGE.RetrySeconds)
	end
	return cached(EXPLOSION_WEAPON)
end

local function landingOf(timeline: Timeline): number?
	for _, event in timeline.events do
		if type(event) == "table" and type(event.at) == "number" and event.blast then
			return event.at
		end
	end
	return nil
end

-- The shot flies as usual, but where it lands only the previewed explosion goes off and the dummy is destroyed: the
-- shot's own blast would be a second explosion on top of it.
local function explosionLoop(token: number)
	local current = stage
	if not current then
		return
	end
	clearExtras(current)
	local timeline = explosionTimeline(token)
	local landing = if timeline and type(timeline.shot) == "table" then landingOf(timeline) else nil
	if not timeline or not landing or loopToken ~= token or stage ~= current then
		return
	end
	resetStage(current, timeline)
	current.shooter.angle = RANGE.RestAngle
	local target = current.target
	local bounds = { math.huge, -math.huge, math.huge, -math.huge }
	addPoint(bounds, current.shooter.x, current.shooter.y + TankConfig.BodySize.Y, RANGE.FitPadding)
	addPoint(bounds, target.x, target.y + TankConfig.BodySize.Y, ExplosionConfig.DeathRadius)
	local view, focus = fit(current, bounds, RANGE.MinDistance, RANGE.MaxDistance, nil, RANGE.GroundHeight)
	aimCamera(view, rangeFov(current.view), RANGE.FitSeconds, focus)
	local folder = assetFolder("ExplosionFx")
	local effect = folder and folder:FindFirstChild(FxArena.explosionFor[RANGE.ShooterId] or "")
	local started = os.clock()
	preloadWithin(if effect then { effect } else {}, RANGE.PreloadSeconds)
	task.wait(math.max(RANGE.FitSeconds - (os.clock() - started), 0))
	local fx = Loader.ProjectileFxController
	local rest = 0
	while loopToken == token and stage == current do
		resetStage(current, timeline)
		local fxId = current.fxId
		current.shooter.angle = RANGE.RestAngle
		task.wait(RANGE.FadeSeconds + rest)
		rest = RANGE.RestSeconds
		aim(current.shooter, tonumber(timeline.shot.angle) or TankConfig.AngleStart, RANGE.AimSeconds, token)
		if loopToken ~= token then
			return
		end
		current.shooter.recoilAt = os.clock()
		fx:PlayShot(fxId, timeline.shot)
		task.wait(landing / RANGE.TimeScale)
		if loopToken ~= token or stage ~= current or current.fxId ~= fxId then
			return
		end
		target.alive = false
		target.knock = RANGE.KnockMax
		target.knockAt = os.clock()
		flash(target)
		fx:UpdateTank(fxId, { userId = RANGE.TargetId, x = target.x, y = target.y, alive = false })
		fx:PlayStyleBurst(fxId, RANGE.TargetId, RANGE.ShooterId)
		task.wait(RANGE.ExplosionHoldSeconds)
	end
end

-- Puts the shooter back in your equipped skin and the dummy back on the strip for a shot, blast or emote.
local function endShowcase()
	local current = stage
	if not showcase or not current then
		return
	end
	unturn = { yaw = (showcase.yaw + 180) % 360 - 180, at = os.clock() }
	showcase = nil
	local model = current.shooter.model
	model.lastX = nil
	TankModel.SetSkin(model, equippedSkin())
	current.target.model.instance.Parent = current.folder
	RangeGround.HideTufts(current.ground, RANGE.ShooterX - PAD.Radius, RANGE.ShooterX + PAD.Radius, false)
end

-- `who` names the panel asking, so a panel closing late (after the next one opened) cannot end the other's range.
local function begin(who: string, frame: GuiObject?): boolean
	if inMatch then
		return false
	end
	owner = who
	window = frame
	if not enter() then
		owner = nil
		return false
	end
	return true
end

-- The panel's full-screen root sinks every press, so the drag area is the region the tank is framed into.
local function inShowcase(input: InputObject): boolean
	local camera = Workspace.CurrentCamera
	if not camera then
		return false
	end
	-- Input positions leave out the top bar inset; the viewport does not.
	local point = Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
	local size, region = camera.ViewportSize, SHOWCASE.ClearRegion
	local x, y = point.X / size.X, point.Y / size.Y
	return x >= region.Left and x <= region.Right and y >= region.Top and y <= region.Bottom
end

local function isPointer(input: InputObject): boolean
	local kind = input.UserInputType
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

local function onDragBegan(input: InputObject)
	local show = showcase
	if show and isPointer(input) and inShowcase(input) then
		show.dragging = true
		show.lastX = input.Position.X
	end
end

local function onDragMoved(input: InputObject)
	local show = showcase
	local kind = input.UserInputType
	if not show or not show.dragging then
		return
	end
	if kind ~= Enum.UserInputType.MouseMovement and kind ~= Enum.UserInputType.Touch then
		return
	end
	show.goal += (input.Position.X - show.lastX) * SHOWCASE.DragDegreesPerPixel
	show.lastX = input.Position.X
end

-- Unwound, so the ease back takes the short way round.
local function unwind(show: Showcase)
	local turns = math.floor((show.goal - SHOWCASE.Yaw) / 360 + 0.5) * 360
	show.goal -= turns
	show.yaw -= turns
end

local function onDragEnded(input: InputObject)
	local show = showcase
	if show and show.dragging and isPointer(input) then
		show.dragging = false
		show.touchedAt = os.clock()
		unwind(show)
	end
end

local padSpin = 0
local padSpun = false

local function onPadStick(input: InputObject)
	if input.KeyCode == Enum.KeyCode.Thumbstick2 then
		padSpin = if math.abs(input.Position.X) < PAD_DEADZONE then 0 else input.Position.X
	end
end

local function spinFromPad(dt: number)
	local show = showcase
	if not show or show.dragging then
		return
	end
	if padSpin ~= 0 then
		show.goal += padSpin * PAD_SPIN_DEGREES * dt
		show.touchedAt = os.clock()
		padSpun = true
	elseif padSpun then
		padSpun = false
		unwind(show)
	end
end

local function play(weaponId: string, restart: boolean)
	stickerId = nil
	if wantedId == weaponId and not restart then
		return
	end
	wantedId = weaponId
	if cached(weaponId) then
		startLoop()
	else
		loopToken += 1
		request(weaponId)
	end
end

-- `frame` is the panel's window the range shows through; the camera frames each shot into it.
function WeaponRangeController:Show(who: string, weaponId: string, frame: GuiObject?)
	if not WeaponConfig.Weapons[weaponId] or not begin(who, frame) then
		return
	end
	local fromShowcase = showcase ~= nil
	endShowcase()
	FxArena.explosionFor[RANGE.ShooterId] = nil
	play(weaponId, fromShowcase)
end

-- Shoots the dummy on a loop and blows it up in explosion `explosionId`'s style.
function WeaponRangeController:ShowExplosion(who: string, explosionId: string, frame: GuiObject?)
	if FxArena.explosionFor[RANGE.ShooterId] == explosionId and not showcase and stage then
		return
	end
	if not ExplosionConfig.Get(explosionId) or not begin(who, frame) then
		return
	end
	endShowcase()
	FxArena.explosionFor[RANGE.ShooterId] = explosionId
	stickerId = nil
	wantedId = nil
	loopToken += 1
	task.spawn(explosionLoop, loopToken)
end

-- Pops sticker `id` over your tank on a loop, with its sound.
function WeaponRangeController:ShowEmote(who: string, id: string, frame: GuiObject?)
	if stickerId == id or not begin(who, frame) then
		return
	end
	endShowcase()
	FxArena.explosionFor[RANGE.ShooterId] = nil
	stickerId = id
	wantedId = nil
	loopToken += 1
	clearExtras(stage :: Stage)
	task.spawn(emoteLoop, id, loopToken)
end

-- Starts the drive-out toward `skinId`. While the old tank is still pulling away it only changes which skin drives in;
-- a pick while one is driving in sends it on out to the right from where it is.
local function swapTo(show: Showcase, model: TankModel.Model, skinId: string)
	local swapAt = show.swapAt
	if swapAt and os.clock() - swapAt < SHOWCASE.DriveOutSeconds then
		show.nextSkin = skinId
		return
	end
	if model.skinId == skinId and not swapAt then
		return
	end
	show.nextSkin = skinId
	show.driveFrom = show.driveX
	show.yawFrom = if swapAt then 0 else (show.yaw + 180) % 360 - 180
	show.swapAt = os.clock()
end

-- Shows your tank alone in skin `skinId`, big in the panel's open middle; dragging across it turns it.
function WeaponRangeController:ShowTank(who: string, skinId: string, frame: GuiObject?)
	if not SkinConfig.Exists(skinId) then
		return
	end
	local fresh = stage == nil
	if not begin(who, frame) then
		return
	end
	local current = stage :: Stage
	loopToken += 1
	wantedId, stickerId = nil, nil
	FxArena.explosionFor[RANGE.ShooterId] = nil
	local show = showcase
	if show then
		swapTo(show, current.shooter.model, skinId)
		return
	end
	TankModel.SetSkin(current.shooter.model, skinId)
	if lastTimeline then
		resetStage(current, lastTimeline)
	end
	unturn = nil
	-- From the lobby it starts at its showcase angle; from a shot it turns there from side-on.
	local yaw = if fresh then SHOWCASE.Yaw else 0
	-- The first pose frames the camera on it (see poseShowcase).
	showcase = {
		yaw = yaw,
		goal = yaw,
		dragging = false,
		lastX = 0,
		touchedAt = -math.huge,
		driveX = 0,
		driveFrom = 0,
		yawFrom = 0,
		cut = fresh,
	}
	current.target.model.instance.Parent = nil
	clearExtras(current)
	RangeGround.HideTufts(current.ground, RANGE.ShooterX - PAD.Radius, RANGE.ShooterX + PAD.Radius, true)
end

function WeaponRangeController:Hide(who: string)
	if owner == who and stage then
		window = nil
		leave(true)
	end
end

function WeaponRangeController:Init() end

function WeaponRangeController:Start()
	janitor:Add(stageJanitor, "Destroy")
	janitor:Add(stopCamera, true)
	janitor:Add(WeaponPreview.OnClientEvent:Connect(onPreview), "Disconnect")
	janitor:Add(UserInputService.InputBegan:Connect(onDragBegan), "Disconnect")
	janitor:Add(UserInputService.InputChanged:Connect(onDragMoved), "Disconnect")
	janitor:Add(UserInputService.InputEnded:Connect(onDragEnded), "Disconnect")
	janitor:Add(UserInputService.InputChanged:Connect(onPadStick), "Disconnect")
	janitor:Add(RunService.Heartbeat:Connect(spinFromPad), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		inMatch = RoundView.InMatch(data, player.UserId)
		if inMatch and stage then
			leave(false)
		end
	end), "Disconnect")
	task.delay(RANGE.PreloadDelay, preloadSounds)
end

return WeaponRangeController
