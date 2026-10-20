--!strict
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaContext = require("./ArenaContext")
local ArenaScale = require("../Fx/ArenaScale")
local FxCamera = require("../Fx/FxCamera")

local CAMERA = SceneryConfig.Fx.Camera
local CAMERA_MIN_WIDTH = 80
local CAMERA_FLOOR_SCREEN = 0.22
local CAMERA_FLOOR_GAP = 0.03
local CAMERA_FLOOR_MAX = 0.35
local CAMERA_WHEEL_ZOOM = 1.15
local CAMERA_OPEN_ZOOM = 1
-- The widest view stops this far inside each end of the map, so its end walls never show on a wide screen; it
-- gives way to keep a living tank inside it (and TANK_ROOM studs around it) on screen.
local CAMERA_EDGE_MARGIN = 0.05
local TANK_ROOM = 12
-- Following a tank, the view's height leans this share of the way from it toward the other tanks, so standing on a
-- hill never pushes a rival in the valley below off screen.
local CAMERA_RIVAL_PULL = 0.5
-- Studs kept clear above the aim guide's highest dot.
local AIM_HEADROOM = 10

local ArenaCamera = {}

local cameraFocus: Vector2? = nil
local panVelocity = Vector2.zero
local zoomVelocity = 0
local lastTarget: Vector2? = nil
local cinematicUntil = 0
-- How far the player has dragged the view off what the camera would follow. Shells, blasts and a weapon's own
-- camera move take it back, and so does each new turn, so the action is never left off screen.
local panOffset = Vector2.zero
local panTurn: number? = nil
-- How far the view leans to take the aim guide in. It holds still while a drag aims: a drag reads the aim from where
-- the pointer sits in the world, so a view rising under it raised the aim, which raised the view again.
local aimLean = Vector2.zero
local pinchStartWidth = ArenaContext.BaseViewWidth

-- A critically damped spring toward `target` that eases in and out and never moves faster than `maxSpeed`.
local function springStep(
	current: Vector2,
	target: Vector2,
	velocity: Vector2,
	smoothTime: number,
	maxSpeed: number,
	dt: number
): (Vector2, Vector2)
	local omega = 2 / math.max(smoothTime, 1e-3)
	local x = omega * dt
	local decay = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
	local change = current - target
	local maxChange = maxSpeed * smoothTime
	if change.Magnitude > maxChange then
		change = change.Unit * maxChange
	end
	local temp = (velocity + change * omega) * dt
	local output = current - change + (change + temp) * decay
	if (target - current):Dot(output - target) > 0 then
		return target, Vector2.zero
	end
	return output, (velocity - temp * omega) * decay
end

local function springScalar(
	current: number,
	target: number,
	velocity: number,
	smoothTime: number,
	maxSpeed: number,
	dt: number
): (number, number)
	local output, nextVelocity =
		springStep(Vector2.new(current, 0), Vector2.new(target, 0), Vector2.new(velocity, 0), smoothTime, maxSpeed, dt)
	return output.X, nextVelocity.X
end

local function blendTo(normal: number, cinematic: number, blend: number): number
	return normal + (cinematic - normal) * blend
end

local function viewAspect(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 16 / 9
	end
	local size = camera.ViewportSize
	return size.X / math.max(1, size.Y)
end

-- The stretch of map the camera may show: all of it but the edge margins, widened over any living tank in them.
local function arenaWidth(): number
	local heights = ArenaContext.heights
	return if #heights > 0 then Terrain.Width(heights) else ArenaConfig.Columns * ArenaConfig.ColumnWidth
end

local function shownSpan(): (number, number)
	local arenaWidth = arenaWidth()
	local left, right = arenaWidth * CAMERA_EDGE_MARGIN, arenaWidth * (1 - CAMERA_EDGE_MARGIN)
	for _, tank in ArenaContext.tanks do
		if tank.alive then
			left = math.min(left, tank.displayX - TANK_ROOM)
			right = math.max(right, tank.displayX + TANK_ROOM)
		end
	end
	return math.max(0, left), math.min(arenaWidth, right)
end

local function shownWidth(): number
	local left, right = shownSpan()
	return right - left
end

-- Never wider than the map, and on a tall screen never so tall that the view runs past the water below. A wider map
-- raises the height cap with it, so the widest view still shows the whole map.
local function maxViewWidth(aspect: number): number
	local widthShare = arenaWidth() / (ArenaConfig.Columns * ArenaConfig.ColumnWidth)
	return math.min(shownWidth(), CAMERA.MaxViewHeight * math.max(1, widthShare) * aspect)
end

local function clampViewWidth(width: number, aspect: number): number
	local widest = maxViewWidth(aspect)
	return math.clamp(width, math.min(CAMERA_MIN_WIDTH, widest), widest)
end

local function setViewWidth(width: number)
	ArenaContext.zoomGoal = clampViewWidth(width, viewAspect())
end

local function focusTarget(): Vector2?
	local shellFocus, blastFocus = ArenaContext.shellFocus, ArenaContext.blastFocus
	if shellFocus then
		return shellFocus
	end
	if blastFocus and os.clock() < blastFocus.untilTime then
		return blastFocus.at
	end
	local followed = ArenaContext.followUserId and ArenaContext.tanks[ArenaContext.followUserId]
	if followed and followed.alive then
		return Vector2.new(followed.displayX, followed.displayY + TankConfig.BodySize.Y)
	end
	local current = ArenaContext.turn
	local tank = if current then ArenaContext.tanks[current.userId] else nil
	-- In a team turn the player's side aims at once, so the camera stays on their own tank.
	if current and current.userIds and ArenaContext.InTurn(ArenaContext.MyId()) then
		tank = ArenaContext.MyTank()
	end
	if not tank or not tank.alive then
		tank = ArenaContext.MyTank()
	end
	if tank then
		return Vector2.new(tank.displayX, tank.displayY + TankConfig.BodySize.Y)
	end
	return nil
end

-- The HUD may report how many pixels its bottom dock covers; otherwise assume a typical dock.
local function floorScreenFraction(): number
	local hud = Loader.ArenaHudController
	local camera = Workspace.CurrentCamera
	local inset = if hud and type(hud.GetBottomInset) == "function" then hud:GetBottomInset() else nil
	if type(inset) ~= "number" or not camera or camera.ViewportSize.Y <= 0 then
		return CAMERA_FLOOR_SCREEN
	end
	return math.clamp(inset / camera.ViewportSize.Y + CAMERA_FLOOR_GAP, CAMERA_FLOOR_GAP, CAMERA_FLOOR_MAX)
end

-- Keeps the view inside the map sideways, the floor just above the HUD dock, and the top no higher than the
-- widest view's (the backdrop art is drawn to fill exactly that), so nothing past the map edges, under the scenery's
-- water or above its art is ever on screen.
local function clampFocus(focus: Vector2, halfWidth: number, halfHeight: number, floorFraction: number): Vector2
	local left, right = shownSpan()
	local x = if halfWidth * 2 >= right - left
		then (left + right) / 2
		else math.clamp(focus.X, left + halfWidth, right - halfWidth)
	local widthShare = arenaWidth() / (ArenaConfig.Columns * ArenaConfig.ColumnWidth)
	local ceiling = CAMERA.MaxViewHeight * math.max(1, widthShare) * (1 - floorFraction)
	local y = math.max(math.min(focus.Y, ceiling - halfHeight), halfHeight * (1 - 2 * floorFraction))
	return Vector2.new(x, y)
end

-- The mean height of the alive tanks other than the one at `followed`, or nil when there are none.
local function rivalHeight(followed: Vector2): number?
	local sum, count = 0, 0
	for _, tank in ArenaContext.tankOrder do
		if tank.alive and math.abs(tank.displayX - followed.X) > 0.5 then
			sum += tank.displayY + TankConfig.BodySize.Y
			count += 1
		end
	end
	return if count > 0 then sum / count else nil
end

-- While the player aims, the view leans up and sideways to take the aim guide in. It never zooms for it: the view
-- changing size under a drag made the aim hard to control.
local function aimFocus(target: Vector2, halfWidth: number, halfHeight: number, floorFraction: number): Vector2
	local bounds, mine = ArenaContext.aimBounds, ArenaContext.MyTank()
	if not bounds or not mine then
		return target
	end
	local left, right = math.min(bounds.left, mine.displayX), math.max(bounds.right, mine.displayX)
	local x = target.X
	if right - left + 2 * TANK_ROOM <= halfWidth * 2 then
		x = math.clamp(x, right + TANK_ROOM - halfWidth, left - TANK_ROOM + halfWidth)
	end
	-- Lifted for the guide only as far as the tank stays above the HUD.
	local highest = mine.displayY - TANK_ROOM + halfHeight * (1 - 2 * floorFraction)
	local y = math.max(target.Y, math.min(bounds.top + AIM_HEADROOM - halfHeight, highest))
	return Vector2.new(x, y)
end

function ArenaCamera.WheelZoom(delta: number)
	setViewWidth(ArenaContext.zoomGoal * CAMERA_WHEEL_ZOOM ^ -delta)
end

-- Drags the view by `pixels` of pointer movement, the ground following the pointer.
function ArenaCamera.Pan(pixels: Vector2)
	local camera = Workspace.CurrentCamera
	if not camera or camera.ViewportSize.X <= 0 then
		return
	end
	local studsPerPixel = ArenaContext.viewWidth / camera.ViewportSize.X
	panOffset += Vector2.new(-pixels.X, pixels.Y) * studsPerPixel
end

function ArenaCamera.BeginPinch()
	pinchStartWidth = ArenaContext.zoomGoal
end

function ArenaCamera.Pinch(scale: number)
	setViewWidth(pinchStartWidth / scale)
end

function ArenaCamera.Update(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera or not ArenaContext.inArena then
		return
	end
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end
	local stageCamera = ArenaContext.stageCamera
	local fov = CAMERA.Fov
	if math.abs(camera.FieldOfView - fov) > 1e-3 then
		camera.FieldOfView = fov
	end
	if stageCamera then
		camera.CFrame = ArenaScale.OutFrame(stageCamera)
		return
	end
	local now = os.clock()
	local settle = CAMERA.CinematicSettleSeconds
	local aspect = viewAspect()
	local framedAt, framedWidth = FxCamera.Framing()
	if framedAt then
		cinematicUntil = now + settle
	end
	local blend = math.clamp((cinematicUntil - now) / settle, 0, 1)
	local zoomGoal = clampViewWidth(ArenaContext.zoomGoal, aspect)
	local floorFraction = floorScreenFraction()
	local goal = if framedWidth then clampViewWidth(framedWidth, aspect) else zoomGoal
	local logWidth
	logWidth, zoomVelocity = springScalar(
		math.log(math.max(ArenaContext.viewWidth, 1)),
		math.log(goal),
		zoomVelocity,
		blendTo(CAMERA.ZoomSeconds, CAMERA.CinematicZoomSeconds, blend),
		math.log(blendTo(CAMERA.ZoomMaxRate, CAMERA.CinematicZoomMaxRate, blend)),
		dt
	)
	local viewWidth = clampViewWidth(math.exp(logWidth), aspect)
	ArenaContext.zoomGoal, ArenaContext.viewWidth = zoomGoal, viewWidth
	local halfWidth = viewWidth / 2
	local halfHeight = halfWidth / aspect
	local followed = focusTarget()
	if followed then
		local rivals = rivalHeight(followed)
		if rivals then
			followed = Vector2.new(followed.X, followed.Y + (rivals - followed.Y) * CAMERA_RIVAL_PULL)
		end
	end
	local target = framedAt or followed or Vector2.new(arenaWidth() / 2, ArenaConfig.MaxHeight / 2)
	if not framedAt then
		if not ArenaContext.drag then
			aimLean = aimFocus(target, halfWidth, halfHeight, floorFraction) - target
		end
		target += aimLean
	end
	local blastFocus = ArenaContext.blastFocus
	local action = framedAt or ArenaContext.shellFocus or (blastFocus and now < blastFocus.untilTime)
	if action or panTurn ~= ArenaContext.turnNumber then
		panOffset = Vector2.zero
		panTurn = ArenaContext.turnNumber
	end
	local unpanned = clampFocus(target, halfWidth, halfHeight, floorFraction)
	target = clampFocus(target + panOffset, halfWidth, halfHeight, floorFraction)
	-- Kept to what the map edges allow, so dragging past an edge never has to be dragged back first.
	panOffset = target - unpanned
	if lastTarget and (target - lastTarget).Magnitude > CAMERA.JumpShare * viewWidth then
		cinematicUntil = now + settle
		blend = 1
	end
	lastTarget = target

	local focus = target
	if cameraFocus then
		focus, panVelocity = springStep(
			cameraFocus,
			target,
			panVelocity,
			blendTo(CAMERA.FollowSeconds, CAMERA.CinematicFollowSeconds, blend),
			blendTo(CAMERA.FollowMaxSpeed, CAMERA.CinematicMaxSpeed, blend) * viewWidth,
			dt
		)
	end
	local clamped = clampFocus(focus, halfWidth, halfHeight, floorFraction)
	panVelocity = Vector2.new(
		if clamped.X ~= focus.X then 0 else panVelocity.X,
		if clamped.Y ~= focus.Y then 0 else panVelocity.Y
	)
	cameraFocus = clamped
	focus = clamped

	local distance = halfHeight / math.tan(math.rad(fov / 2))
	local center = ArenaContext.WorldPosition(focus.X, focus.Y)
	camera.CFrame = ArenaScale.OutFrame(CFrame.lookAt(center + Vector3.new(0, 0, distance), center))
end

-- Every match opens on the whole map; the wheel and pinch zoom in.
function ArenaCamera.Reset()
	cameraFocus, lastTarget = nil, nil
	panVelocity, zoomVelocity, cinematicUntil = Vector2.zero, 0, 0
	panOffset, panTurn, aimLean = Vector2.zero, nil, Vector2.zero
	local aspect = viewAspect()
	local opening = clampViewWidth(maxViewWidth(aspect) / CAMERA_OPEN_ZOOM, aspect)
	ArenaContext.zoomGoal, ArenaContext.viewWidth = opening, opening
end

return ArenaCamera
