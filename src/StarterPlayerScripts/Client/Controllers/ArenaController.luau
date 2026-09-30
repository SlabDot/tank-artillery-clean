--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local ArenaFolder = script.Parent:WaitForChild("Arena")
local AimGuide = require(ArenaFolder:WaitForChild("AimGuide"))
local ArenaCamera = require(ArenaFolder:WaitForChild("ArenaCamera"))
local ArenaContext = require(ArenaFolder:WaitForChild("ArenaContext"))
local ArenaInput = require(ArenaFolder:WaitForChild("ArenaInput"))
local GroundView = require(ArenaFolder:WaitForChild("GroundView"))
local TankViews = require(ArenaFolder:WaitForChild("TankViews"))

local ArenaState = Packet("ArenaState")
local RequestArenaState = Packet("RequestArenaState")
local TurnState = Packet("TurnState")
local AimUpdate = Packet("AimUpdate")
local ShotFired = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local TankUpdate = Packet("TankUpdate")
local ShotResult = Packet("ShotResult")
local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")
local LeaveMatch = Packet("LeaveMatch")

local BLAST_HOLD_SECONDS = 1.2

local ArenaController = {}

local context = ArenaContext
local player = context.player

local function bannerText(): (string, number)
	if context.roundPhase == "Countdown" then
		return `Starting in {math.ceil(TimerKit.Remaining(context.roundTimer))}`, 0
	end
	local current = context.turn
	if not current then
		return "", 0
	end
	if context.shotActive then
		return "Incoming...", 0
	end
	local seconds = math.max(0, math.ceil(TimerKit.Remaining(current.timer)))
	local shooter = context.tanks[current.userId]
	local who = if current.userId == player.UserId then "Your turn" else `{shooter and shooter.name or "..."}'s turn`
	local fraction = TimerKit.Remaining(current.timer) / math.max(0.001, current.timer.duration)
	return `{who} · {seconds}s`, math.clamp(fraction, 0, 1)
end

local function refreshHud()
	local hud = Loader.ArenaHudController
	if not hud then
		return
	end
	hud:SetVisible(context.inArena)
	if not context.inArena then
		return
	end

	local mine = context.MyTank()
	local myTurn = context.IsMyTurn()
	local text, fraction = bannerText()
	hud:Update({
		banner = text,
		myTurn = myTurn,
		turnFraction = fraction,
		wind = if context.turn then context.turn.wind else 0,
		participant = mine ~= nil,
		alive = mine ~= nil and mine.alive,
		canFire = myTurn and mine ~= nil and mine.alive and not context.waitingForShot,
		health = if mine then mine.health else 0,
		maxHealth = if mine then mine.maxHealth else 1,
		fuel = if mine then mine.fuel else 0,
		maxFuel = if mine then mine.maxFuel else 1,
		angle = context.angle,
		power = context.power,
		weaponId = context.weaponId,
		ammo = if mine then mine.ammo else {},
		rows = context.tankOrder :: any,
		meUserId = player.UserId,
	})
end

local function bindHudHandlers()
	Loader.ArenaHudController:SetHandlers({
		hold = function(key: string, value: number)
			if key == "angle" or key == "power" or key == "move" then
				(context.held :: any)[key] = value
			end
		end,
		fire = ArenaInput.Fire,
		weapon = ArenaInput.SelectWeapon,
		leave = function()
			LeaveMatch:Fire({})
		end,
	})
end

local function clearArena()
	context.Clear()
	GroundView.Reset()
	TankViews.Reset()
	AimGuide.Reset()
	ArenaCamera.Reset()
	refreshHud()
end

local function includesMe(tankData: { any }): boolean
	for _, row in tankData do
		if type(row) == "table" and row.userId == player.UserId then
			return true
		end
	end
	return false
end

local function buildArena(data: { [string]: any })
	clearArena()
	local heightsData, originData, tankData = data.heights, data.origin, data.tanks
	if type(heightsData) ~= "table" or typeof(originData) ~= "Vector3" or type(tankData) ~= "table" then
		return
	end
	if not includesMe(tankData) then
		return
	end

	context.heights = heightsData
	context.origin = originData
	local container = context.janitor:Add(Instance.new("Folder"), "Destroy") :: Folder
	container.Name = "ArenaView"
	container.Parent = Workspace
	context.folder = container

	GroundView.Build(container, if type(data.seed) == "number" then data.seed else 0)
	local screen = context.janitor:Add(UiTheme.Screen("ArenaMarkers", 5, true), "Destroy") :: ScreenGui
	TankViews.Spawn(tankData, container, screen)
	AimGuide.Build(screen, container)

	local mine = context.tanks[player.UserId]
	context.angle, context.power = mine.angle, mine.power
	context.weaponId = WeaponConfig.Default
	context.inArena = true
	refreshHud()
end

local function followShell(samples: { any }, flight: number, container: Folder)
	local start = os.clock()
	local stepSeconds = ArenaConfig.SimStep * ArenaConfig.SampleEvery
	while context.folder == container and os.clock() - start < flight do
		local index = (os.clock() - start) / stepSeconds + 1
		local low = math.clamp(math.floor(index), 1, #samples)
		local high = math.clamp(low + 1, 1, #samples)
		local a, b = samples[low], samples[high]
		local t = math.clamp(index - low, 0, 1)
		context.shellFocus = Vector2.new(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)
		RunService.Heartbeat:Wait()
	end
	context.shellFocus = nil
end

local function animateShot(data: { [string]: any })
	local samples, flight = data.samples, data.flightSeconds
	local container = context.folder
	if type(samples) ~= "table" or type(flight) ~= "number" or not container or #samples < 2 then
		return
	end

	context.shotActive = true
	context.waitingForShot = false
	local shooter = context.tanks[data.userId]
	if shooter then
		shooter.recoilAt = os.clock()
		if type(data.angle) == "number" then
			shooter.angle = data.angle
		end
	end
	task.spawn(followShell, samples, flight, container)
end

local function onBlast(data: any)
	if type(data) ~= "table" or not context.folder then
		return
	end
	context.shotActive = false
	context.shellFocus = nil
	if type(data.x) == "number" and type(data.y) == "number" then
		context.blastFocus = { at = Vector2.new(data.x, data.y), untilTime = os.clock() + BLAST_HOLD_SECONDS }
	end
	if type(data.first) == "number" and type(data.last) == "number" and type(data.slice) == "table" then
		for offset, height in data.slice do
			context.heights[data.first + offset - 1] = height
		end
		GroundView.Dig(data.first, data.last)
	end
	if type(data.tanks) == "table" then
		for _, row in data.tanks do
			TankViews.Merge(row)
		end
	end
end

local function onTurn(data: any)
	if type(data) ~= "table" or type(data.userId) ~= "number" then
		return
	end
	context.shotActive = false
	context.waitingForShot = false
	context.turn = {
		userId = data.userId,
		timer = { startedAt = data.startedAt, duration = data.duration },
		wind = if type(data.wind) == "number" then data.wind else 0,
	}
	local mine = context.MyTank()
	if data.userId == player.UserId and mine then
		context.angle, context.power = mine.angle, mine.power
	end
end

local function onRound(data: any)
	if type(data) ~= "table" or type(data.phase) ~= "string" then
		return
	end
	context.roundPhase = data.phase
	if type(data.startedAt) == "number" and type(data.duration) == "number" then
		context.roundTimer = { startedAt = data.startedAt, duration = data.duration }
	end
	if data.phase == "Lobby" and context.inArena then
		clearArena()
	end
end

local function onRenderStep(dt: number)
	if not context.inArena then
		return
	end
	ArenaInput.Step(dt)
	TankViews.Animate(dt)
	ArenaCamera.Update(dt)
	TankViews.UpdateOverlays()
	AimGuide.Update()
	refreshHud()
end

function ArenaController:Init() end

function ArenaController:Start()
	bindHudHandlers()

	ArenaState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			buildArena(data)
		end
	end)
	TurnState.OnClientEvent:Connect(onTurn)
	TankUpdate.OnClientEvent:Connect(TankViews.Merge)
	AimUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.userId ~= player.UserId then
			TankViews.Merge(data)
		end
	end)
	ShotFired.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		animateShot(data)
		if data.userId == player.UserId then
			TankViews.Merge({ userId = data.userId, ammo = data.ammo })
		end
	end)
	BlastResolved.OnClientEvent:Connect(onBlast)
	ShotResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.ok ~= true then
			context.waitingForShot = false
		end
	end)
	RoundState.OnClientEvent:Connect(onRound)

	ArenaInput.Connect()
	RunService.RenderStepped:Connect(onRenderStep)

	RequestRoundState:Fire({})
	RequestArenaState:Fire({})
end

return ArenaController
