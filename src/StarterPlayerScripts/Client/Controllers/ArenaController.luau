--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local TankModel = require(script.Parent:WaitForChild("TankModel"))

local ArenaState = Packet("ArenaState")
local RequestArenaState = Packet("RequestArenaState")
local TurnState = Packet("TurnState")
local AimUpdate = Packet("AimUpdate")
local MoveIntent = Packet("MoveIntent")
local FireShot = Packet("FireShot")
local ShotFired = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local TankUpdate = Packet("TankUpdate")
local ShotResult = Packet("ShotResult")
local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")
local LeaveMatch = Packet("LeaveMatch")

local CAMERA_FOV = 20
local CAMERA_VIEW_WIDTH = 150
local CAMERA_MIN_WIDTH = 80
local CAMERA_MAX_HEIGHT = 400
local CAMERA_FOLLOW = 5
local CAMERA_ZOOM_RATE = 10
local CAMERA_FLOOR_SCREEN = 0.22
local CAMERA_FLOOR_GAP = 0.03
local CAMERA_FLOOR_MAX = 0.35
local CAMERA_WHEEL_ZOOM = 1.15
local TAG_WIDTH = 120
local TAG_HEIGHT = 58
local TAG_COMPACT_HEIGHT = 36
local TAG_CLEARANCE = 4.2
local TAG_MIN_SCALE = 0.6
local TAG_MAX_SCALE = 1.1
local TAG_COMPACT_ZOOM = 1.7
local TAG_REFERENCE_HEIGHT = 720
local TAG_SCREEN_MIN = 0.75
local BLAST_HOLD_SECONDS = 1.2
local ANGLE_RATE = 45
local POWER_RATE = 35
local MOVE_REFRESH = 0.2
local TANK_GLIDE = 12
local AIM_DOTS = 10
local AIM_DOT_SECONDS = 0.05
local AIM_DOT_SIZE = 0.7
local MARKER_BOB = 0.6
local EDGE_ARROW_INSET = 16
local MY_NAME_COLOR = Color3.fromRGB(255, 226, 120)
local AIM_RING_SCREEN = 0.2
local AIM_KNOB_SIZE = 26
local AIM_LINE_WIDTH = 5
local AIM_IDLE_TRANSPARENCY = 0.55
local AIM_LOW_COLOR = Color3.fromRGB(255, 226, 120)
local AIM_HIGH_COLOR = Color3.fromRGB(240, 80, 60)
local RECOIL_STUDS = 1.2
local RECOIL_SECONDS = 0.25
local DIRT_COLOR = Color3.fromRGB(122, 90, 62)
local DUG_SHADE = 0.12
local DUG_EDGE_SHADE = 0.3
local EDGE_SHADE = 0.3
local DEEP_SHADE = 0.3
local EDGE_BAND = 0.6
local GRASS_BAND = 2.6
local DEEP_BAND = 14
local BAND_OVERLAP = 0.4
local SEAM_OVERLAP = 0.03
local GROUND_SHEET = 0.12
local GROUND_FRONT_Z = 4.7
local LAYER_STEP = 0.35
local FLAT_EPSILON = 0.01

type TankView = {
	userId: number,
	name: string,
	x: number,
	y: number,
	angle: number,
	power: number,
	health: number,
	maxHealth: number,
	fuel: number,
	maxFuel: number,
	alive: boolean,
	ammo: { [string]: number },
	color: Color3,
	team: number,
	displayX: number,
	displayY: number,
	model: TankModel.Model?,
	billboard: BillboardGui?,
	tagScale: UIScale?,
	tagRoot: Frame?,
	label: TextLabel?,
	back: Frame?,
	marker: TextLabel?,
	bar: Frame?,
	arrow: TextLabel?,
	recoilAt: number?,
}

local ArenaController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local folder: Folder? = nil
type Piece = { body: Part, slope: WedgePart }
type Layer = { offset: number, depth: number?, z: number, dug: Color3?, pieces: { Piece } }

local groundLayers: { Layer } = {}
local heights: Terrain.Heights = {}
local origin = Vector3.zero
local tanks: { [number]: TankView } = {}
local tankOrder: { TankView } = {}
local inArena = false
local roundPhase = "Lobby"
local roundTimer: TimerKit.Timer = TimerKit.Start(0)
local turn: { userId: number, timer: TimerKit.Timer, wind: number }? = nil
local angle = TankConfig.AngleStart
local power = TankConfig.PowerStart
local weaponId = WeaponConfig.Default
local held = { angle = 0, power = 0, move = 0 }
local lastAimSend = 0
local lastMoveSend = 0
local lastSentMove = 0
local waitingForShot = false
local shotActive = false
local viewWidth = CAMERA_VIEW_WIDTH
local zoomGoal = CAMERA_VIEW_WIDTH
local tagLayout = { width = 0, viewport = Vector2.zero }
local cameraFocus: Vector2? = nil
local shellFocus: Vector2? = nil
local blastFocus: { at: Vector2, untilTime: number }? = nil
local pinchStartWidth = viewWidth
local aimDots: { Part } = {}
local aimRing: { root: Frame, circle: Frame, stroke: UIStroke, line: Frame, knob: Frame, readout: TextLabel }? = nil
local drag: { input: InputObject, angle: number, power: number }? = nil

local function worldPosition(x: number, y: number): Vector3
	return origin + Vector3.new(x, y, 0)
end

local function myTank(): TankView?
	return tanks[player.UserId]
end

local function isMyTurn(): boolean
	return turn ~= nil and turn.userId == player.UserId and not shotActive
end

local function makePart(size: Vector3, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Size = size
	part.Color = color
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- The ground is the same polyline Terrain.HeightAt samples: flat ends at the map edges, then one
-- point per column centre. Segment k joins point k and k + 1, so column c touches segments c and c + 1.
local function surfacePoint(index: number): Vector2
	local count = ArenaConfig.Columns
	if index <= 1 then
		return Vector2.new(0, heights[1])
	elseif index >= count + 2 then
		return Vector2.new(Terrain.Width(), heights[count])
	end
	return Vector2.new(Terrain.ColumnCenter(index - 1), heights[index - 1])
end

local function heightJustPast(point: Vector2, toward: Vector2?): number?
	if not toward or toward.X == point.X then
		return nil
	end
	return point.Y + (toward.Y - point.Y) * SEAM_OVERLAP / math.abs(toward.X - point.X)
end

-- Pieces overlap their neighbours by a hair so no background shows through rounding cracks. A body only
-- reaches into the next span where that span's surface stays above it, so the overlap never pokes out.
local function paintPiece(piece: Piece, layer: Layer, a: Vector2, b: Vector2, leftY: number?, rightY: number?)
	local run = b.X - a.X
	local low, high = math.min(a.Y, b.Y), math.max(a.Y, b.Y)
	local depth = layer.depth
	local bottom = if depth then math.max(0, low - depth - BAND_OVERLAP) else 0

	local body = piece.body
	body.Transparency = if low > bottom then 0 else 1
	if low > bottom then
		local left = if leftY and leftY >= low then SEAM_OVERLAP else 0
		local right = if rightY and rightY >= low then SEAM_OVERLAP else 0
		local width = run + left + right
		body.Size = Vector3.new(width, low - bottom, GROUND_SHEET)
		body.Position = origin + Vector3.new(a.X - left + width / 2, (low + bottom) / 2, layer.z)
	end

	local slope = piece.slope
	local showSlope = high - low >= FLAT_EPSILON and high > 0
	slope.Transparency = if showSlope then 0 else 1
	if showSlope then
		local base = low - SEAM_OVERLAP
		local rise = high - base
		-- A wedge's tall face is its local +Z; point that at the higher end, with local Y up.
		local depthAxis = if b.Y > a.Y then Vector3.new(0, 0, -1) else Vector3.new(0, 0, 1)
		slope.Size = Vector3.new(GROUND_SHEET, rise, run)
		slope.CFrame =
			CFrame.fromMatrix(origin + Vector3.new((a.X + b.X) / 2, base + rise / 2, layer.z), depthAxis, Vector3.yAxis)
	end
end

local function paintSegment(index: number)
	local a, b = surfacePoint(index), surfacePoint(index + 1)
	local before = if index > 1 then surfacePoint(index - 1) else nil
	local after = if index + 2 <= ArenaConfig.Columns + 2 then surfacePoint(index + 2) else nil
	local leftY, rightY = heightJustPast(a, before), heightJustPast(b, after)
	for _, layer in groundLayers do
		local piece = layer.pieces[index]
		if piece then
			local drop = Vector2.new(0, layer.offset)
			local shiftedLeft = if leftY then leftY - layer.offset else nil
			local shiftedRight = if rightY then rightY - layer.offset else nil
			paintPiece(piece, layer, a - drop, b - drop, shiftedLeft, shiftedRight)
		end
	end
end

local function markDug(index: number)
	for _, layer in groundLayers do
		local piece = layer.pieces[index]
		if piece and layer.dug then
			piece.body.Color = layer.dug
			piece.slope.Color = layer.dug
		end
	end
end

local function makeWedge(color: Color3, parent: Instance): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Anchored = true
	wedge.CanCollide = false
	wedge.CanQuery = false
	wedge.CanTouch = false
	wedge.CastShadow = false
	wedge.Material = Enum.Material.SmoothPlastic
	wedge.Color = color
	wedge.Parent = parent
	return wedge
end

-- Paper-thin flat sheets in front of the tanks, deepest band nearest the camera, so each band covers the one
-- above it below its own top line. Only the front faces are ever seen, so the ground reads as flat 2D art.
-- Each band but the last stops a little under the next band's top line, which keeps the overlap (and any
-- depth fighting at far zoom) to a thin strip.
local function buildGround(container: Instance, grassColor: Color3, dirtColor: Color3)
	local white, black = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
	local bands = {
		{ offset = 0, color = grassColor:Lerp(white, EDGE_SHADE), dug = dirtColor:Lerp(white, DUG_EDGE_SHADE) },
		{ offset = EDGE_BAND, color = grassColor, dug = dirtColor:Lerp(white, DUG_SHADE) },
		{ offset = GRASS_BAND, color = dirtColor },
		{ offset = DEEP_BAND, color = dirtColor:Lerp(black, DEEP_SHADE) },
	}
	for order, band in bands do
		local following = bands[order + 1]
		local layer: Layer = {
			offset = band.offset,
			depth = if following then following.offset - band.offset else nil,
			z = GROUND_FRONT_Z - (#bands - order) * LAYER_STEP,
			dug = band.dug,
			pieces = {},
		}
		for index = 1, ArenaConfig.Columns + 1 do
			local body = makePart(Vector3.one, band.color, container)
			body.Name = `Ground{order}_{index}`
			local slope = makeWedge(band.color, container)
			slope.Name = `Slope{order}_{index}`
			layer.pieces[index] = { body = body, slope = slope }
		end
		groundLayers[order] = layer
	end
	for index = 1, ArenaConfig.Columns + 1 do
		paintSegment(index)
	end
end

local function placeTank(tank: TankView)
	local model = tank.model
	if not model then
		return
	end
	local x, halfWidth = tank.displayX, TankConfig.BodySize.X / 2
	TankModel.Pose(
		model,
		worldPosition(x, tank.displayY),
		Terrain.HeightAt(heights, x - halfWidth),
		Terrain.HeightAt(heights, x + halfWidth),
		tank.angle,
		not tank.alive
	)
	local recoilAt = tank.recoilAt
	if recoilAt and tank.alive then
		local t = (os.clock() - recoilAt) / RECOIL_SECONDS
		if t < 1 then
			model.barrel.CFrame *= CFrame.new(-RECOIL_STUDS * (1 - t) ^ 2, 0, 0)
		else
			tank.recoilAt = nil
		end
	end
	if tank.billboard then
		tank.billboard.Enabled = tank.alive
	end
	if tank.bar then
		tank.bar.Size = UDim2.fromScale(math.clamp(tank.health / math.max(1, tank.maxHealth), 0, 1), 1)
	end
end

local function layoutTag(tank: TankView, scale: number, compact: boolean, studsPerPixel: number)
	local billboard, root, uiScale, label, back = tank.billboard, tank.tagRoot, tank.tagScale, tank.label, tank.back
	if not billboard or not root or not uiScale or not label or not back then
		return
	end
	local isMe = tank.userId == player.UserId
	local showName = not compact or isMe
	local height = if showName then TAG_HEIGHT else TAG_COMPACT_HEIGHT
	local inset = if compact then 30 else 10
	label.Visible = showName
	label.Text = if not isMe then tank.name elseif compact then "You" else `{tank.name} (You)`
	back.Position = UDim2.fromOffset(inset, height - 14)
	back.Size = UDim2.new(1, -inset * 2, 0, 8)
	root.Size = UDim2.fromOffset(TAG_WIDTH, height)
	uiScale.Scale = scale
	billboard.Size = UDim2.fromOffset(TAG_WIDTH * scale, height * scale)
	billboard.StudsOffset = Vector3.new(0, TAG_CLEARANCE + height * scale / 2 * studsPerPixel, 0)
end

local function buildTank(tank: TankView, parent: Instance)
	local model = TankModel.Build(tank.color, parent, `Tank_{tank.userId}`)
	local isMe = tank.userId == player.UserId

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(TAG_WIDTH, TAG_HEIGHT)
	billboard.StudsOffset = Vector3.new(0, 5.5, 0)
	billboard.AlwaysOnTop = true
	billboard.Adornee = model.hull
	billboard.Parent = model.hull

	local root = Instance.new("Frame")
	root.Name = "Tag"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromOffset(TAG_WIDTH, TAG_HEIGHT)
	root.Parent = billboard
	local uiScale = Instance.new("UIScale")
	uiScale.Parent = root

	local marker = Instance.new("TextLabel")
	marker.BackgroundTransparency = 1
	marker.Size = UDim2.new(1, 0, 0, 22)
	marker.Font = Enum.Font.GothamBlack
	marker.TextSize = 22
	marker.TextColor3 = tank.color
	marker.TextStrokeTransparency = 0.3
	marker.Text = "▼"
	marker.Visible = false
	marker.Parent = root

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromOffset(0, 22)
	label.Size = UDim2.new(1, 0, 0, 18)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextColor3 = if isMe then MY_NAME_COLOR else Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.5
	label.Text = if isMe then `{tank.name} (You)` else tank.name
	label.Parent = root

	local back = Instance.new("Frame")
	back.BackgroundColor3 = Color3.fromRGB(30, 30, 34)
	back.BorderSizePixel = 0
	back.Position = UDim2.fromOffset(10, TAG_HEIGHT - 14)
	back.Size = UDim2.new(1, -20, 0, 8)
	back.Parent = root

	local bar = Instance.new("Frame")
	bar.BackgroundColor3 = Color3.fromRGB(96, 214, 120)
	bar.BorderSizePixel = 0
	bar.Size = UDim2.fromScale(1, 1)
	bar.Parent = back

	tank.model, tank.billboard, tank.marker, tank.bar = model, billboard, marker, bar
	tank.tagRoot, tank.tagScale, tank.label, tank.back = root, uiScale, label, back
	placeTank(tank)
end

local function buildArrow(tank: TankView, screen: ScreenGui)
	local arrow = Instance.new("TextLabel")
	arrow.Name = `Arrow_{tank.userId}`
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	arrow.BackgroundTransparency = 0.35
	arrow.Size = UDim2.fromOffset(130, 30)
	arrow.Font = Enum.Font.GothamBold
	arrow.TextSize = 15
	arrow.TextColor3 = tank.color
	arrow.TextStrokeTransparency = 0.6
	arrow.Visible = false
	arrow.Parent = screen
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = arrow
	tank.arrow = arrow
end

local function mergeTank(data: any)
	if type(data) ~= "table" or type(data.userId) ~= "number" then
		return
	end
	local tank = tanks[data.userId]
	if not tank then
		return
	end
	if type(data.x) == "number" then
		tank.x = data.x
	end
	if type(data.y) == "number" then
		tank.y = data.y
	end
	if type(data.health) == "number" then
		tank.health = data.health
	end
	if type(data.maxHealth) == "number" then
		tank.maxHealth = data.maxHealth
	end
	if type(data.fuel) == "number" then
		tank.fuel = data.fuel
	end
	if type(data.maxFuel) == "number" then
		tank.maxFuel = data.maxFuel
	end
	if type(data.alive) == "boolean" then
		tank.alive = data.alive
	end
	if type(data.ammo) == "table" then
		tank.ammo = data.ammo
	end
	if type(data.angle) == "number" and data.userId ~= player.UserId then
		tank.angle = data.angle
	end
	if type(data.power) == "number" and data.userId ~= player.UserId then
		tank.power = data.power
	end
	placeTank(tank)
end

local function fireCurrentShot()
	if not isMyTurn() or waitingForShot then
		return
	end
	waitingForShot = true
	FireShot:Fire({ angle = angle, power = power, weaponId = weaponId })
end

local function selectWeapon(id: string)
	if WeaponConfig.Weapons[id] then
		weaponId = id
	end
end

local function cycleWeapon(step: number)
	local order = WeaponConfig.Order
	local index = table.find(order, weaponId) or 1
	weaponId = order[(index - 1 + step) % #order + 1]
end

local function bannerText(): (string, number)
	if roundPhase == "Countdown" then
		return `Starting in {math.ceil(TimerKit.Remaining(roundTimer))}`, 0
	end
	local current = turn
	if not current then
		return "", 0
	end
	if shotActive then
		return "Incoming...", 0
	end
	local seconds = math.max(0, math.ceil(TimerKit.Remaining(current.timer)))
	local who = if current.userId == player.UserId
		then "Your turn"
		else `{tanks[current.userId] and tanks[current.userId].name or "..."}'s turn`
	local fraction = TimerKit.Remaining(current.timer) / math.max(0.001, current.timer.duration)
	return `{who} · {seconds}s`, math.clamp(fraction, 0, 1)
end

local function refreshHud()
	local hud = Loader.ArenaHudController
	if not hud then
		return
	end
	hud:SetVisible(inArena)
	if not inArena then
		return
	end

	local mine = myTank()
	local text, fraction = bannerText()
	hud:Update({
		banner = text,
		myTurn = isMyTurn(),
		turnFraction = fraction,
		wind = if turn then turn.wind else 0,
		participant = mine ~= nil,
		alive = mine ~= nil and mine.alive,
		canFire = isMyTurn() and mine ~= nil and mine.alive and not waitingForShot,
		health = if mine then mine.health else 0,
		maxHealth = if mine then mine.maxHealth else 1,
		fuel = if mine then mine.fuel else 0,
		maxFuel = if mine then mine.maxFuel else 1,
		angle = angle,
		power = power,
		weaponId = weaponId,
		ammo = if mine then mine.ammo else {},
		rows = tankOrder :: any,
		meUserId = player.UserId,
	})
end

local function bindHudHandlers()
	Loader.ArenaHudController:SetHandlers({
		hold = function(key: string, value: number)
			if key == "angle" or key == "power" or key == "move" then
				held[key] = value
			end
		end,
		fire = fireCurrentShot,
		weapon = selectWeapon,
		leave = function()
			LeaveMatch:Fire({})
		end,
	})
end

local function clearArena()
	janitor:Cleanup()
	folder = nil
	table.clear(groundLayers)
	table.clear(tanks)
	table.clear(tankOrder)
	heights = {}
	table.clear(aimDots)
	aimRing, drag = nil, nil
	turn = nil
	inArena = false
	shotActive = false
	waitingForShot = false
	cameraFocus, shellFocus, blastFocus = nil, nil, nil
	tagLayout.width = 0
	table.clear(held)
	held.angle, held.power, held.move = 0, 0, 0
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
	end
	refreshHud()
end

local function buildAimRing(screen: ScreenGui)
	local root = Instance.new("Frame")
	root.Name = "AimRing"
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.BackgroundTransparency = 1
	root.Visible = false
	root.Parent = screen

	local circle = Instance.new("Frame")
	circle.Name = "Circle"
	circle.Size = UDim2.fromScale(1, 1)
	circle.BackgroundColor3 = Color3.new(1, 1, 1)
	circle.BackgroundTransparency = 0.9
	circle.Parent = root
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = circle
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Thickness = 2
	stroke.Parent = circle

	local line = Instance.new("Frame")
	line.Name = "Line"
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.BorderSizePixel = 0
	line.Parent = root
	local lineCorner = Instance.new("UICorner")
	lineCorner.CornerRadius = UDim.new(0.5, 0)
	lineCorner.Parent = line

	local knob = Instance.new("Frame")
	knob.Name = "Knob"
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Size = UDim2.fromOffset(AIM_KNOB_SIZE, AIM_KNOB_SIZE)
	knob.Parent = root
	local knobCorner = Instance.new("UICorner")
	knobCorner.CornerRadius = UDim.new(0.5, 0)
	knobCorner.Parent = knob
	local knobStroke = Instance.new("UIStroke")
	knobStroke.Color = Color3.new(0, 0, 0)
	knobStroke.Thickness = 2
	knobStroke.Transparency = 0.3
	knobStroke.Parent = knob

	local readout = Instance.new("TextLabel")
	readout.Name = "Readout"
	readout.AnchorPoint = Vector2.new(0.5, 1)
	readout.BackgroundTransparency = 1
	readout.Size = UDim2.fromOffset(140, 24)
	readout.Font = Enum.Font.GothamBlack
	readout.TextSize = 18
	readout.TextColor3 = Color3.new(1, 1, 1)
	readout.TextStrokeTransparency = 0.4
	readout.Parent = root

	aimRing = { root = root, circle = circle, stroke = stroke, line = line, knob = knob, readout = readout }
end

local function buildArena(data: { [string]: any })
	clearArena()
	local heightsData, originData, tankData = data.heights, data.origin, data.tanks
	if type(heightsData) ~= "table" or typeof(originData) ~= "Vector3" or type(tankData) ~= "table" then
		return
	end

	local isParticipant = false
	for _, row in tankData do
		if type(row) == "table" and row.userId == player.UserId then
			isParticipant = true
		end
	end
	if not isParticipant then
		return
	end

	heights = heightsData
	origin = originData
	local container = janitor:Add(Instance.new("Folder"), "Destroy") :: Folder
	container.Name = "ArenaView"
	container.Parent = Workspace
	folder = container

	local themes = SceneryConfig.Themes
	local seed = if type(data.seed) == "number" then data.seed else 0
	-- Same pick as ArenaSceneryController so the ground matches the backdrop.
	local theme = themes[seed % #themes + 1]
	buildGround(container, theme.tuft, DIRT_COLOR:Lerp(theme.bedrock, 0.35))

	for index, row in tankData do
		if type(row) == "table" and type(row.userId) == "number" then
			local team = if type(row.team) == "number" then row.team else 0
			local view: TankView = {
				userId = row.userId,
				name = tostring(row.name or "Tank"),
				x = row.x,
				y = row.y,
				angle = row.angle,
				power = row.power,
				health = row.health,
				maxHealth = row.maxHealth,
				fuel = row.fuel,
				maxFuel = row.maxFuel,
				alive = row.alive == true,
				ammo = if type(row.ammo) == "table" then row.ammo else {},
				color = UiTheme.TeamColor(team, index),
				team = team,
				displayX = row.x,
				displayY = row.y,
			}
			tanks[view.userId] = view
			table.insert(tankOrder, view)
			buildTank(view, container)
		end
	end

	local screen = janitor:Add(UiTheme.Screen("ArenaMarkers", 5, true), "Destroy") :: ScreenGui
	for _, tank in tankOrder do
		if tank.userId ~= player.UserId then
			buildArrow(tank, screen)
		end
	end
	buildAimRing(screen)

	for index = 1, AIM_DOTS do
		local dot = makePart(Vector3.one * AIM_DOT_SIZE, Color3.new(1, 1, 1), container)
		dot.Name = `AimDot_{index}`
		dot.Shape = Enum.PartType.Ball
		dot.Material = Enum.Material.Neon
		dot.Transparency = 1
		aimDots[index] = dot
	end

	local mine = tanks[player.UserId]
	angle, power = mine.angle, mine.power
	weaponId = WeaponConfig.Default
	inArena = true
	refreshHud()
end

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
	zoomGoal = clampViewWidth(width, viewAspect())
end

local function focusTarget(): Vector2?
	if shellFocus then
		return shellFocus
	end
	if blastFocus and os.clock() < blastFocus.untilTime then
		return blastFocus.at
	end
	local current = turn
	local tank = if current then tanks[current.userId] else nil
	if not tank or not tank.alive then
		tank = myTank()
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

local function updateCamera(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera or not inArena then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = CAMERA_FOV
	local aspect = viewAspect()
	zoomGoal = clampViewWidth(zoomGoal, aspect)
	viewWidth = clampViewWidth(viewWidth + (zoomGoal - viewWidth) * (1 - math.exp(-CAMERA_ZOOM_RATE * dt)), aspect)
	local halfWidth = viewWidth / 2
	local halfHeight = halfWidth / aspect
	local floorFraction = floorScreenFraction()
	local target = focusTarget() or Vector2.new(Terrain.Width() / 2, ArenaConfig.MaxHeight / 2)
	target = clampFocus(target, halfWidth, halfHeight, floorFraction)

	local focus = cameraFocus
	if focus then
		focus = focus:Lerp(target, 1 - math.exp(-CAMERA_FOLLOW * dt))
	else
		focus = target
	end
	focus = clampFocus(focus, halfWidth, halfHeight, floorFraction)
	cameraFocus = focus

	local distance = halfHeight / math.tan(math.rad(CAMERA_FOV / 2))
	local center = worldPosition(focus.X, focus.Y)
	camera.CFrame = CFrame.lookAt(center + Vector3.new(0, 0, distance), center)
end

local function sendAim(force: boolean?)
	local now = os.clock()
	if not force and now - lastAimSend < TankConfig.AimSendGap then
		return
	end
	lastAimSend = now
	AimUpdate:Fire({ angle = angle, power = power })
end

local function aimPivotOnScreen(): (Vector2?, number)
	local camera = Workspace.CurrentCamera
	local mine = myTank()
	if not camera or not mine then
		return nil, 0
	end
	local point = camera:WorldToViewportPoint(worldPosition(mine.displayX, mine.displayY + TankConfig.BodySize.Y))
	return Vector2.new(point.X, point.Y), camera.ViewportSize.Y * AIM_RING_SCREEN
end

local function canAim(): boolean
	local mine = myTank()
	return isMyTurn() and not waitingForShot and mine ~= nil and mine.alive
end

local function aimFromScreen(screenPosition: Vector3)
	local pivot, radius = aimPivotOnScreen()
	local mine = myTank()
	if not pivot or not mine or radius <= 0 then
		return
	end
	-- Input positions exclude the top bar inset; WorldToViewportPoint includes it.
	local inset = GuiService:GetGuiInset()
	local offset = Vector2.new(screenPosition.X, screenPosition.Y) + inset - pivot
	if offset.Magnitude < 1 then
		return
	end
	local degrees = math.deg(math.atan2(-offset.Y, offset.X))
	if degrees < 0 then
		degrees = if offset.X >= 0 then TankConfig.AngleMin else TankConfig.AngleMax
	end
	angle = math.clamp(degrees, TankConfig.AngleMin, TankConfig.AngleMax)
	power = math.clamp(offset.Magnitude / radius * TankConfig.PowerMax, TankConfig.PowerMin, TankConfig.PowerMax)
	mine.angle, mine.power = angle, power
	placeTank(mine)
	sendAim()
end

local function updateAimRing()
	local ring = aimRing
	if not ring then
		return
	end
	local pivot, radius = aimPivotOnScreen()
	ring.root.Visible = pivot ~= nil and canAim()
	if not pivot or not ring.root.Visible then
		return
	end

	ring.root.Position = UDim2.fromOffset(pivot.X, pivot.Y)
	ring.root.Size = UDim2.fromOffset(radius * 2, radius * 2)
	local active = drag ~= nil
	ring.stroke.Transparency = if active then 0.1 else AIM_IDLE_TRANSPARENCY
	ring.circle.BackgroundTransparency = if active then 0.82 else 0.92

	local fraction = power / TankConfig.PowerMax
	local radians = math.rad(angle)
	local reach = Vector2.new(math.cos(radians), -math.sin(radians)) * radius * fraction
	local color = AIM_LOW_COLOR:Lerp(AIM_HIGH_COLOR, fraction)
	ring.line.Size = UDim2.fromOffset(reach.Magnitude, AIM_LINE_WIDTH)
	ring.line.Position = UDim2.new(0.5, reach.X / 2, 0.5, reach.Y / 2)
	ring.line.Rotation = -angle
	ring.line.BackgroundColor3 = color
	ring.knob.Position = UDim2.new(0.5, reach.X, 0.5, reach.Y)
	ring.knob.BackgroundColor3 = color
	ring.readout.Position = UDim2.new(0.5, reach.X, 0.5, reach.Y - AIM_KNOB_SIZE / 2 - 4)
	ring.readout.Text = `{math.floor(angle + 0.5)}°  ·  {math.floor(power + 0.5)}`
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local function updateTanks(dt: number)
	local glide = 1 - math.exp(-TANK_GLIDE * dt)
	local bob = math.abs(math.sin(os.clock() * 5)) * MARKER_BOB
	local current = turn
	local activeId = if current and not shotActive then current.userId else nil
	for _, tank in tankOrder do
		tank.displayX += (tank.x - tank.displayX) * glide
		tank.displayY += (tank.y - tank.displayY) * glide
		placeTank(tank)
		if tank.marker then
			tank.marker.Visible = tank.userId == activeId
			tank.marker.Position = UDim2.fromOffset(0, -bob * 10)
		end
	end
end

local function updateTags()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local viewport = camera.ViewportSize
	if math.abs(viewWidth - tagLayout.width) < 0.25 and viewport == tagLayout.viewport then
		return
	end
	tagLayout.width, tagLayout.viewport = viewWidth, viewport
	local zoom = math.sqrt(CAMERA_VIEW_WIDTH / viewWidth)
	local screen = math.clamp(viewport.Y / TAG_REFERENCE_HEIGHT, TAG_SCREEN_MIN, 1)
	local scale = math.clamp(zoom * screen, TAG_MIN_SCALE, TAG_MAX_SCALE)
	local compact = viewWidth > CAMERA_VIEW_WIDTH * TAG_COMPACT_ZOOM
	local studsPerPixel = viewWidth / math.max(1, viewport.X)
	for _, tank in tankOrder do
		layoutTag(tank, scale, compact, studsPerPixel)
	end
end

local function updateArrows()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local viewport = camera.ViewportSize
	for _, tank in tankOrder do
		local arrow = tank.arrow
		if not arrow then
			continue
		end
		local point = camera:WorldToViewportPoint(worldPosition(tank.displayX, tank.displayY + TankConfig.BodySize.Y))
		local offLeft, offRight = point.X < 0, point.X > viewport.X
		arrow.Visible = tank.alive and (offLeft or offRight)
		if not arrow.Visible then
			continue
		end
		local halfWidth = arrow.AbsoluteSize.X / 2 + EDGE_ARROW_INSET
		local x = if offLeft then halfWidth else viewport.X - halfWidth
		local y = math.clamp(point.Y, viewport.Y * 0.2, viewport.Y * 0.7)
		arrow.Position = UDim2.fromOffset(x, y)
		arrow.Text = if offLeft then `◀ {tank.name}` else `{tank.name} ▶`
	end
end

-- Shows only the first moments of flight and ignores wind, so reading the wind is still the player's job.
local function updateAimGuide()
	local mine = myTank()
	local visible = isMyTurn() and not waitingForShot and mine ~= nil and mine.alive
	local weapon = WeaponConfig.Weapons[weaponId]
	local speed = power * ArenaConfig.SpeedPerPower * (if weapon then weapon.speedMul else 1)
	local radians = math.rad(angle)
	local vx, vy = math.cos(radians) * speed, math.sin(radians) * speed
	local startX, startY = 0, 0
	if mine then
		startX, startY = Ballistics.Muzzle(mine.x, mine.y + TankConfig.BodySize.Y, angle)
	end
	for index, dot in aimDots do
		local t = index * AIM_DOT_SECONDS
		local x = startX + vx * t
		local y = startY + vy * t - 0.5 * ArenaConfig.Gravity * t * t
		visible = visible and x >= 0 and x <= Terrain.Width() and y > Terrain.HeightAt(heights, x)
		if not visible then
			dot.Transparency = 1
			continue
		end
		dot.Position = worldPosition(x, y)
		dot.Transparency = 0.15 + 0.75 * (index / AIM_DOTS)
	end
end

local function animateShot(data: { [string]: any })
	local samples, flight = data.samples, data.flightSeconds
	local container = folder
	if type(samples) ~= "table" or type(flight) ~= "number" or not container or #samples < 2 then
		return
	end

	shotActive = true
	waitingForShot = false
	local shooter = tanks[data.userId]
	if shooter then
		shooter.recoilAt = os.clock()
		if type(data.angle) == "number" then
			shooter.angle = data.angle
		end
		placeTank(shooter)
	end

	local start = os.clock()
	task.spawn(function()
		local stepSeconds = ArenaConfig.SimStep * ArenaConfig.SampleEvery
		while folder == container and os.clock() - start < flight do
			local index = (os.clock() - start) / stepSeconds + 1
			local low = math.clamp(math.floor(index), 1, #samples)
			local high = math.clamp(low + 1, 1, #samples)
			local a, b = samples[low], samples[high]
			local t = math.clamp(index - low, 0, 1)
			local x, y = a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t
			shellFocus = Vector2.new(x, y)
			RunService.Heartbeat:Wait()
		end
		shellFocus = nil
	end)
end

local function onBlast(data: any)
	if type(data) ~= "table" or not folder then
		return
	end
	shotActive = false
	shellFocus = nil
	if type(data.x) == "number" and type(data.y) == "number" then
		blastFocus = { at = Vector2.new(data.x, data.y), untilTime = os.clock() + BLAST_HOLD_SECONDS }
	end
	if type(data.first) == "number" and type(data.last) == "number" and type(data.slice) == "table" then
		for offset, height in data.slice do
			heights[data.first + offset - 1] = height
		end
		for index = data.first, data.last + 1 do
			markDug(index)
			paintSegment(index)
		end
	end

	if type(data.tanks) == "table" then
		for _, row in data.tanks do
			mergeTank(row)
		end
	end
	for _, tank in tankOrder do
		placeTank(tank)
	end
end

function ArenaController:Init() end

function ArenaController:Start()
	bindHudHandlers()

	ArenaState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			buildArena(data)
		end
	end)

	TurnState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.userId) ~= "number" then
			return
		end
		shotActive = false
		waitingForShot = false
		turn = {
			userId = data.userId,
			timer = { startedAt = data.startedAt, duration = data.duration },
			wind = if type(data.wind) == "number" then data.wind else 0,
		}
		local mine = myTank()
		if data.userId == player.UserId and mine then
			angle, power = mine.angle, mine.power
		end
	end)

	TankUpdate.OnClientEvent:Connect(mergeTank)

	AimUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.userId == player.UserId then
			return
		end
		mergeTank(data)
	end)

	ShotFired.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			animateShot(data)
			if data.userId == player.UserId then
				mergeTank({ userId = data.userId, ammo = data.ammo })
			end
		end
	end)

	BlastResolved.OnClientEvent:Connect(onBlast)

	ShotResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.ok ~= true then
			waitingForShot = false
		end
	end)

	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.phase) ~= "string" then
			return
		end
		roundPhase = data.phase
		if type(data.startedAt) == "number" and type(data.duration) == "number" then
			roundTimer = { startedAt = data.startedAt, duration = data.duration }
		end
		if data.phase == "Lobby" and inArena then
			clearArena()
		end
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not inArena then
			return
		end
		if isPointer(input) then
			if canAim() and not drag then
				drag = { input = input, angle = angle, power = power }
				aimFromScreen(input.Position)
			end
			return
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.A then
			held.move = -1
		elseif key == Enum.KeyCode.D then
			held.move = 1
		elseif key == Enum.KeyCode.Left then
			held.angle = 1
		elseif key == Enum.KeyCode.Right then
			held.angle = -1
		elseif key == Enum.KeyCode.Up then
			held.power = 1
		elseif key == Enum.KeyCode.Down then
			held.power = -1
		elseif key == Enum.KeyCode.Space or key == Enum.KeyCode.Return then
			fireCurrentShot()
		elseif key == Enum.KeyCode.Q then
			cycleWeapon(-1)
		elseif key == Enum.KeyCode.E then
			cycleWeapon(1)
		end
	end)

	UserInputService.InputChanged:Connect(function(input, processed)
		if processed or not inArena or input.UserInputType ~= Enum.UserInputType.MouseWheel then
			return
		end
		setViewWidth(zoomGoal * CAMERA_WHEEL_ZOOM ^ -input.Position.Z)
	end)

	UserInputService.TouchPinch:Connect(function(_, scale, _, state, processed)
		if processed or not inArena then
			return
		end
		if state == Enum.UserInputState.Begin then
			pinchStartWidth = zoomGoal
			local current = drag
			local mine = myTank()
			if current and mine and canAim() then
				angle, power = current.angle, current.power
				mine.angle, mine.power = angle, power
				placeTank(mine)
				sendAim(true)
			end
			drag = nil
		elseif scale > 0 then
			setViewWidth(pinchStartWidth / scale)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		local current = drag
		if not current or not canAim() then
			return
		end
		local moved = input == current.input
			or (current.input.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)
		if moved then
			aimFromScreen(input.Position)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		local current = drag
		local released = current ~= nil
			and (input == current.input or (current.input.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseButton1))
		if released then
			drag = nil
			sendAim(true)
		end
		local key = input.KeyCode
		if (key == Enum.KeyCode.A and held.move == -1) or (key == Enum.KeyCode.D and held.move == 1) then
			held.move = 0
		elseif (key == Enum.KeyCode.Left and held.angle == 1) or (key == Enum.KeyCode.Right and held.angle == -1) then
			held.angle = 0
		elseif (key == Enum.KeyCode.Up and held.power == 1) or (key == Enum.KeyCode.Down and held.power == -1) then
			held.power = 0
		end
	end)

	RunService.RenderStepped:Connect(function(dt)
		if not inArena then
			return
		end
		updateTanks(dt)
		updateCamera(dt)
		updateTags()
		updateArrows()
		updateAimGuide()
		updateAimRing()

		local mine = myTank()
		if isMyTurn() and mine and mine.alive then
			if held.angle ~= 0 or held.power ~= 0 then
				angle = math.clamp(angle + held.angle * ANGLE_RATE * dt, TankConfig.AngleMin, TankConfig.AngleMax)
				power = math.clamp(power + held.power * POWER_RATE * dt, TankConfig.PowerMin, TankConfig.PowerMax)
				mine.angle, mine.power = angle, power
				placeTank(mine)
				sendAim()
			end

			local now = os.clock()
			if held.move ~= lastSentMove or (held.move ~= 0 and now - lastMoveSend >= MOVE_REFRESH) then
				lastSentMove = held.move
				lastMoveSend = now
				MoveIntent:Fire({ dir = held.move })
			end
		elseif lastSentMove ~= 0 then
			lastSentMove = 0
			MoveIntent:Fire({ dir = 0 })
		end

		refreshHud()
	end)

	RequestRoundState:Fire({})
	RequestArenaState:Fire({})
end

return ArenaController
