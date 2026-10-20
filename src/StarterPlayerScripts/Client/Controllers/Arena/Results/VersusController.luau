--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local TransitionConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/TransitionConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local UiFocus = require("../../Core/Ui/UiFocus")
local FxArena = require("../Fx/FxArena")
local ArenaContext = require("../View/ArenaContext")
local AvatarPortrait = require("../View/AvatarPortrait")
local DeathmatchBanner = require("../View/DeathmatchBanner")
local IntroShots = require("../View/IntroShots")
local TankModel = require("../View/TankModel")
local TankPaint = require("../View/TankPaint")

local RoundState = Packet("RoundState")

local GUI_NAME = "MatchVersus"
local FOCUS_KEY = "Versus"
-- Two authored layouts, one picked at random each match: a diagonal clash (sides left and right) and fighter bars
-- (bands top and bottom). Both share the same part names.
local LAYOUTS = { "Tank_vs_Tank", "Fighter_Bars" }
local BARS_LAYOUT = "Fighter_Bars"
-- Free-for-all opens with the Deathmatch splash instead of the side-against-side Versus art.
local DEATHMATCH_GUI = "MatchDeathmatch"
local DEATHMATCH_ROOT = "Deathmatch"
-- Sudden Death (RoundConfig.SuddenDeath) borrows the Deathmatch banner with its own words.
local SUDDEN_DEATH_TITLE = "SUDDEN DEATH"
local SUDDEN_DEATH_SUBTITLE = "No armor - extra damage!"
local SUDDEN_DEATH_SOUND = "Blast_Doom"
local SUDDEN_DEATH_HOLD = 2.4
local DEATHMATCH_MODE = "FFA"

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
-- One turn every 40 seconds, as on the loading screen.
local RAYS_SPEED = 9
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
-- The side's leader (the player, on their own side) stands this much bigger than the rest of a crowd.
local LEADER_SCALE = 1.15
local FRONT_LAYER = 4
-- On the fighter bars a crowd stands in a row across this share of the band, leader nearest its cards.
local BAR_SPREAD = 0.26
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
local CARD_MAX = 0.62
-- Past this many a side the cards wrap into two columns, so a crowd keeps readable cards.
local CARD_COLUMN_AT = 3
-- In a crowd the player's own card takes this many shares of the list to everyone else's one.
local MY_CARD_WEIGHT = 1.35
-- On the logo's slam a white ring bursts out and gold sparks fly off.
local SHOCK_GROW = 2.8
local SHOCK_SECONDS = 0.5
local SPARK_OUT = 1.6
local SPARK_SECONDS = 0.45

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
	gap: number,
	card: GuiObject,
}
type Versus = {
	root: GuiObject,
	rootHome: UDim2,
	bars: boolean,
	shade: GuiObject?,
	shadeRest: number,
	flash: GuiObject?,
	logo: GuiObject,
	logoScale: UIScale,
	mode: TextLabel?,
	map: TextLabel?,
	captions: { UIScale },
	shockwave: GuiObject?,
	shockSize: UDim2,
	shockStroke: UIStroke?,
	sparks: GuiObject?,
	sparkHomes: { [GuiObject]: UDim2 },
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

local log = Log.new("VersusController")

local janitor = Janitor.new()
local showJanitor = Janitor.new()
local layouts: { Versus } = {}
local versus: Versus? = nil
local deathmatch: DeathmatchBanner.Banner? = nil
local shownMatch: number? = nil
local countdownMatch: number? = nil
local playToken = 0
local shown: { Shown } = {}
local stagedMatch: number? = nil
-- Whether the staged splash was laid out from the arena's own tanks rather than the round's roster.
local stagedFromArena = false
-- The match whose splash is due but not playing yet (behind the doors or the loading screen). Whatever waits for
-- the splash waits through this gap too, or it would open first and be cut off by the splash.
local pendingMatch: number? = nil
local PENDING_GIVE_UP = 10
local showing = false
local exiting = false
local waiting: { () -> () } = {}
-- The Deathmatch banner's own words, kept from before Sudden Death first borrowed it.
local deathmatchWords: { string }? = nil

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

-- Writes a headline label and its `<name>_shadow` copy together.
local function setText(target: TextLabel?, text: string)
	if not target then
		return
	end
	target.Text = text
	local shadow = target.Parent and target.Parent:FindFirstChild(`{target.Name}_shadow`)
	if shadow and shadow:IsA("TextLabel") then
		shadow.Text = text
	end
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
	-- Before the arena's tanks arrive only the round's roster is known. A bot in it has no Player, but it still gets its
	-- seat, tank and card (named once the arena arrives and the splash is staged again), or its side would stand empty.
	for _, row in data.players do
		if type(row) ~= "table" or type(row.userId) ~= "number" then
			continue
		end
		local player = Players:GetPlayerByUserId(row.userId)
		table.insert(list, { userId = row.userId, name = if player then player.DisplayName else "", team = row.team or 0 })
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

local function slot(side: Side, index: number, count: number, bars: boolean): (UDim2, UDim2, number)
	local home, size = side.viewHome, side.viewSize
	if count == 1 then
		return home, size, side.view.ZIndex
	end
	local t = (index - 1) / (count - 1)
	local x
	if bars then
		x = home.X.Scale - (t - 0.5) * BAR_SPREAD * side.from
	else
		local spread = math.min(TANK_MAX_SPREAD, TANK_SPREAD * (count - 1))
		local along = if side.facing > 0 then t else 1 - t
		x = 0.5 - TANK_OUTWARD * side.facing + (along - 0.5) * spread * 2
	end
	local back = index % 2 == 0
	local y = home.Y.Scale + (if back then TANK_BACK_ROW else TANK_FRONT_ROW)
	local scale = math.clamp(TANK_CROWD / count ^ 0.55, TANK_MIN_SCALE, TANK_MAX_SCALE)
	if index == 1 then
		scale *= LEADER_SCALE
	end
	-- Overlapping ViewportFrames on the same ZIndex flicker as they swap draw order, so every tank gets its own layer:
	-- the back row under the front row, nearer the leader on top within a row.
	local rank = index // 2
	local zIndex = side.view.ZIndex + (if back then 1 - rank else FRONT_LAYER - rank)
	return UDim2.fromScale(x, y), UDim2.fromScale(size.X.Scale * scale, size.Y.Scale * scale), zIndex
end

local function label(parent: Instance?, name: string): TextLabel?
	local found = parent and parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

local function fillCard(card: GuiObject, entry: Entry)
	setText(label(card, "name_text"), entry.name)
	local value = levelOf(entry.userId) or entry.level
	local plate = card:FindFirstChild("level_label", true)
	if plate and plate:IsA("GuiObject") then
		plate.Visible = value ~= nil
	end
	setText(label(card, "level_text"), if value then `LEVEL {value}` else "")
	local avatar = card:FindFirstChild("avatar", true)
	if avatar and avatar:IsA("ImageLabel") then
		AvatarPortrait.Fill(avatar, entry.userId, entry.look)
	end
end

local ball, between, spread, fly = IntroShots.Ball, IntroShots.Between, IntroShots.Spread, IntroShots.Fly

-- The tip is read from the aimed pose before the recoil starts, so everything leaves the end of the barrel.
local function fire(shot: Shot)
	local tip, direction = TankModel.Muzzle(shot.model)
	shot.firedAt = os.clock()
	-- A skin with its own shot (the Dragon breathes fire) plays that instead of the plain shell.
	local camera = shot.view.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	if tip and direction and IntroShots.Fire(shot.model.skinId, shot.model.world, tip, direction, eye) then
		return
	end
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

local function burst(view: Versus, token: number)
	local ring = view.shockwave
	if ring then
		local size = view.shockSize
		ring.Size = size
		ring.Visible = true
		tween(ring, SHOCK_SECONDS, { Size = UDim2.fromScale(size.X.Scale * SHOCK_GROW, size.Y.Scale * SHOCK_GROW) })
		if view.shockStroke then
			view.shockStroke.Transparency = 0
			tween(view.shockStroke, SHOCK_SECONDS, { Transparency = 1 })
		end
	end
	local sparks = view.sparks
	if sparks then
		sparks.Visible = true
		for spark, home in view.sparkHomes do
			spark.Position = home
			spark.BackgroundTransparency = 0
			local out = UDim2.fromScale(0.5 + (home.X.Scale - 0.5) * SPARK_OUT, 0.5 + (home.Y.Scale - 0.5) * SPARK_OUT)
			tween(spark, SPARK_SECONDS, { Position = out, BackgroundTransparency = 1 }, Enum.EasingStyle.Quart)
		end
	end
	later(math.max(SHOCK_SECONDS, SPARK_SECONDS), token, function()
		if ring then
			ring.Visible = false
		end
		if sparks then
			sparks.Visible = false
		end
	end)
end

local function slam(view: Versus, token: number)
	view.logoScale.Scale = SLAM_FROM
	tween(view.logoScale, SLAM_SECONDS, { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	later(SLAM_SECONDS, token, function()
		Sfx.Play("Explosion")
		shake(view, token)
		burst(view, token)
		local flash = view.flash
		if flash then
			flash.BackgroundTransparency = FLASH_FROM
			tween(flash, FLASH_SECONDS, { BackgroundTransparency = 1 })
		end
		for _, caption in view.captions do
			tween(caption, CARD_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end
		local info = TweenInfo.new(BREATHE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		local breathe = TweenService:Create(view.logoScale, info, { Scale = BREATHE_SCALE })
		breathe:Play()
		showJanitor:Add(breathe, "Cancel")
	end)
end

local function fillSide(side: Side, list: { Entry }, ally: boolean, bars: boolean): Shown
	local team = #list > 1
	setText(side.header, if ally then (if team then "YOUR TEAM" else "YOU") else (if team then "ENEMY TEAM" else "ENEMY"))
	local shots: { Shot } = {}
	local pops: { UIScale } = {}
	local myId = Players.LocalPlayer.UserId
	local function weightOf(entry: Entry): number
		return if entry.userId == myId and #list > 1 then MY_CARD_WEIGHT else 1
	end
	-- Cards stack in rows, two columns in a crowd; the player's own card leads on a taller row of its own.
	local columns = if #list >= CARD_COLUMN_AT then 2 else 1
	local leads = #list > 1 and list[1].userId == myId
	local rows = if leads then 1 + math.ceil((#list - 1) / columns) else math.ceil(math.max(1, #list) / columns)
	local rowShare = (1 - (rows - 1) * side.gap) / (rows - 1 + (if leads then MY_CARD_WEIGHT else 1))
	for index, entry in list do
		local width = if leads and index == 1 then 1 else 1 / columns - side.gap
		local cardSize = UDim2.fromScale(width, math.min(CARD_MAX, rowShare * weightOf(entry)))
		local home, size, zIndex = slot(side, index, #list, bars)
		local view = showJanitor:Add(side.view:Clone()) :: ViewportFrame
		view.Size, view.ZIndex = size, zIndex
		-- Each tank drives on forwards, from behind where it faces.
		view.Position = home + UDim2.fromScale(-side.facing * TANK_FROM, 0)
		view.Parent = side.root
		local model = stageTank(view, TankPaint.SkinIdOf(entry.userId), side.facing)
		local shot: Shot = { view = view, home = home, facing = side.facing, model = model }
		poseTank(shot, os.clock())
		table.insert(shots, shot)

		local card = showJanitor:Add(side.card:Clone()) :: GuiObject
		card.LayoutOrder = index * 2
		card.Size = cardSize
		fillCard(card, entry)
		table.insert(pops, UiTheme.New("UIScale", { Scale = 0 }, card))
		card.Parent = side.list
		-- Cards are capped by their aspect, so a row never fills by itself; a full-width break ends each row (the
		-- player's own card is a row of its own) so the columns stay put.
		local place = if leads then index - 1 else index
		if (leads and index == 1) or place % columns == 0 then
			showJanitor:Add(UiTheme.New("Frame", {
				Name = "RowBreak",
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 0),
				LayoutOrder = index * 2 + 1,
			}, side.list))
		end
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

local function runWaiting()
	local ready = waiting
	waiting = {}
	for _, callback in ready do
		task.spawn(callback)
	end
end

-- The splash that was due will not play (the round moved on): whatever waited for it goes now.
local function releasePending()
	if pendingMatch == nil or showing then
		return
	end
	pendingMatch = nil
	runWaiting()
end

local function begin()
	pendingMatch = nil
	showing, exiting = true, false
	UiFocus.Focus(FOCUS_KEY, nil, true)
end

-- Lays the splash out with its halves in place and its tanks, name plates and logo still hidden.
local function mapName(): string
	return if ArenaContext.inArena then string.upper(SceneryConfig.MapForSeed(ArenaContext.seed).name) else ""
end

local function stage(data: { [string]: any })
	if #layouts == 0 then
		return
	end
	local view = layouts[math.random(#layouts)]
	versus = view
	for _, other in layouts do
		other.root.Visible = false
	end
	begin()
	showJanitor:Cleanup()
	playToken += 1
	stagedMatch = data.matchId
	local list = entries(data)
	stagedFromArena = #ArenaContext.tankOrder > 0
	local allies, enemies = split(list)
	shown = { fillSide(view.sides[1], allies, true, view.bars), fillSide(view.sides[2], enemies, false, view.bars) }
	local modeName = if RoundConfig.Modes[data.mode]
		then string.upper(RoundView.ModeLabel(data, Players.LocalPlayer.UserId))
		else ""
	local map = mapName()
	if view.mode then
		setText(view.mode, modeName)
		setText(view.map, map)
	else
		setText(view.map, if map ~= "" and modeName ~= "" then `{map}  ·  {modeName}` else map .. modeName)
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
	for _, caption in view.captions do
		caption.Scale = 0
	end
	if view.shockwave then
		view.shockwave.Visible = false
	end
	if view.sparks then
		view.sparks.Visible = false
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
	for _, view in layouts do
		view.root.Visible = false
		view.root.Position = view.rootHome
	end
	if deathmatch then
		DeathmatchBanner.Hide(deathmatch)
	end
	if not showing then
		releasePending()
		return
	end
	showing, exiting = false, false
	runWaiting()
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
		for _, caption in view.captions do
			tween(caption, EXIT_SECONDS, { Scale = 0 }, Enum.EasingStyle.Back, direction)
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
		releasePending()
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
	pendingMatch = matchId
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
	local function play()
		if countdownMatch ~= matchId then
			releasePending()
			return
		end
		if banner then
			playDeathmatch(banner)
		elseif stagedMatch == matchId then
			-- Laid out before the arena arrived: staged again now that it has, so every tank shows its own skin and
			-- every card its name.
			if not stagedFromArena and #ArenaContext.tankOrder > 0 then
				stage(data)
			end
			start(false)
		else
			stage(data)
			start(true)
		end
	end
	doors:WhenOpening(function()
		if countdownMatch ~= matchId or Players.LocalPlayer:GetAttribute("LoadingScreenDone") == true then
			play()
			return
		end
		-- Joining a match server, the arena's doors open behind the loading screen; the splash waits, laid out, for
		-- the loading screen's own doors instead.
		if not banner and stagedMatch ~= matchId then
			stage(data)
		end
		task.spawn(function()
			ClientReady.WaitForLoadingDone()
			play()
		end)
	end)
end

local function find(parent: Instance?, name: string): GuiObject?
	local child = parent and parent:FindFirstChild(name)
	return if child and child:IsA("GuiObject") then child else nil
end

-- Each side's authored tank_view and first player_card become templates; the samples left in them for editing
-- are cleared.
local function bindSide(root: GuiObject, sideName: string, bandName: string, from: number, bars: boolean): Side?
	local sideRoot, band = find(root, sideName), find(root, bandName)
	local view = sideRoot and sideRoot:FindFirstChild("tank_view")
	local list = find(sideRoot, "players")
	local card = find(list, "player_card")
	local layout = list and list:FindFirstChildOfClass("UIListLayout")
	if not sideRoot or not band or not view or not view:IsA("ViewportFrame") or not list or not card then
		log:WarnOnce(
			`{root.Name}/{sideName}`,
			"%s/%s/%s, %s, tank_view or players/player_card is missing; that versus layout is skipped",
			GUI_NAME,
			root.Name,
			sideName,
			bandName
		)
		return nil
	end
	view.Parent = nil
	card.Parent = nil
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	return {
		root = sideRoot,
		home = sideRoot.Position,
		band = band,
		bandHome = band.Position,
		from = from,
		-- Side by side the tanks face each other; on the bars each stands across from the other and faces the middle.
		facing = if bars then from else -from,
		header = label(sideRoot, "side_text"),
		rays = find(sideRoot, "rays") or find(band, "rays"),
		view = view,
		viewHome = view.Position,
		viewSize = view.Size,
		list = list,
		gap = if layout then layout.Padding.Scale else 0,
		card = card,
	}
end

-- A caption pops in with the logo; its shadow pops with it.
local function captionScales(root: GuiObject, names: { string }): { UIScale }
	local scales = {}
	for _, name in names do
		for _, item in { find(root, name), find(root, `{name}_shadow`) } do
			table.insert(scales, UiTheme.New("UIScale", { Name = "Pop" }, item))
		end
	end
	return scales
end

local function bindLayout(gui: Instance, name: string): Versus?
	local root = find(gui, name)
	local logo = find(root, "logo")
	if not root or not logo then
		log:WarnOnce(name, "%s/%s or its logo is missing; that versus layout is skipped", GUI_NAME, name)
		return nil
	end
	root.Visible = false
	local bars = name == BARS_LAYOUT
	local left = bindSide(root, "left_side", "left_band", -1, bars)
	local right = bindSide(root, "right_side", "right_band", 1, bars)
	if not left or not right then
		return nil
	end
	local shade = find(root, "shade")
	local shockwave = find(root, "shockwave")
	local sparks = find(root, "sparks")
	local sparkHomes: { [GuiObject]: UDim2 } = {}
	if sparks then
		for _, spark in sparks:GetChildren() do
			if spark:IsA("GuiObject") then
				sparkHomes[spark] = spark.Position
			end
		end
	end
	return {
		root = root,
		rootHome = root.Position,
		bars = bars,
		shade = shade,
		shadeRest = if shade then shade.BackgroundTransparency else 1,
		flash = find(root, "flash"),
		logo = logo,
		logoScale = UiTheme.New("UIScale", { Name = "Pop" }, logo),
		mode = label(root, "mode_text"),
		map = label(root, "map_text"),
		captions = captionScales(root, { "mode_text", "map_text" }),
		shockwave = shockwave,
		shockSize = if shockwave then shockwave.Size else UDim2.new(),
		shockStroke = if shockwave then shockwave:FindFirstChildOfClass("UIStroke") else nil,
		sparks = sparks,
		sparkHomes = sparkHomes,
		sides = { left, right },
	}
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	for _, name in LAYOUTS do
		local layout = bindLayout(gui, name)
		if layout then
			table.insert(layouts, layout)
		end
	end
	if #layouts == 0 then
		return false
	end

	local splashGui = ClientReady.WaitForGui(DEATHMATCH_GUI)
	local splash = splashGui and splashGui:FindFirstChild(DEATHMATCH_ROOT)
	deathmatch = if splash and splash:IsA("GuiObject") then DeathmatchBanner.Bind(splash) else nil
	if splash and not deathmatch then
		log:WarnOnce(
			DEATHMATCH_ROOT,
			"%s/%s/Background is missing; the deathmatch banner is not shown",
			DEATHMATCH_GUI,
			DEATHMATCH_ROOT
		)
	end
	if deathmatch then
		DeathmatchBanner.Hide(deathmatch)
	end
	return true
end

-- Mid-match, the Deathmatch banner comes back under Sudden Death's words, holds, then leaves.
function VersusController:PlaySuddenDeath()
	local banner = deathmatch
	if not banner then
		return
	end
	if showing then
		self:WhenClear(function()
			self:PlaySuddenDeath()
		end)
		return
	end
	local title, subtitle = banner.title, banner.subtitle
	local words = deathmatchWords
		or { if title then title.label.Text else "", if subtitle then subtitle.label.Text else "" }
	deathmatchWords = words
	if title then
		title.label.Text = SUDDEN_DEATH_TITLE
	end
	if subtitle then
		subtitle.label.Text = SUDDEN_DEATH_SUBTITLE
	end
	Sfx.Play(SUDDEN_DEATH_SOUND)
	DeathmatchBanner.Play(banner)
	task.delay(SUDDEN_DEATH_HOLD, function()
		task.delay(DeathmatchBanner.Leave(banner), function()
			DeathmatchBanner.Hide(banner)
			if title then
				title.label.Text = words[1]
			end
			if subtitle then
				subtitle.label.Text = words[2]
			end
		end)
	end)
end

-- Runs `callback` now, or once the match-start splash has finished leaving.
function VersusController:WhenClear(callback: () -> ())
	if not showing and pendingMatch == nil then
		callback()
		return
	end
	table.insert(waiting, callback)
	if not showing then
		local due = pendingMatch
		task.delay(PENDING_GIVE_UP, function()
			if pendingMatch == due then
				releasePending()
			end
		end)
	end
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
