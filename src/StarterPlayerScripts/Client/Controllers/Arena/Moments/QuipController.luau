--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local QuipConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/QuipConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local ArenaScale = require("../Fx/ArenaScale")
local ArenaContext = require("../View/ArenaContext")

local ArenaState = Packet("ArenaState")
local TurnState = Packet("TurnState")
local ShotFired = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local TankUpdate = Packet("TankUpdate")
local RoundState = Packet("RoundState")

local BUBBLE = QuipConfig.Bubble
local FEED = QuipConfig.Feed
local THRESHOLDS = QuipConfig.Thresholds
local LINES = QuipConfig.Lines :: { [string]: { string } }
local CHANCES = QuipConfig.Chances :: { [string]: number }
local FEED_LINES = QuipConfig.FeedLines :: { [string]: { string } }
local ASSETS = "Assets"
local BUBBLE_TEMPLATE = "QuipBubble"
local FEED_GUI = "MatchKillFeed"
local FEED_ROOT = "Feed"
local FEED_SPLASH = "ko"
-- What each kind of kill shouts across the screen, and the TextStyle it shouts in.
local FEED_TITLES: { [string]: { text: string, style: string } } = {
	Kill = { text = "K.O.!", style = "Fire" },
	SelfKill = { text = "OOPS!", style = "ComicPurple" },
	TeamKill = { text = "FRIENDLY FIRE!", style = "Red" },
}
-- The splash waits for the wreck's boom so the two land together, then slams in from this many times its size,
-- spinning onto its tilt; on impact the screen flashes, a ring and sparks burst out and the splash shakes, squashes
-- below its size and bounces back. It breathes and rocks while it holds, then swells and snaps away.
local SPLASH_DELAY = SceneryConfig.Fx.Kill.BoomDelay
local SPLASH_PUNCH = 2.6
local SPLASH_SPIN = 22
local SPLASH_IN_SECONDS = 0.22
local SPLASH_FLASH = 0.45
local SPLASH_FLASH_SECONDS = 0.3
local SPLASH_RING_FROM, SPLASH_RING_TO, SPLASH_RING_SECONDS = 0.3, 2.2, 0.5
local SPLASH_SPARK_SECONDS, SPLASH_SPARK_FADE = 0.45, 0.4
local SPLASH_SHAKE = { 14, -11, 8, -5, 2, 0 }
local SPLASH_SHAKE_STEP = 0.035
local SPLASH_LINE_DELAY = 0.18
local SPLASH_LINE_SECONDS = 0.25
local SPLASH_LINE_RISE = 24
local SPLASH_SETTLE = 0.86
local SPLASH_SETTLE_SECONDS = 0.18
local SPLASH_BREATH = 1.04
local SPLASH_BREATH_SECONDS = 0.45
local SPLASH_WOBBLE = 2
local SPLASH_TYPE_SECONDS = 0.35
local SPLASH_OUT_SWELL = 1.12
local SPLASH_OUT_SWELL_SECONDS = 0.08
local KILLER_COLOR = "#FFD34A"
local VICTIM_COLOR = "#FF6A5C"
local TAG_TOP_ATTRIBUTE = "TagTopStuds"
local STUDS_PER_PIXEL_ATTRIBUTE = "StudsPerPixel"

type TankInfo = {
	name: string,
	team: number,
	health: number,
	maxHealth: number,
	alive: boolean,
	x: number,
	y: number,
	fuel: number,
	maxFuel: number,
}

type Stats = {
	name: string,
	craters: number,
	farMisses: number,
	offMap: number,
	selfDamage: number,
	damageTaken: number,
	biggestHit: number,
}

export type AwardView = { icon: string, title: string, name: string, detail: string }

local QuipController = {}

local log = Log.new("QuipController")

local janitor = Janitor.new()
local rng = Random.new()
-- `fades` holds each label's shown transparency, so the shadow fades back to its own.
type Splash = {
	root: GuiObject,
	pop: UIScale,
	title: TextLabel,
	shadow: TextLabel?,
	line: TextLabel?,
	tilt: number,
	share: number,
	fades: { [TextLabel]: number },
	home: UDim2,
	lineHome: UDim2?,
	ring: GuiObject?,
	ringStroke: UIStroke?,
	sparks: { { frame: GuiObject, home: UDim2 } },
	flash: GuiObject?,
}
local splash: Splash? = nil
local splashToken = 0
local splashLoops: { Tween } = {}
-- When the K.O. now playing has had its moment (it is fading by then), so the match's end can wait for it.
local splashDoneAt = 0

local tanks: { [number]: TankInfo } = {}
local stats: { [number]: Stats } = {}
local matchId: number? = nil
local pendingShooter: number? = nil
local shotHitFoe = false
local activeUserId: number? = nil
local lowFuelSaid = false
local noFuelSaid = false

local bubbles: { [number]: BillboardGui } = {}
local lastQuipAt: { [number]: number } = {}
local lastGlobalAt = 0

local function pick(list: { string }?): string?
	if not list or #list == 0 then
		return nil
	end
	return list[rng:NextInteger(1, #list)]
end

local function roll(kind: string): boolean
	return rng:NextNumber() < (CHANCES[kind] or 0)
end

local function number(value: any, fallback: number): number
	return if type(value) == "number" and value == value then value else fallback
end

local function statsOf(userId: number): Stats
	local entry = stats[userId]
	if not entry then
		local tank = tanks[userId]
		entry = {
			name = if tank then tank.name else "Someone",
			craters = 0,
			farMisses = 0,
			offMap = 0,
			selfDamage = 0,
			damageTaken = 0,
			biggestHit = 0,
		}
		stats[userId] = entry
	end
	return entry
end

local function readTank(view: any)
	if type(view) ~= "table" or type(view.userId) ~= "number" then
		return
	end
	local old = tanks[view.userId]
	local maxHealth = math.max(1, number(view.maxHealth, if old then old.maxHealth else 100))
	local maxFuel = math.max(1, number(view.maxFuel, if old then old.maxFuel else TankConfig.Fuel))
	tanks[view.userId] = {
		name = if type(view.name) == "string" then view.name elseif old then old.name else "Someone",
		team = number(view.team, if old then old.team else 0),
		health = number(view.health, if old then old.health else maxHealth),
		maxHealth = maxHealth,
		alive = if type(view.alive) == "boolean" then view.alive elseif old then old.alive else true,
		x = number(view.x, if old then old.x else 0),
		y = number(view.y, if old then old.y else 0),
		fuel = number(view.fuel, if old then old.fuel else maxFuel),
		maxFuel = maxFuel,
	}
	if stats[view.userId] and type(view.name) == "string" then
		stats[view.userId].name = view.name
	end
end

local function readTanks(list: any)
	if type(list) ~= "table" then
		return
	end
	for _, view in list do
		readTank(view)
	end
end

local function hullOf(userId: number): BasePart?
	local arena = Workspace:FindFirstChild("ArenaView")
	local model = arena and arena:FindFirstChild(`Tank_{userId}`, true)
	local hull = model and model:FindFirstChild("Hull", true)
	return if hull and hull:IsA("BasePart") then hull else nil
end

local function dropBubble(userId: number)
	local gui = bubbles[userId]
	bubbles[userId] = nil
	if not gui or not gui.Parent then
		return
	end
	local scale = gui:FindFirstChild("Pop", true)
	if scale and scale:IsA("UIScale") then
		UiTheme.Tween(scale, BUBBLE.FadeSeconds, { Scale = 0 }, Enum.EasingStyle.Back)
	end
	task.delay(BUBBLE.FadeSeconds + 0.05, function()
		gui:Destroy()
	end)
end

-- Stacks the bubble just above the tank's tag (TankViews writes where the tag ends), falling back to a fixed height.
local function bubbleOffset(hull: BasePart, height: number): number
	local top, studsPerPixel = hull:GetAttribute(TAG_TOP_ATTRIBUTE), hull:GetAttribute(STUDS_PER_PIXEL_ATTRIBUTE)
	if type(top) ~= "number" or type(studsPerPixel) ~= "number" then
		return BUBBLE.StudsOffsetY
	end
	return top + (height / 2 + BUBBLE.TagGap) * studsPerPixel
end

-- The bubble is authored as ReplicatedStorage.Assets.QuipBubble: Body (with a Pop UIScale) holding Text.
local function buildBubble(hull: BasePart, text: string): BillboardGui?
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local template = assets and assets:FindFirstChild(BUBBLE_TEMPLATE)
	if not template or not template:IsA("BillboardGui") then
		log:WarnOnce(
			BUBBLE_TEMPLATE,
			"ReplicatedStorage.%s.%s (BillboardGui) is missing; quips are not shown",
			ASSETS,
			BUBBLE_TEMPLATE
		)
		return nil
	end
	local gui = template:Clone()
	ArenaScale.Fit(gui)
	local label = gui:FindFirstChild("Text", true)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
	local scale = gui:FindFirstChild("Pop", true)
	if scale and scale:IsA("UIScale") then
		scale.Scale = 0
	end
	-- Pop grows the body about its anchor, so it is anchored at the tail: the bubble swells up from the tank and
	-- a shrunk one (ScreenFit) keeps its tail on the tag instead of drifting off to the top-left.
	local body = scale and scale.Parent
	if body and body:IsA("GuiObject") then
		local bottom = body.Position.Y.Offset + body.Size.Y.Offset + gui.Size.Y.Offset * body.Size.Y.Scale
		body.AnchorPoint = Vector2.new(0.5, 1)
		body.Position = UDim2.new(0.5, 0, 0, bottom)
	end
	local height = gui.Size.Y.Offset * ScreenFit.Scale()
	gui.StudsOffset = ArenaScale.Vector(Vector3.new(0, bubbleOffset(hull, height), 0))
	gui.Adornee = hull
	gui.Parent = hull
	-- The tag grows and shrinks with the camera zoom, so the bubble follows it while it is up.
	local follow = hull:GetAttributeChangedSignal(TAG_TOP_ATTRIBUTE):Connect(function()
		gui.StudsOffset = ArenaScale.Vector(Vector3.new(0, bubbleOffset(hull, height), 0))
	end)
	gui.Destroying:Once(function()
		follow:Disconnect()
	end)
	return gui
end

local function say(userId: number, kind: string, forced: boolean?)
	local now = os.clock()
	if not forced then
		if now - lastGlobalAt < BUBBLE.GlobalCooldownSeconds then
			return
		end
		if now - (lastQuipAt[userId] or -math.huge) < BUBBLE.TankCooldownSeconds then
			return
		end
		if not roll(kind) then
			return
		end
	end
	local text = pick(LINES[kind])
	local hull = hullOf(userId)
	if not text or not hull then
		return
	end
	lastGlobalAt, lastQuipAt[userId] = now, now

	if bubbles[userId] then
		bubbles[userId]:Destroy()
	end
	local gui = buildBubble(hull, text)
	if not gui then
		return
	end
	bubbles[userId] = gui
	local scale = gui:FindFirstChild("Pop", true)
	if scale and scale:IsA("UIScale") then
		UiTheme.Tween(scale, BUBBLE.PopSeconds, { Scale = ScreenFit.Scale() }, Enum.EasingStyle.Back)
	end
	task.delay(BUBBLE.HoldSeconds, function()
		if bubbles[userId] == gui then
			dropBubble(userId)
		end
	end)
end

local function fill(template: string, a: string, b: string): string
	local text = string.gsub(template, "{a}", function()
		return a
	end)
	text = string.gsub(text, "{b}", function()
		return b
	end)
	return text
end

local function richEscape(text: string): string
	return (string.gsub(text, "[<>&\"']", {
		["<"] = "&lt;",
		[">"] = "&gt;",
		["&"] = "&amp;",
		['"'] = "&quot;",
		["'"] = "&apos;",
	}))
end

local function fadeSplash(current: Splash, shown: boolean, seconds: number)
	for label, base in current.fades do
		local goal = if shown then base else 1
		local stroke = label:FindFirstChildOfClass("UIStroke")
		if seconds <= 0 then
			label.TextTransparency = goal
			if stroke then
				stroke.Transparency = goal
			end
		else
			UiTheme.Tween(label, seconds, { TextTransparency = goal })
			if stroke then
				UiTheme.Tween(stroke, seconds, { Transparency = goal })
			end
		end
	end
end

-- The splash is laid out in pixels (scaled text stops growing at 100 px), then sized to its share of the screen height
-- (less of a phone's, where that share would cover the fight).
local function splashScale(current: Splash): number
	local camera = Workspace.CurrentCamera
	local height = current.root.Size.Y.Offset
	if not camera or height <= 0 then
		return 1
	end
	return camera.ViewportSize.Y * current.share * ScreenFit.TouchScale() / height
end

local function stopLoops()
	for _, tween in splashLoops do
		tween:Cancel()
	end
	table.clear(splashLoops)
end

local function loop(instance: Instance, seconds: number, props: { [string]: any })
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local tween = TweenService:Create(instance, info, props)
	tween:Play()
	table.insert(splashLoops, tween)
end

local function hideSplash()
	stopLoops()
	splashToken += 1
	splashDoneAt = 0
	local current = splash
	if current then
		current.root.Visible = false
		if current.flash then
			current.flash.Visible = false
		end
	end
end

local function burst(current: Splash)
	local flash = current.flash
	if flash then
		flash.BackgroundTransparency = SPLASH_FLASH
		flash.Visible = true
		UiTheme.Tween(flash, SPLASH_FLASH_SECONDS, { BackgroundTransparency = 1 })
	end
	local ring = current.ring
	if ring then
		ring.Size = UDim2.fromScale(SPLASH_RING_FROM, SPLASH_RING_FROM)
		ring.Visible = true
		local grown = UDim2.fromScale(SPLASH_RING_TO, SPLASH_RING_TO)
		UiTheme.Tween(ring, SPLASH_RING_SECONDS, { Size = grown }, Enum.EasingStyle.Quart)
		if current.ringStroke then
			current.ringStroke.Transparency = 0
			UiTheme.Tween(current.ringStroke, SPLASH_RING_SECONDS, { Transparency = 1 })
		end
	end
	for _, spark in current.sparks do
		spark.frame.Position = UDim2.fromScale(0.5, 0.5)
		spark.frame.BackgroundTransparency = 0
		spark.frame.Visible = true
		UiTheme.Tween(spark.frame, SPLASH_SPARK_SECONDS, { Position = spark.home }, Enum.EasingStyle.Quart)
		UiTheme.Tween(spark.frame, SPLASH_SPARK_FADE, { BackgroundTransparency = 1 })
	end
	for index, offset in SPLASH_SHAKE do
		task.delay(index * SPLASH_SHAKE_STEP, function()
			current.root.Position = current.home + UDim2.fromOffset(offset, -offset * 0.5)
		end)
	end
end

local function showLine(current: Splash, shown: boolean, seconds: number)
	local line, lineHome = current.line, current.lineHome
	if not line or not lineHome then
		return
	end
	local goal = if shown then current.fades[line] or 0 else 1
	local stroke = line:FindFirstChildOfClass("UIStroke")
	if seconds <= 0 then
		line.TextTransparency = goal
		line.Position = lineHome + UDim2.fromOffset(0, SPLASH_LINE_RISE)
		line.MaxVisibleGraphemes = -1
		if stroke then
			stroke.Transparency = goal
		end
		return
	end
	UiTheme.Tween(line, seconds, { Position = lineHome, TextTransparency = goal }, Enum.EasingStyle.Back)
	if stroke then
		UiTheme.Tween(stroke, seconds, { Transparency = goal })
	end
end

local function typeLine(line: TextLabel, token: number)
	local count = utf8.len(line.ContentText) or 0
	if count == 0 then
		return
	end
	line.MaxVisibleGraphemes = 0
	task.spawn(function()
		local started = os.clock()
		while token == splashToken do
			local shown = math.ceil(count * (os.clock() - started) / SPLASH_TYPE_SECONDS)
			if shown >= count then
				line.MaxVisibleGraphemes = -1
				return
			end
			line.MaxVisibleGraphemes = shown
			task.wait()
		end
	end)
end

local function breathe(current: Splash, rest: number, labels: { TextLabel })
	loop(current.pop, SPLASH_BREATH_SECONDS, { Scale = rest * SPLASH_BREATH })
	for _, label in labels do
		loop(label, SPLASH_BREATH_SECONDS * 2, { Rotation = current.tilt + SPLASH_WOBBLE })
	end
end

local function snapAway(current: Splash, rest: number, token: number)
	stopLoops()
	UiTheme.Tween(current.pop, SPLASH_OUT_SWELL_SECONDS, { Scale = rest * SPLASH_OUT_SWELL })
	task.delay(SPLASH_OUT_SWELL_SECONDS, function()
		if token ~= splashToken then
			return
		end
		fadeSplash(current, false, FEED.FadeSeconds)
		local info = TweenInfo.new(FEED.FadeSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		TweenService:Create(current.pop, info, { Scale = 0 }):Play()
		task.delay(FEED.FadeSeconds, function()
			if token == splashToken then
				current.root.Visible = false
			end
		end)
	end)
end

local function slam(current: Splash, look: { text: string, style: string }, text: string, token: number)
	stopLoops()
	current.title.Text = look.text
	TextStyle.Apply(current.title, look.style)
	local labels = { current.title }
	if current.shadow then
		current.shadow.Text = look.text
		table.insert(labels, current.shadow)
	end
	if current.line then
		current.line.RichText = true
		current.line.Text = text
	end
	local rest = splashScale(current)
	current.root.Position = current.home
	current.pop.Scale = rest * SPLASH_PUNCH
	for _, label in labels do
		label.Rotation = current.tilt - SPLASH_SPIN
		UiTheme.Tween(label, SPLASH_IN_SECONDS, { Rotation = current.tilt }, Enum.EasingStyle.Back)
	end
	fadeSplash(current, true, 0)
	showLine(current, false, 0)
	current.root.Visible = true
	UiTheme.Tween(current.pop, SPLASH_IN_SECONDS, { Scale = rest * SPLASH_SETTLE }, Enum.EasingStyle.Quart)
	task.delay(SPLASH_IN_SECONDS, function()
		if token ~= splashToken then
			return
		end
		local settle = UiTheme.Tween(current.pop, SPLASH_SETTLE_SECONDS, { Scale = rest }, Enum.EasingStyle.Back)
		settle.Completed:Once(function(state)
			if state == Enum.PlaybackState.Completed and token == splashToken then
				breathe(current, rest, labels)
			end
		end)
	end)
	task.delay(SPLASH_IN_SECONDS * 0.8, function()
		if token == splashToken then
			Sfx.Play("Transition_Slam")
			burst(current)
		end
	end)
	task.delay(SPLASH_IN_SECONDS + SPLASH_LINE_DELAY, function()
		if token == splashToken then
			showLine(current, true, SPLASH_LINE_SECONDS)
			if current.line then
				typeLine(current.line, token)
			end
		end
	end)
	task.delay(SPLASH_IN_SECONDS + FEED.HoldSeconds, function()
		if token == splashToken then
			snapAway(current, rest, token)
		end
	end)
end

-- A kill shouts K.O.! (or OOPS!, FRIENDLY FIRE!) across the screen as the wreck goes up, with who did it underneath;
-- the next kill takes its place.
local function announce(kind: string, a: string, b: string)
	local current = splash
	local look = FEED_TITLES[kind]
	local line = pick(FEED_LINES[kind])
	if not current or not look or not line then
		return
	end
	splashToken += 1
	local token = splashToken
	splashDoneAt = os.clock() + SPLASH_DELAY + SPLASH_IN_SECONDS + FEED.HoldSeconds
	local killer = `<font color="{KILLER_COLOR}">{richEscape(a)}</font>`
	local victim = `<font color="{VICTIM_COLOR}">{richEscape(b)}</font>`
	local text = fill(richEscape(line), killer, victim)
	task.delay(SPLASH_DELAY, function()
		if token == splashToken then
			slam(current, look, text, token)
		end
	end)
end

local function clearAll()
	for userId in bubbles do
		dropBubble(userId)
	end
	hideSplash()
	pendingShooter = nil
	shotHitFoe = false
	activeUserId = nil
end

local function isOffMap(x: number, y: number): boolean
	return x < 0 or x > Terrain.Width(ArenaContext.heights) or y < -TankConfig.KillFloorMargin
end

local function nearestFoeDistance(shooter: number, x: number, y: number): number
	local shooterTeam = if tanks[shooter] then tanks[shooter].team else 0
	local best = math.huge
	for userId, tank in tanks do
		local foe = userId ~= shooter and (shooterTeam == 0 or tank.team ~= shooterTeam)
		if foe and tank.alive then
			best = math.min(best, math.sqrt((tank.x - x) ^ 2 + (tank.y - y) ^ 2))
		end
	end
	return best
end

local function onHit(shooter: number?, victim: number, damage: number, health: number): boolean
	local tank = tanks[victim]
	local maxHealth = if tank then tank.maxHealth else 100
	local victimName = if tank then tank.name else "Someone"
	local victimStats = statsOf(victim)
	victimStats.damageTaken += damage

	if shooter == victim then
		victimStats.selfDamage += damage
		if health <= 0 then
			announce("SelfKill", victimName, victimName)
		else
			say(victim, "SelfHit", true)
		end
		return false
	end

	if shooter then
		local shooterStats = statsOf(shooter)
		shooterStats.biggestHit = math.max(shooterStats.biggestHit, damage)
	end
	if health <= 0 then
		local killer = if shooter then tanks[shooter] else nil
		if killer then
			local teamKill = killer.team > 0 and tank ~= nil and killer.team == tank.team
			announce(if teamKill then "TeamKill" else "Kill", killer.name, victimName)
		end
	elseif health <= maxHealth * THRESHOLDS.TinyHealthFraction then
		say(victim, "Scratch", true)
	elseif damage >= maxHealth * THRESHOLDS.BigHitFraction then
		say(victim, "BigHit", true)
	else
		say(victim, "Hit")
	end
	return true
end

local function onBlast(data: any)
	if type(data) ~= "table" then
		return
	end
	local x, y = number(data.x, 0), number(data.y, 0)
	local final = data.final ~= false
	local shooter = if type(data.userId) == "number" then data.userId else pendingShooter
	if final then
		pendingShooter = nil
	end

	local hitFoe = false
	local hits = if type(data.hits) == "table" then data.hits else {}
	for _, hit in hits do
		if type(hit) == "table" and type(hit.userId) == "number" then
			local damage = math.max(0, number(hit.damage, 0))
			if onHit(shooter, hit.userId, damage, number(hit.health, 1)) then
				hitFoe = true
			end
		end
	end
	readTanks(data.tanks)

	shotHitFoe = shotHitFoe or hitFoe
	if not shooter or not final then
		return
	end
	hitFoe, shotHitFoe = shotHitFoe, false
	local shooterStats = statsOf(shooter)
	if isOffMap(x, y) then
		shooterStats.offMap += 1
		say(shooter, "OffMap")
		return
	end
	shooterStats.craters += 1
	-- The K.O. splash already speaks for a kill.
	if hitFoe and os.clock() >= splashDoneAt then
		say(shooter, "Gloat")
	elseif #hits == 0 and nearestFoeDistance(shooter, x, y) >= THRESHOLDS.FarMissStuds then
		shooterStats.farMisses += 1
		say(shooter, "FarMiss")
	end
end

local function onTurn(data: any)
	if type(data) ~= "table" or type(data.userId) ~= "number" then
		return
	end
	if data.pregame then
		activeUserId = nil
		return
	end
	activeUserId = data.userId
	lowFuelSaid, noFuelSaid = false, false
	local wind = number(data.wind, 0)
	if math.abs(wind) >= ArenaConfig.WindMax * THRESHOLDS.StrongWindFraction then
		say(data.userId, "StrongWind")
	else
		say(data.userId, "TurnTaunt")
	end
end

local function onTankUpdate(data: any)
	if type(data) ~= "table" or type(data.userId) ~= "number" then
		return
	end
	readTank(data)
	local tank = tanks[data.userId]
	if data.userId ~= activeUserId or not tank or not tank.alive or type(data.fuel) ~= "number" then
		return
	end
	if tank.fuel <= 0 then
		if not noFuelSaid then
			noFuelSaid = true
			say(data.userId, "NoFuel")
		end
	elseif tank.fuel <= tank.maxFuel * THRESHOLDS.LowFuelFraction and not lowFuelSaid then
		lowFuelSaid = true
		say(data.userId, "LowFuel")
	end
end

local function onArena(data: any)
	if type(data) ~= "table" then
		return
	end
	local id = if type(data.matchId) == "number" then data.matchId else nil
	if id ~= matchId then
		matchId = id
		table.clear(tanks)
		table.clear(stats)
		table.clear(lastQuipAt)
	end
	readTanks(data.tanks)
end

-- MatchKillFeed/Feed/ko is the splash: `title` (tilted, with a `title_shadow` behind it) over the `line` naming who
-- got whom, with a `Pop` UIScale and the share of the screen height it fills as its `ScreenShare` attribute.
local function bindFeed(gui: Instance)
	local root = gui:FindFirstChild(FEED_ROOT)
	local ko = root and root:FindFirstChild(FEED_SPLASH)
	local title = ko and ko:FindFirstChild("title")
	local pop = ko and ko:FindFirstChild("Pop")
	if not root or not root:IsA("GuiObject") or not ko or not ko:IsA("GuiObject") then
		log:WarnOnce(
			`{FEED_GUI}/{FEED_ROOT}/{FEED_SPLASH}`,
			"%s/%s/%s is missing; kills are not announced",
			FEED_GUI,
			FEED_ROOT,
			FEED_SPLASH
		)
		return
	end
	if not title or not title:IsA("TextLabel") or not pop or not pop:IsA("UIScale") then
		log:WarnOnce(
			`{FEED_GUI}/{FEED_ROOT}/{FEED_SPLASH}/title`,
			"%s/%s/%s is missing its title TextLabel or Pop UIScale; kills are not announced",
			FEED_GUI,
			FEED_ROOT,
			FEED_SPLASH
		)
		return
	end
	local shadow = ko:FindFirstChild("title_shadow")
	local line = ko:FindFirstChild("line")
	local share = ko:GetAttribute("ScreenShare")
	local ring = ko:FindFirstChild("shockwave")
	local ringObject = if ring and ring:IsA("GuiObject") then ring else nil
	if ringObject then
		ringObject.Visible = false
	end
	local flash = root:FindFirstChild("flash")
	local sparks = {}
	local holder = ko:FindFirstChild("sparks")
	local children: { Instance } = if holder then holder:GetChildren() else {}
	for _, item in children do
		if item:IsA("GuiObject") then
			item.Visible = false
			table.insert(sparks, { frame = item, home = item.Position })
		end
	end
	local current: Splash = {
		root = ko,
		pop = pop,
		title = title,
		shadow = if shadow and shadow:IsA("TextLabel") then shadow else nil,
		line = if line and line:IsA("TextLabel") then line else nil,
		tilt = title.Rotation,
		share = if type(share) == "number" then share else 0.3,
		fades = {},
		home = ko.Position,
		lineHome = if line and line:IsA("GuiObject") then line.Position else nil,
		ring = ringObject,
		ringStroke = if ringObject then ringObject:FindFirstChildOfClass("UIStroke") else nil,
		sparks = sparks,
		flash = if flash and flash:IsA("GuiObject") then flash else nil,
	}
	for _, label in { current.title, current.shadow or current.title, current.line or current.title } do
		current.fades[label] = label.TextTransparency
	end
	ko.Visible = false
	splash = current
	root.Visible = true
end

-- Seconds until the K.O. on screen (or about to slam in) has played, 0 when there is none.
function QuipController:SplashLeft(): number
	return math.max(0, splashDoneAt - os.clock())
end

function QuipController:GetAwards(): { AwardView }
	local awards: { AwardView } = {}
	for _, award in QuipConfig.Awards.List do
		if #awards >= QuipConfig.Awards.Max then
			break
		end
		local bestValue = award.min - 1
		local bestName: string? = nil
		for _, entry in stats do
			local value = (entry :: any)[award.stat]
			if type(value) == "number" and value > bestValue then
				bestValue, bestName = value, entry.name
			end
		end
		if bestName then
			table.insert(awards, {
				icon = award.icon,
				title = award.title,
				name = bestName,
				detail = string.format(award.detail, math.floor(bestValue + 0.5)),
			})
		end
	end
	return awards
end

function QuipController:Init() end

function QuipController:Start()
	ClientReady.BindGui(FEED_GUI, bindFeed)

	janitor:Add(ArenaState.OnClientEvent:Connect(onArena), "Disconnect")
	janitor:Add(TurnState.OnClientEvent:Connect(onTurn), "Disconnect")
	janitor:Add(TankUpdate.OnClientEvent:Connect(onTankUpdate), "Disconnect")
	janitor:Add(BlastResolved.OnClientEvent:Connect(onBlast), "Disconnect")
	janitor:Add(ShotFired.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and type(data.userId) == "number" then
			pendingShooter = data.userId
			activeUserId = nil
		end
	end), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and (data.phase == "Lobby" or data.phase == "Countdown") then
			clearAll()
		end
	end), "Disconnect")
end

return QuipController
