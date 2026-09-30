--!strict
local Debris = game:GetService("Debris")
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
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)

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

local CAMERA_FOV = 40
local CAMERA_MARGIN = 1.08
local CAMERA_HEIGHT_FRACTION = 0.42
local ANGLE_RATE = 45
local POWER_RATE = 35
local MOVE_REFRESH = 0.2
local BARREL_THICKNESS = 0.9
local PROJECTILE_SIZE = 1.6
local GROUND_COLOR = Color3.fromRGB(96, 122, 72)
local DIRT_COLOR = Color3.fromRGB(110, 84, 60)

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
	body: Part?,
	barrel: Part?,
	tag: TextLabel?,
	bar: Frame?,
}

local ArenaController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local folder: Folder? = nil
local columns: { Part } = {}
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

local function paintColumn(column: number)
	local part = columns[column]
	if not part then
		return
	end
	local height = heights[column]
	part.Size = Vector3.new(ArenaConfig.ColumnWidth, height, ArenaConfig.Depth)
	part.Position = worldPosition(Terrain.ColumnCenter(column), height / 2)
end

local function placeTank(tank: TankView)
	local body, barrel = tank.body, tank.barrel
	if not body or not barrel then
		return
	end
	local visible = tank.alive
	body.Transparency = if visible then 0 else 1
	barrel.Transparency = if visible then 0 else 1
	if tank.tag and tank.tag.Parent then
		tank.tag.Parent.Enabled = visible
	end
	if not visible then
		return
	end

	local bodySize = TankConfig.BodySize
	local center = worldPosition(tank.x, tank.y + bodySize.Y / 2)
	body.CFrame = CFrame.new(center)

	local radians = math.rad(tank.angle)
	local direction = Vector3.new(math.cos(radians), math.sin(radians), 0)
	local pivot = center + Vector3.new(0, bodySize.Y / 2, 0)
	barrel.CFrame = CFrame.lookAt(pivot + direction * (TankConfig.BarrelLength / 2), pivot + direction * TankConfig.BarrelLength)
		* CFrame.Angles(0, math.rad(90), 0)

	if tank.bar then
		tank.bar.Size = UDim2.fromScale(math.clamp(tank.health / math.max(1, tank.maxHealth), 0, 1), 1)
	end
end

local function buildTank(tank: TankView, parent: Instance)
	local body = makePart(TankConfig.BodySize, tank.color, parent)
	body.Name = `Tank_{tank.userId}`
	local barrel = makePart(Vector3.new(TankConfig.BarrelLength, BARREL_THICKNESS, BARREL_THICKNESS), tank.color:Lerp(Color3.new(0, 0, 0), 0.35), parent)
	barrel.Name = `Barrel_{tank.userId}`

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(120, 34)
	billboard.StudsOffset = Vector3.new(0, 4.5, 0)
	billboard.AlwaysOnTop = true
	billboard.Parent = body

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 18)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.5
	label.Text = tank.name
	label.Parent = billboard

	local back = Instance.new("Frame")
	back.BackgroundColor3 = Color3.fromRGB(30, 30, 34)
	back.BorderSizePixel = 0
	back.Position = UDim2.new(0, 10, 0, 22)
	back.Size = UDim2.new(1, -20, 0, 8)
	back.Parent = billboard

	local bar = Instance.new("Frame")
	bar.BackgroundColor3 = Color3.fromRGB(96, 214, 120)
	bar.BorderSizePixel = 0
	bar.Size = UDim2.fromScale(1, 1)
	bar.Parent = back

	tank.body, tank.barrel, tank.tag, tank.bar = body, barrel, label, bar
	placeTank(tank)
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
	table.clear(columns)
	table.clear(tanks)
	table.clear(tankOrder)
	heights = {}
	turn = nil
	inArena = false
	shotActive = false
	waitingForShot = false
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

	for column = 1, ArenaConfig.Columns do
		local part = makePart(Vector3.one, if column % 2 == 0 then GROUND_COLOR else GROUND_COLOR:Lerp(DIRT_COLOR, 0.15), container)
		part.Name = `Column_{column}`
		columns[column] = part
		paintColumn(column)
	end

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
			}
			tanks[view.userId] = view
			table.insert(tankOrder, view)
			buildTank(view, container)
		end
	end

	local mine = tanks[player.UserId]
	angle, power = mine.angle, mine.power
	weaponId = WeaponConfig.Default
	inArena = true
	refreshHud()
end

local function updateCamera()
	local camera = Workspace.CurrentCamera
	if not camera or not inArena then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = CAMERA_FOV
	local aspect = camera.ViewportSize.X / math.max(1, camera.ViewportSize.Y)
	local width = Terrain.Width() * CAMERA_MARGIN
	local distance = (width / 2) / (math.tan(math.rad(CAMERA_FOV / 2)) * aspect)
	local center = worldPosition(Terrain.Width() / 2, ArenaConfig.MaxHeight * CAMERA_HEIGHT_FRACTION)
	camera.CFrame = CFrame.lookAt(center + Vector3.new(0, 0, distance), center)
end

local function animateShot(data: { [string]: any })
	local samples, flight, weaponKey = data.samples, data.flightSeconds, data.weaponId
	local container = folder
	if type(samples) ~= "table" or type(flight) ~= "number" or not container or #samples < 2 then
		return
	end

	shotActive = true
	waitingForShot = false
	local weapon = if type(weaponKey) == "string" then WeaponConfig.Weapons[weaponKey] else nil
	local shell = makePart(Vector3.one * PROJECTILE_SIZE, Color3.fromRGB(250, 220, 120), container)
	shell.Shape = Enum.PartType.Ball
	shell.Size = Vector3.one * (PROJECTILE_SIZE * (if weapon and weapon.crater > 12 then 1.4 else 1))
	shell.Material = Enum.Material.Neon

	local shooter = tanks[data.userId]
	if shooter and type(data.angle) == "number" then
		shooter.angle = data.angle
		placeTank(shooter)
	end

	local start = os.clock()
	task.spawn(function()
		local stepSeconds = ArenaConfig.SimStep * ArenaConfig.SampleEvery
		while shell.Parent and os.clock() - start < flight do
			local index = (os.clock() - start) / stepSeconds + 1
			local low = math.clamp(math.floor(index), 1, #samples)
			local high = math.clamp(low + 1, 1, #samples)
			local a, b = samples[low], samples[high]
			local t = math.clamp(index - low, 0, 1)
			shell.Position = worldPosition(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)
			RunService.Heartbeat:Wait()
		end
		shell:Destroy()
	end)
end

local function explode(x: number, y: number, radius: number)
	local container = folder
	if not container then
		return
	end
	local blast = makePart(Vector3.one, Color3.fromRGB(255, 170, 70), container)
	blast.Shape = Enum.PartType.Ball
	blast.Material = Enum.Material.Neon
	blast.Transparency = 0.2
	blast.Position = worldPosition(x, y)
	Debris:AddItem(blast, 0.5)
	task.spawn(function()
		local start = os.clock()
		while blast.Parent and os.clock() - start < 0.4 do
			local t = (os.clock() - start) / 0.4
			blast.Size = Vector3.one * (radius * 2 * t)
			blast.Transparency = 0.2 + 0.8 * t
			RunService.Heartbeat:Wait()
		end
	end)
end

local function onBlast(data: any)
	if type(data) ~= "table" or not folder then
		return
	end
	shotActive = false
	explode(data.x, data.y, data.radius)

	if type(data.first) == "number" and type(data.last) == "number" and type(data.slice) == "table" then
		for offset, height in data.slice do
			heights[data.first + offset - 1] = height
		end
		for column = data.first, data.last do
			paintColumn(column)
		end
	end

	if type(data.tanks) == "table" then
		for _, row in data.tanks do
			mergeTank(row)
		end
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
		updateCamera()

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
