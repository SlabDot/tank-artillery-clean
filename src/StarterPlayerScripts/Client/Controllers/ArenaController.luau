--!strict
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
local CAMERA_MARGIN = 1.08
local CAMERA_VIEW_WIDTH = 150
local CAMERA_MIN_WIDTH = 80
local CAMERA_FOLLOW = 5
local CAMERA_FLOOR_PAD = 0.18
local CAMERA_WHEEL_ZOOM = 1.15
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
local RECOIL_STUDS = 1.2
local RECOIL_SECONDS = 0.25
local DIRT_COLOR = Color3.fromRGB(122, 90, 62)
local DUG_COLOR = Color3.fromRGB(92, 66, 46)
local GRASS_DEPTH = 1.4
local GRASS_OVERHANG = 0.6
local GRASS_JOIN = 0.35
local FLAT_EPSILON = 0.05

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
	marker: TextLabel?,
	bar: Frame?,
	arrow: TextLabel?,
	recoilAt: number?,
}

local ArenaController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local folder: Folder? = nil
type Segment = { body: Part, slope: WedgePart, edge: Part, dug: boolean }

local segments: { Segment } = {}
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
local cameraFocus: Vector2? = nil
local shellFocus: Vector2? = nil
local blastFocus: { at: Vector2, untilTime: number }? = nil
local pinchStartWidth = viewWidth
local aimDots: { Part } = {}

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

local function paintSegment(index: number)
	local segment = segments[index]
	if not segment then
		return
	end
	local a, b = surfacePoint(index), surfacePoint(index + 1)
	local run = b.X - a.X
	local low, high = math.min(a.Y, b.Y), math.max(a.Y, b.Y)
	local midX = (a.X + b.X) / 2

	segment.body.Size = Vector3.new(run, low, ArenaConfig.Depth)
	segment.body.Position = worldPosition(midX, low / 2)

	local rise = high - low
	local slope = segment.slope
	if rise < FLAT_EPSILON then
		slope.Transparency = 1
	else
		slope.Transparency = 0
		-- A wedge's tall face is its local +Z; point that at the higher end, with local Y up.
		local depthAxis = if b.Y > a.Y then Vector3.new(0, 0, -1) else Vector3.new(0, 0, 1)
		slope.Size = Vector3.new(ArenaConfig.Depth, rise, run)
		slope.CFrame = CFrame.fromMatrix(worldPosition(midX, low + rise / 2), depthAxis, Vector3.yAxis)
	end

	local delta = b - a
	local tilt = math.atan2(delta.Y, delta.X)
	local normal = Vector2.new(-math.sin(tilt), math.cos(tilt))
	local center = (a + b) / 2 - normal * (GRASS_DEPTH / 2 - 0.05)
	segment.edge.Size = Vector3.new(delta.Magnitude + GRASS_JOIN, GRASS_DEPTH, ArenaConfig.Depth + GRASS_OVERHANG)
	segment.edge.CFrame = CFrame.new(worldPosition(center.X, center.Y)) * CFrame.Angles(0, 0, tilt)
	if segment.dug then
		segment.edge.Color = DUG_COLOR
	end
end

local function buildGround(container: Instance, dirtColor: Color3, grassColor: Color3)
	for index = 1, ArenaConfig.Columns + 1 do
		local body = makePart(Vector3.one, dirtColor, container)
		body.Name = `Ground_{index}`
		local slope = Instance.new("WedgePart")
		slope.Name = `Slope_{index}`
		slope.Anchored = true
		slope.CanCollide = false
		slope.CanQuery = false
		slope.CanTouch = false
		slope.CastShadow = false
		slope.Material = Enum.Material.SmoothPlastic
		slope.Color = dirtColor
		slope.Parent = container
		local edge = makePart(Vector3.one, grassColor, container)
		edge.Name = `Edge_{index}`
		segments[index] = { body = body, slope = slope, edge = edge, dug = false }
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

local function buildTank(tank: TankView, parent: Instance)
	local model = TankModel.Build(tank.color, parent, `Tank_{tank.userId}`)
	local isMe = tank.userId == player.UserId

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(120, 58)
	billboard.StudsOffset = Vector3.new(0, 5.5, 0)
	billboard.AlwaysOnTop = true
	billboard.Adornee = model.hull
	billboard.Parent = model.hull

	local marker = Instance.new("TextLabel")
	marker.BackgroundTransparency = 1
	marker.Size = UDim2.new(1, 0, 0, 22)
	marker.Font = Enum.Font.GothamBlack
	marker.TextSize = 22
	marker.TextColor3 = tank.color
	marker.TextStrokeTransparency = 0.3
	marker.Text = "▼"
	marker.Visible = false
	marker.Parent = billboard

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromOffset(0, 22)
	label.Size = UDim2.new(1, 0, 0, 18)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextColor3 = if isMe then MY_NAME_COLOR else Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.5
	label.Text = if isMe then `{tank.name} (You)` else tank.name
	label.Parent = billboard

	local back = Instance.new("Frame")
	back.BackgroundColor3 = Color3.fromRGB(30, 30, 34)
	back.BorderSizePixel = 0
	back.Position = UDim2.new(0, 10, 0, 44)
	back.Size = UDim2.new(1, -20, 0, 8)
	back.Parent = billboard

	local bar = Instance.new("Frame")
	bar.BackgroundColor3 = Color3.fromRGB(96, 214, 120)
	bar.BorderSizePixel = 0
	bar.Size = UDim2.fromScale(1, 1)
	bar.Parent = back

	tank.model, tank.billboard, tank.marker, tank.bar = model, billboard, marker, bar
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
	table.clear(segments)
	table.clear(tanks)
	table.clear(tankOrder)
	heights = {}
	table.clear(aimDots)
	turn = nil
	inArena = false
	shotActive = false
	waitingForShot = false
	cameraFocus, shellFocus, blastFocus = nil, nil, nil
	table.clear(held)
	held.angle, held.power, held.move = 0, 0, 0
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
	end
	refreshHud()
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
	buildGround(container, DIRT_COLOR:Lerp(theme.bedrock, 0.35), theme.tuft)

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

local function maxViewWidth(): number
	return Terrain.Width() * CAMERA_MARGIN
end

local function setViewWidth(width: number)
	viewWidth = math.clamp(width, CAMERA_MIN_WIDTH, maxViewWidth())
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

local function clampFocus(focus: Vector2, halfWidth: number, halfHeight: number): Vector2
	local arenaWidth = Terrain.Width()
	local edge = (maxViewWidth() - arenaWidth) / 2
	local x = if halfWidth * 2 >= maxViewWidth()
		then arenaWidth / 2
		else math.clamp(focus.X, halfWidth - edge, arenaWidth + edge - halfWidth)
	-- Keep the floor near the bottom of the screen so the ground fills the view instead of the void under it.
	local y = math.max(focus.Y, halfHeight * (1 - 2 * CAMERA_FLOOR_PAD))
	return Vector2.new(x, y)
end

local function updateCamera(dt: number)
	local camera = Workspace.CurrentCamera
	if not camera or not inArena then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = CAMERA_FOV
	local aspect = camera.ViewportSize.X / math.max(1, camera.ViewportSize.Y)
	local halfWidth = viewWidth / 2
	local halfHeight = halfWidth / aspect
	local target = focusTarget() or Vector2.new(Terrain.Width() / 2, ArenaConfig.MaxHeight / 2)
	target = clampFocus(target, halfWidth, halfHeight)

	local focus = cameraFocus
	if focus then
		focus = focus:Lerp(target, 1 - math.exp(-CAMERA_FOLLOW * dt))
	else
		focus = target
	end
	focus = clampFocus(focus, halfWidth, halfHeight)
	cameraFocus = focus

	local distance = halfHeight / math.tan(math.rad(CAMERA_FOV / 2))
	local center = worldPosition(focus.X, focus.Y)
	camera.CFrame = CFrame.lookAt(center + Vector3.new(0, 0, distance), center)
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
			local segment = segments[index]
			if segment then
				segment.dug = true
			end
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

local function sendAim(force: boolean?)
	local now = os.clock()
	if not force and now - lastAimSend < TankConfig.AimSendGap then
		return
	end
	lastAimSend = now
	AimUpdate:Fire({ angle = angle, power = power })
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
		setViewWidth(viewWidth * CAMERA_WHEEL_ZOOM ^ -input.Position.Z)
	end)

	UserInputService.TouchPinch:Connect(function(_, scale, _, state, processed)
		if processed or not inArena then
			return
		end
		if state == Enum.UserInputState.Begin then
			pinchStartWidth = viewWidth
		elseif scale > 0 then
			setViewWidth(pinchStartWidth / scale)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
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
		updateArrows()
		updateAimGuide()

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
