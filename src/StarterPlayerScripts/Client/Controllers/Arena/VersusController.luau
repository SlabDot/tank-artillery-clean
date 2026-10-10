--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local TransitionConfig = require(ReplicatedStorage.Shared.Config.TransitionConfig)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local View = script.Parent:WaitForChild("View")
local FxArena = require(script.Parent:WaitForChild("Fx"):WaitForChild("FxArena"))
local ArenaContext = require(View:WaitForChild("ArenaContext"))
local AvatarPortrait = require(View:WaitForChild("AvatarPortrait"))
local DeathmatchBanner = require(View:WaitForChild("DeathmatchBanner"))
local TankModel = require(View:WaitForChild("TankModel"))
local TankPaint = require(View:WaitForChild("TankPaint"))

local RoundState = Packet("RoundState")

local GUI_NAME = "MatchVersus"
local FOCUS_KEY = "Versus"
local ROOT_NAME = "Tank_vs_Tank"
-- Free-for-all opens with the Deathmatch splash instead of the side-against-side Versus art.
local DEATHMATCH_GUI = "MatchDeathmatch"
local DEATHMATCH_ROOT = "Deathmatch"
local DEATHMATCH_MODE = "FFA"
local MY_NAME_COLOR = Color3.fromRGB(255, 226, 120)

-- The intro's beats, in seconds from the doors opening: the sides sweep in, the tanks drive on, the name cards
-- pop, each side fires a volley (one shot sound per tank, on its muzzle flash), then the logo slams down.
local SHADE_SECONDS = 0.25
local BAND_SECONDS = 0.4
local SIDE_DELAY = 0.05
local TANK_DELAY = 0.15
local TANK_STEP = 0.08
local TANK_SECONDS = 0.5
local TANK_FROM = 0.6
local CARD_DELAY = 0.4
local CARD_STEP = 0.07
local CARD_SECONDS = 0.3
local VOLLEY_AT = 1
local VOLLEY_GAP = 0.3
local VOLLEY_STEP = 0.09
local SLAM_AT = 1.65
local SLAM_FROM = 3
local SLAM_SECONDS = 0.18
local FLASH_FROM = 0.3
local FLASH_SECONDS = 0.35
local SHAKE_PIXELS = 12
local SHAKE_SECONDS = 0.3
local BREATHE_SCALE = 1.04
local BREATHE_SECONDS = 0.9
local RAYS_SPEED = 10
local EXIT_SECONDS = 0.35
-- Laid out behind the shut doors, the beats wait this share of the doors' opening so they play in the clear.
local DOORS_LEAD = 0.4

local TANK_YAW = math.rad(28)
local TANK_FOV = 30
local TANK_LIFT = 0.35
local TANK_DISTANCE = 2.1
-- Teams fan out across their side, leader at the outer edge and clear of the logo: a lone tank stands big in the
-- middle, more stand smaller in two staggered rows.
local TANK_SPREAD = 0.11
local TANK_MAX_SPREAD = 0.28
local TANK_OUTWARD = 0.05
local TANK_CROWD = 1.05
local TANK_MIN_SCALE = 0.42
local TANK_MAX_SCALE = 0.75
local TANK_BACK_ROW = -0.06
local TANK_FRONT_ROW = 0.04
-- The tanks are the arena's own rig: each drives on, raises its cannon to aim across, and on firing the barrel
-- recoils along its axis while the body kicks back, as in a match; the flash, smoke and shell leave the barrel tip.
local DRIVE_STUDS = 4
local REST_ANGLE = 6
local AIM_ANGLE = 28
local AIM_DELAY = 0.05
local AIM_SECONDS = 0.3
local RECOIL_STUDS = 1.2
local RECOIL_SECONDS = 0.35
local KICK_STUDS = 0.4
-- A shot is the arena's own muzzle effect (SceneryConfig.Fx.Muzzle and the default weapon's style), rebuilt from
-- parts: a ViewportFrame draws no particles, trails, beams or billboards, which the arena's version is made of.
local MUZZLE = SceneryConfig.Fx.Muzzle
local SHOT_STYLE = FxArena.StyleOf(SceneryConfig.Fx.DefaultWeapon)
local FLASH_COLOR = Color3.fromRGB(255, 240, 200)
local FLASH_START = 0.6
local BASE_SHELL_SIZE = 1.3
local SPARK_SIZE = 0.35
local SPARK_SPEED = NumberRange.new(14, 34)
local SPARK_LIFE = NumberRange.new(0.25, 0.5)
local SPARK_GRAVITY = 40
local SMOKE_SPEED = NumberRange.new(4, 12)
local SMOKE_LIFE = NumberRange.new(0.7, 1.5)
local SMOKE_SPREAD = math.rad(28)
local SMOKE_RISE = 3
local SMOKE_GROW = 4.5
local SMOKE_START = 1.2
local SMOKE_TRANSPARENCY = 0.35
local SHELL_SPEED = 60
local SHELL_GRAVITY = 30
local SHELL_SECONDS = 0.6
local CARD_MAX = 0.3
local CARD_GAP = 0.025

type Entry = { userId: number, name: string, team: number, level: number?, look: any? }
type Side = {
	root: GuiObject,
	home: UDim2,
	band: GuiObject,
	bandHome: UDim2,
	from: number,
	facing: number,
	header: TextLabel?,
	rays: GuiObject?,
	view: ViewportFrame,
	viewHome: UDim2,
	viewSize: UDim2,
	list: GuiObject,
	card: GuiObject,
}
type Versus = {
	root: GuiObject,
	rootHome: UDim2,
	shade: GuiObject?,
	shadeRest: number,
	flash: GuiObject?,
	logo: GuiObject,
	logoScale: UIScale,
	mode: TextLabel?,
	modePlate: GuiObject?,
	modeScale: UIScale?,
	sides: { Side },
}
type Shot = {
	view: ViewportFrame,
	home: UDim2,
	facing: number,
	model: TankModel.Model,
	driveAt: number?,
	aimAt: number?,
	firedAt: number?,
}
type Shown = { side: Side, shots: { Shot }, pops: { UIScale } }

local VersusController = {}

local janitor = Janitor.new()
local showJanitor = Janitor.new()
local versus: Versus? = nil
local deathmatch: DeathmatchBanner.Banner? = nil
local shownMatch: number? = nil
local countdownMatch: number? = nil
local playToken = 0
local shown: { Shown } = {}
local stagedMatch: number? = nil
local showing = false
local exiting = false
local waiting: { () -> () } = {}

local function tween(
	target: Instance,
	seconds: number,
	props: { [string]: any },
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?
): Tween
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	local created = TweenService:Create(target, info, props)
	created:Play()
	return created
end

local function later(seconds: number, token: number, callback: () -> ())
	task.delay(seconds, function()
		if playToken == token then
			callback()
		end
	end)
end

local function levelOf(userId: number): number?
	local player = Players:GetPlayerByUserId(userId)
	local data = player and player:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	return if xp and xp:IsA("NumberValue") then (PlayerLevel.FromXp(xp.Value)) else nil
end

-- The arena is built before the doors open, so its tanks carry everyone's name and team, the bot's included.
local function entries(data: { [string]: any }): { Entry }
	local list: { Entry } = {}
	for _, tank in ArenaContext.tankOrder do
		table.insert(list, { userId = tank.userId, name = tank.name, team = tank.team, level = tank.level, look = tank.look })
	end
	if #list > 0 or type(data.players) ~= "table" then
		return list
	end
	for _, row in data.players do
		local player = if type(row) == "table" and type(row.userId) == "number"
			then Players:GetPlayerByUserId(row.userId)
			else nil
		if player then
			table.insert(list, { userId = player.UserId, name = player.DisplayName, team = row.team or 0 })
		end
	end
	return list
end

-- Your side first with you leading it; in a duel (no teams) everyone else is the enemy.
local function split(list: { Entry }): ({ Entry }, { Entry })
	local myId = Players.LocalPlayer.UserId
	local myTeam = 0
	for _, entry in list do
		if entry.userId == myId then
			myTeam = entry.team
		end
	end
	local allies, enemies = {}, {}
	for _, entry in list do
		if entry.userId == myId then
			table.insert(allies, 1, entry)
		elseif myTeam > 0 and entry.team == myTeam then
			table.insert(allies, entry)
		else
			table.insert(enemies, entry)
		end
	end
	return allies, enemies
end

local function easeOut(t: number): number
	return 1 - (1 - math.clamp(t, 0, 1)) ^ 3
end

local function aimAngle(facing: number, raised: number): number
	local lift = REST_ANGLE + (AIM_ANGLE - REST_ANGLE) * raised
	return if facing > 0 then lift else 180 - lift
end

-- Builds the tank in a WorldModel turned three-quarters toward the camera, framed on where it comes to rest.
local function stageTank(view: ViewportFrame, skinId: string, facing: number): TankModel.Model
	for _, item in view:GetChildren() do
		if item:IsA("Model") or item:IsA("Camera") or item:IsA("WorldModel") or item:IsA("BasePart") then
			item:Destroy()
		end
	end
	local world = Instance.new("WorldModel")
	world.Parent = view
	local model = TankModel.Build(skinId, world, "Tank")
	model.origin = CFrame.Angles(0, -facing * TANK_YAW, 0)
	TankModel.Pose(model, Vector3.zero, 0, 0, aimAngle(facing, 1), false)
	local mesh = model.instance:FindFirstChildOfClass("Model")
	local box, size = (mesh or model.instance):GetBoundingBox()
	local reach = math.max(size.X, size.Y, size.Z)
	local camera = Instance.new("Camera")
	camera.FieldOfView = TANK_FOV
	camera.CFrame = CFrame.lookAt(box.Position + Vector3.new(0, reach * TANK_LIFT, reach * TANK_DISTANCE), box.Position)
	camera.Parent = view
	view.CurrentCamera = camera
	return model
end

local function poseTank(shot: Shot, now: number)
	local drive = if shot.driveAt then easeOut((now - shot.driveAt) / TANK_SECONDS) else 0
	local raised = if shot.aimAt then easeOut((now - shot.aimAt) / AIM_SECONDS) else 0
	local since = if shot.firedAt then (now - shot.firedAt) / RECOIL_SECONDS else 1
	local recoil = if since < 1 then (1 - since) ^ 2 else 0
	local model = shot.model
	model.recoil = RECOIL_STUDS * recoil
	local back = DRIVE_STUDS * (1 - drive) + KICK_STUDS * recoil
	TankModel.Pose(model, Vector3.new(-shot.facing * back, 0, 0), 0, 0, aimAngle(shot.facing, raised), false)
end

local function slot(side: Side, index: number, count: number): (UDim2, UDim2, number)
	local home, size = side.viewHome, side.viewSize
	if count == 1 then
		return home, size, side.view.ZIndex
	end
	local spread = math.min(TANK_MAX_SPREAD, TANK_SPREAD * (count - 1))
	local t = (index - 1) / (count - 1)
	local along = if side.facing > 0 then t else 1 - t
	local x = 0.5 - TANK_OUTWARD * side.facing + (along - 0.5) * spread * 2
	local back = index % 2 == 0
	local y = home.Y.Scale + (if back then TANK_BACK_ROW else TANK_FRONT_ROW)
	local scale = math.clamp(TANK_CROWD / count ^ 0.55, TANK_MIN_SCALE, TANK_MAX_SCALE)
	local zIndex = side.view.ZIndex + (if back then 0 else 1)
	return UDim2.fromScale(x, y), UDim2.fromScale(size.X.Scale * scale, size.Y.Scale * scale), zIndex
end

local function fillCard(card: GuiObject, entry: Entry)
	local name = card:FindFirstChild("name_text", true)
	if name and name:IsA("TextLabel") then
		name.Text = entry.name
		if entry.userId == Players.LocalPlayer.UserId then
			name.TextColor3 = MY_NAME_COLOR
		end
	end
	local value = levelOf(entry.userId) or entry.level
	local badge = card:FindFirstChild("level_badge", true)
	if badge and badge:IsA("GuiObject") then
		badge.Visible = value ~= nil
	end
	local level = card:FindFirstChild("level_text", true)
	if level and level:IsA("TextLabel") then
		level.Text = tostring(value or 0)
	end
	local avatar = card:FindFirstChild("avatar", true)
	if avatar and avatar:IsA("ImageLabel") then
		AvatarPortrait.Fill(avatar, entry.userId, entry.look)
	end
end

local function ball(world: Instance, position: Vector3, size: number, color: Color3, neon: boolean): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = color
	part.Size = Vector3.one * size
	part.Position = position
	part.Parent = world
	return part
end

local function between(range: NumberRange): number
	return range.Min + math.random() * (range.Max - range.Min)
end

-- A direction within `angle` of `direction`.
local function spread(direction: Vector3, angle: number): Vector3
	local turn = CFrame.Angles((math.random() * 2 - 1) * angle, (math.random() * 2 - 1) * angle, 0)
	return (CFrame.lookAt(Vector3.zero, direction) * turn).LookVector
end

-- Moves `part` from `from` at `velocity` under `gravity` for `seconds`, then removes it.
local function fly(part: BasePart, from: Vector3, velocity: Vector3, gravity: number, seconds: number)
	local started = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		if t >= seconds or not part.Parent then
			connection:Disconnect()
			part:Destroy()
			return
		end
		part.Position = from + velocity * t + Vector3.new(0, -gravity / 2 * t * t, 0)
	end)
end

-- The tip is read from the aimed pose before the recoil starts, so everything leaves the end of the barrel.
local function fire(shot: Shot)
	local tip, direction = TankModel.Muzzle(shot.model)
	shot.firedAt = os.clock()
	Sfx.Play("Tank_Shot")
	if not tip or not direction then
		return
	end
	local world, style = shot.model.world, SHOT_STYLE
	local flash = ball(world, tip, FLASH_START, FLASH_COLOR:Lerp(style.color, 0.3), true)
	tween(flash, MUZZLE.FlashSeconds, {
		Size = Vector3.one * MUZZLE.FlashSize * style.size / BASE_SHELL_SIZE,
		Transparency = 1,
	})
	task.delay(MUZZLE.FlashSeconds, flash.Destroy, flash)
	for _ = 1, MUZZLE.Sparks do
		local spark = ball(world, tip, SPARK_SIZE, style.color, true)
		fly(spark, tip, spread(direction, 0.5) * between(SPARK_SPEED), SPARK_GRAVITY, between(SPARK_LIFE))
	end
	for _ = 1, MUZZLE.Smoke do
		local life = between(SMOKE_LIFE)
		local puff = ball(world, tip, SMOKE_START * style.size, style.smoke, false)
		puff.Transparency = SMOKE_TRANSPARENCY
		local drift = spread(direction, SMOKE_SPREAD) * between(SMOKE_SPEED) * life * 0.5
		tween(puff, life, {
			Position = tip + drift + Vector3.new(0, SMOKE_RISE * life, 0),
			Size = Vector3.one * SMOKE_GROW * style.size,
			Transparency = 1,
		})
		task.delay(life, puff.Destroy, puff)
	end
	local shell = ball(world, tip, style.size * 0.5, style.color, true)
	fly(shell, tip, direction * SHELL_SPEED, SHELL_GRAVITY, SHELL_SECONDS)
end

local function shake(view: Versus, token: number)
	local started = os.clock()
	local connection: RBXScriptConnection? = nil
	connection = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - started) / SHAKE_SECONDS
		if t >= 1 or playToken ~= token then
			view.root.Position = view.rootHome
			if connection then
				connection:Disconnect()
			end
			return
		end
		local power = SHAKE_PIXELS * (1 - t)
		local offset = UDim2.fromOffset((math.random() * 2 - 1) * power, (math.random() * 2 - 1) * power)
		view.root.Position = view.rootHome + offset
	end)
	showJanitor:Add(connection, "Disconnect")
end

local function slam(view: Versus, token: number)
	view.logoScale.Scale = SLAM_FROM
	tween(view.logoScale, SLAM_SECONDS, { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	later(SLAM_SECONDS, token, function()
		Sfx.Play("Explosion")
		shake(view, token)
		local flash = view.flash
		if flash then
			flash.BackgroundTransparency = FLASH_FROM
			tween(flash, FLASH_SECONDS, { BackgroundTransparency = 1 })
		end
		if view.modeScale then
			tween(view.modeScale, CARD_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end
		local info = TweenInfo.new(BREATHE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		local breathe = TweenService:Create(view.logoScale, info, { Scale = BREATHE_SCALE })
		breathe:Play()
		showJanitor:Add(breathe, "Cancel")
	end)
end

local function fillSide(side: Side, list: { Entry }, ally: boolean): Shown
	if side.header then
		side.header.Text = if ally
			then (if #list > 1 then "YOUR TEAM" else "YOU")
			else (if #list > 1 then "ENEMY TEAM" else "ENEMY")
	end
	local shots: { Shot } = {}
	local pops: { UIScale } = {}
	local cardHeight = math.min(CARD_MAX, (1 - (#list - 1) * CARD_GAP) / math.max(1, #list))
	for index, entry in list do
		local home, size, zIndex = slot(side, index, #list)
		local view = showJanitor:Add(side.view:Clone()) :: ViewportFrame
		view.Size, view.ZIndex = size, zIndex
		view.Position = home + UDim2.fromScale(side.from * TANK_FROM, 0)
		view.Parent = side.root
		local model = stageTank(view, TankPaint.SkinIdOf(entry.userId), side.facing)
		local shot: Shot = { view = view, home = home, facing = side.facing, model = model }
		poseTank(shot, os.clock())
		table.insert(shots, shot)

		local card = showJanitor:Add(side.card:Clone()) :: GuiObject
		card.LayoutOrder = index
		card.Size = UDim2.fromScale(1, cardHeight)
		fillCard(card, entry)
		table.insert(pops, UiTheme.New("UIScale", { Scale = 0 }, card))
		card.Parent = side.list
	end
	return { side = side, shots = shots, pops = pops }
end

-- The tanks drive on, the name plates pop, each side fires its volley in turn.
local function playSide(part: Shown, delay: number, volleyAt: number, token: number)
	for index, shot in part.shots do
		local arrive = delay + TANK_DELAY + (index - 1) * TANK_STEP
		later(arrive, token, function()
			shot.driveAt = os.clock()
			tween(shot.view, TANK_SECONDS, { Position = shot.home }, Enum.EasingStyle.Back)
		end)
		later(arrive + TANK_SECONDS + AIM_DELAY, token, function()
			shot.aimAt = os.clock()
		end)
		later(delay + volleyAt + (index - 1) * VOLLEY_STEP, token, function()
			fire(shot)
		end)
	end
	for index, pop in part.pops do
		later(delay + CARD_DELAY + (index - 1) * CARD_STEP, token, function()
			tween(pop, CARD_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end)
	end
end

local function begin()
	showing, exiting = true, false
	UiFocus.Focus(FOCUS_KEY, nil, true)
end

-- Lays the splash out with its halves in place and its tanks, name plates and logo still hidden.
local function stage(data: { [string]: any })
	local view = versus
	if not view then
		return
	end
	begin()
	showJanitor:Cleanup()
	playToken += 1
	stagedMatch = data.matchId
	local allies, enemies = split(entries(data))
	shown = { fillSide(view.sides[1], allies, true), fillSide(view.sides[2], enemies, false) }
	local mode = RoundConfig.Modes[data.mode]
	if view.mode then
		view.mode.Text = if mode then string.upper(mode.name) else ""
	end
	if view.modePlate then
		view.modePlate.Visible = mode ~= nil
	end

	view.root.Position = view.rootHome
	view.root.Visible = true
	if view.shade then
		view.shade.BackgroundTransparency = view.shadeRest
	end
	for _, side in view.sides do
		side.band.Position = side.bandHome
		side.root.Position = side.home
	end
	view.logoScale.Scale = 0
	if view.modeScale then
		view.modeScale.Scale = 0
	end
	showJanitor:Add(RunService.RenderStepped:Connect(function(dt: number)
		for _, side in view.sides do
			if side.rays then
				side.rays.Rotation = (side.rays.Rotation + RAYS_SPEED * side.from * dt) % 360
			end
		end
		local now = os.clock()
		for _, part in shown do
			for _, shot in part.shots do
				poseTank(shot, now)
			end
		end
	end), "Disconnect")
end

-- Plays the staged splash in. Staged behind the doors it is already in place as they open; otherwise (a
-- rejoin with the doors open) the halves sweep in first.
local function start(sweep: boolean)
	local view = versus
	if not view then
		return
	end
	local token = playToken
	local delay = if sweep then 0 else TransitionConfig.Seconds * DOORS_LEAD
	if sweep then
		if view.shade then
			view.shade.BackgroundTransparency = 1
			tween(view.shade, SHADE_SECONDS, { BackgroundTransparency = view.shadeRest })
		end
		for _, side in view.sides do
			side.band.Position = side.bandHome + UDim2.fromScale(side.from, 0)
			tween(side.band, BAND_SECONDS, { Position = side.bandHome }, Enum.EasingStyle.Quint)
			side.root.Position = side.home + UDim2.fromScale(side.from, 0)
			later(SIDE_DELAY, token, function()
				tween(side.root, BAND_SECONDS, { Position = side.home }, Enum.EasingStyle.Quint)
			end)
		end
	end
	for index, part in shown do
		playSide(part, delay, VOLLEY_AT + (index - 1) * VOLLEY_GAP, token)
	end
	later(delay + SLAM_AT, token, function()
		slam(view, token)
	end)
end

local function playDeathmatch(banner: DeathmatchBanner.Banner)
	begin()
	playToken += 1
	DeathmatchBanner.Play(banner)
end

local function hide()
	playToken += 1
	stagedMatch = nil
	table.clear(shown)
	showJanitor:Cleanup()
	local view = versus
	if view then
		view.root.Visible = false
		view.root.Position = view.rootHome
	end
	if deathmatch then
		DeathmatchBanner.Hide(deathmatch)
	end
	if not showing then
		return
	end
	showing, exiting = false, false
	local ready = waiting
	waiting = {}
	for _, callback in ready do
		task.spawn(callback)
	end
	UiFocus.Unfocus(FOCUS_KEY)
end

-- The splash plays its exit (the sides sweep away, or the Deathmatch rocket launches), then whatever waited on it
-- runs.
local function leave()
	if not showing or exiting then
		return
	end
	exiting = true
	local token = playToken
	local seconds = EXIT_SECONDS
	local view = versus
	if deathmatch and deathmatch.root.Visible then
		seconds = DeathmatchBanner.Leave(deathmatch)
	elseif view then
		local style, direction = Enum.EasingStyle.Quint, Enum.EasingDirection.In
		for _, side in view.sides do
			tween(side.band, EXIT_SECONDS, { Position = side.bandHome + UDim2.fromScale(side.from, 0) }, style, direction)
			tween(side.root, EXIT_SECONDS, { Position = side.home + UDim2.fromScale(side.from, 0) }, style, direction)
		end
		tween(view.logoScale, EXIT_SECONDS, { Scale = 0 }, Enum.EasingStyle.Back, direction)
		if view.modeScale then
			tween(view.modeScale, EXIT_SECONDS, { Scale = 0 }, Enum.EasingStyle.Back, direction)
		end
		if view.shade then
			tween(view.shade, EXIT_SECONDS, { BackgroundTransparency = 1 }, style, direction)
		end
	end
	task.delay(seconds, function()
		if playToken == token and exiting then
			hide()
		end
	end)
end

local function onRoundState(data: any)
	if type(data) ~= "table" then
		return
	end
	local inMatch = RoundView.InMatch(data, Players.LocalPlayer.UserId)
	countdownMatch = if data.phase == "Countdown" and inMatch then data.matchId else nil
	if data.phase == "Active" and inMatch then
		leave()
		return
	end
	if data.phase ~= "Countdown" or not inMatch then
		hide()
		return
	end
	if data.matchId == shownMatch then
		return
	end
	shownMatch = data.matchId
	local matchId = data.matchId
	local doors = Loader.TransitionController
	-- The arena loads behind the transition doors. The splash is laid out behind them too, so they open straight
	-- onto it instead of flashing the bare arena first, and it plays in as they slide apart.
	local banner = if data.mode == DEATHMATCH_MODE then deathmatch else nil
	if not banner then
		doors:BehindDoors(function()
			if countdownMatch == matchId then
				stage(data)
			end
		end)
	end
	doors:WhenOpening(function()
		if countdownMatch ~= matchId then
			return
		end
		if banner then
			playDeathmatch(banner)
		elseif stagedMatch == matchId then
			start(false)
		else
			stage(data)
			start(true)
		end
	end)
end

local function find(parent: Instance?, name: string): GuiObject?
	local child = parent and parent:FindFirstChild(name)
	return if child and child:IsA("GuiObject") then child else nil
end

-- Each side's authored tank_view and first player_card become templates; the samples left in them for editing
-- are cleared.
local function bindSide(root: GuiObject, sideName: string, bandName: string, from: number): Side?
	local sideRoot, band = find(root, sideName), find(root, bandName)
	local view = sideRoot and sideRoot:FindFirstChild("tank_view")
	local list = find(sideRoot, "players")
	local card = find(list, "player_card")
	if not sideRoot or not band or not view or not view:IsA("ViewportFrame") or not list or not card then
		warn(`[VersusController] {GUI_NAME}/{ROOT_NAME}/{sideName} is missing a part`)
		return nil
	end
	view.Parent = nil
	card.Parent = nil
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local header = sideRoot:FindFirstChild("side_text")
	return {
		root = sideRoot,
		home = sideRoot.Position,
		band = band,
		bandHome = band.Position,
		from = from,
		facing = -from,
		header = if header and header:IsA("TextLabel") then header else nil,
		rays = find(sideRoot, "rays"),
		view = view,
		viewHome = view.Position,
		viewSize = view.Size,
		list = list,
		card = card,
	}
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local root = find(gui, ROOT_NAME)
	local logo = find(root, "tank_vs_tank_icon")
	if not root or not logo then
		warn(`[VersusController] {GUI_NAME}/{ROOT_NAME} or its tank_vs_tank_icon is missing`)
		return false
	end
	root.Visible = false
	local left = bindSide(root, "left_side", "left_band", -1)
	local right = bindSide(root, "right_side", "right_band", 1)
	if not left or not right then
		return false
	end
	local shade = find(root, "shade")
	local modePlate = find(root, "mode_plate")
	local mode = modePlate and modePlate:FindFirstChild("mode_text")
	local modeLabel = if mode and mode:IsA("TextLabel") then mode else nil
	versus = {
		root = root,
		rootHome = root.Position,
		shade = shade,
		shadeRest = if shade then shade.BackgroundTransparency else 1,
		flash = find(root, "flash"),
		logo = logo,
		logoScale = UiTheme.New("UIScale", { Name = "Pop" }, logo),
		mode = modeLabel,
		modePlate = modePlate,
		modeScale = if modePlate then UiTheme.New("UIScale", { Name = "Pop" }, modePlate) else nil,
		sides = { left, right },
	}

	local splashGui = ClientReady.WaitForGui(DEATHMATCH_GUI)
	local splash = splashGui and splashGui:FindFirstChild(DEATHMATCH_ROOT)
	deathmatch = if splash and splash:IsA("GuiObject") then DeathmatchBanner.Bind(splash) else nil
	if splash and not deathmatch then
		warn(`[VersusController] {DEATHMATCH_GUI}/{DEATHMATCH_ROOT}/Background is missing`)
	end
	if deathmatch then
		DeathmatchBanner.Hide(deathmatch)
	end
	return true
end

-- Runs `callback` now, or once the match-start splash has finished leaving.
function VersusController:WhenClear(callback: () -> ())
	if not showing then
		callback()
		return
	end
	table.insert(waiting, callback)
end

function VersusController:IsShowing(): boolean
	return showing
end

function VersusController:Init() end

function VersusController:Start()
	if not bind() then
		return
	end
	janitor:Add(RoundState.OnClientEvent:Connect(onRoundState), "Disconnect")
end

return VersusController
