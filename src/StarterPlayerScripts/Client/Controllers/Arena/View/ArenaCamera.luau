--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local ArenaContext = require(script.Parent:WaitForChild("ArenaContext"))
local FxCamera = require(script.Parent.Parent:WaitForChild("Fx"):WaitForChild("FxCamera"))

local CAMERA_FOV = 20
local CAMERA_MIN_WIDTH = 80
local CAMERA_MAX_HEIGHT = 400
local CAMERA_FOLLOW = 5
local CAMERA_ZOOM_RATE = 10
local CAMERA_FLOOR_SCREEN = 0.22
local CAMERA_FLOOR_GAP = 0.03
local CAMERA_FLOOR_MAX = 0.35
local CAMERA_WHEEL_ZOOM = 1.15
local CAMERA_OPEN_ZOOM = 1

local ArenaCamera = {}

local cameraFocus: Vector2? = nil
local pinchStartWidth = ArenaContext.BaseViewWidth

local function viewAspect(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 16 / 9
	end
	local size = camera.ViewportSize
	return size.X / math.max(1, size.Y)
end

-- Never wider than the map, and on a tall screen never so tall that the view runs past the water below.
local function maxViewWidth(aspect: number): number
	return math.min(Terrain.Width(), CAMERA_MAX_HEIGHT * aspect)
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
	local current = ArenaContext.turn
	local tank = if current then ArenaContext.tanks[current.userId] else nil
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

-- Keeps the view inside the map sideways and the floor just above the HUD dock, so nothing past the map
-- edges or under the scenery's water is ever on screen.
local function clampFocus(focus: Vector2, halfWidth: number, halfHeight: number, floorFraction: number): Vector2
	local arenaWidth = Terrain.Width()
	local x = if halfWidth * 2 >= arenaWidth
		then arenaWidth / 2
		else math.clamp(focus.X, halfWidth, arenaWidth - halfWidth)
	local y = math.max(focus.Y, halfHeight * (1 - 2 * floorFraction))
	return Vector2.new(x, y)
end

function ArenaCamera.WheelZoom(delta: number)
	setViewWidth(ArenaContext.zoomGoal * CAMERA_WHEEL_ZOOM ^ -delta)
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
	if camera.FieldOfView ~= CAMERA_FOV then
		camera.FieldOfView = CAMERA_FOV
	end
	local stageCamera = ArenaContext.stageCamera
	if stageCamera then
		camera.CFrame = stageCamera
		return
	end
	local aspect = viewAspect()
	local framedAt, framedWidth = FxCamera.Framing()
	local zoomGoal = clampViewWidth(ArenaContext.zoomGoal, aspect)
	local goal = if framedWidth then clampViewWidth(framedWidth, aspect) else zoomGoal
	local viewWidth = ArenaContext.viewWidth
	viewWidth = clampViewWidth(viewWidth + (goal - viewWidth) * (1 - math.exp(-CAMERA_ZOOM_RATE * dt)), aspect)
	ArenaContext.zoomGoal, ArenaContext.viewWidth = zoomGoal, viewWidth
	local halfWidth = viewWidth / 2
	local halfHeight = halfWidth / aspect
	local floorFraction = floorScreenFraction()
	local target = framedAt or focusTarget() or Vector2.new(Terrain.Width() / 2, ArenaConfig.MaxHeight / 2)
	target = clampFocus(target, halfWidth, halfHeight, floorFraction)

	local focus = if cameraFocus then cameraFocus:Lerp(target, 1 - math.exp(-CAMERA_FOLLOW * dt)) else target
	focus = clampFocus(focus, halfWidth, halfHeight, floorFraction)
	cameraFocus = focus

	local distance = halfHeight / math.tan(math.rad(CAMERA_FOV / 2))
	local center = ArenaContext.WorldPosition(focus.X, focus.Y)
	camera.CFrame = CFrame.lookAt(center + Vector3.new(0, 0, distance), center)
end

-- Every match opens on the whole map; the wheel and pinch zoom in.
function ArenaCamera.Reset()
	cameraFocus = nil
	local aspect = viewAspect()
	local opening = clampViewWidth(maxViewWidth(aspect) / CAMERA_OPEN_ZOOM, aspect)
	ArenaContext.zoomGoal, ArenaContext.viewWidth = opening, opening
end

return ArenaCamera
