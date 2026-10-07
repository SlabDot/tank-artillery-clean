--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local QuipConfig = require(ReplicatedStorage.Shared.Config.QuipConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local ArenaState = Packet("ArenaState")
local TurnState = Packet("TurnState")
local ShotFired = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local TankUpdate = Packet("TankUpdate")
local RoundState = Packet("RoundState")

local Colors = UiTheme.Colors
local BUBBLE = QuipConfig.Bubble
local FEED = QuipConfig.Feed
local THRESHOLDS = QuipConfig.Thresholds
local LINES = QuipConfig.Lines :: { [string]: { string } }
local CHANCES = QuipConfig.Chances :: { [string]: number }
local FEED_LINES = QuipConfig.FeedLines :: { [string]: { string } }
local BUBBLE_FILL = Color3.fromRGB(255, 252, 240)
local BUBBLE_TEXT = Color3.fromRGB(24, 24, 32)
local FEED_DISPLAY_ORDER = 30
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

local janitor = Janitor.new()
local rng = Random.new()
local feedHolder: Frame? = nil
local feedCount = 0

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
local function bubbleOffset(hull: BasePart): number
	local top, studsPerPixel = hull:GetAttribute(TAG_TOP_ATTRIBUTE), hull:GetAttribute(STUDS_PER_PIXEL_ATTRIBUTE)
	if type(top) ~= "number" or type(studsPerPixel) ~= "number" then
		return BUBBLE.StudsOffsetY
	end
	return top + (BUBBLE.Height / 2 + BUBBLE.TagGap) * studsPerPixel
end

local function buildBubble(hull: BasePart, text: string): BillboardGui
	local gui = UiTheme.New("BillboardGui", {
		Name = "QuipBubble",
		Size = UDim2.fromOffset(BUBBLE.Width, BUBBLE.Height),
		StudsOffset = Vector3.new(0, bubbleOffset(hull), 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Adornee = hull,
	})
	local body = UiTheme.Frame(gui, UDim2.new(1, -8, 1, -14), UDim2.fromOffset(4, 0), BUBBLE_FILL, "Body")
	UiTheme.Corner(body, UDim.new(0.3, 0))
	UiTheme.Stroke(body, BUBBLE_TEXT, 2.5)
	UiTheme.New("UIScale", { Name = "Pop", Scale = 0 }, body)

	local tail = UiTheme.Frame(body, UDim2.fromOffset(14, 14), UDim2.new(0.5, 0, 1, 0), BUBBLE_FILL, "Tail")
	tail.AnchorPoint = Vector2.new(0.5, 0.5)
	tail.Rotation = 45
	UiTheme.Stroke(tail, BUBBLE_TEXT, 2.5)
	local seam = UiTheme.Frame(body, UDim2.fromOffset(18, 6), UDim2.new(0.5, 0, 1, -6), BUBBLE_FILL, "Seam")
	seam.AnchorPoint = Vector2.new(0.5, 0)
	seam.ZIndex = 2

	local label = UiTheme.Label(body, {
		name = "Text",
		text = text,
		size = UDim2.new(1, -16, 1, -8),
		position = UDim2.fromOffset(8, 4),
		font = UiTheme.TitleFont,
		color = BUBBLE_TEXT,
		wrap = true,
	})
	label.TextScaled = true
	UiTheme.New("UITextSizeConstraint", { MaxTextSize = BUBBLE.MaxTextSize }, label)
	gui.Parent = hull
	-- The tag grows and shrinks with the camera zoom, so the bubble follows it while it is up.
	local follow = hull:GetAttributeChangedSignal(TAG_TOP_ATTRIBUTE):Connect(function()
		gui.StudsOffset = Vector3.new(0, bubbleOffset(hull), 0)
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
	bubbles[userId] = gui
	local scale = gui:FindFirstChild("Pop", true)
	if scale and scale:IsA("UIScale") then
		UiTheme.Tween(scale, BUBBLE.PopSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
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

local function fadeBanner(banner: TextLabel)
	if not banner.Parent then
		return
	end
	UiTheme.Tween(banner, FEED.FadeSeconds, { BackgroundTransparency = 1, TextTransparency = 1 })
	local stroke = banner:FindFirstChildOfClass("UIStroke")
	if stroke then
		UiTheme.Tween(stroke, FEED.FadeSeconds, { Transparency = 1 })
	end
	task.delay(FEED.FadeSeconds + 0.05, function()
		banner:Destroy()
	end)
end

local function announce(kind: string, a: string, b: string)
	local holder = feedHolder
	local template = pick(FEED_LINES[kind])
	if not holder or not template then
		return
	end
	local banners: { TextLabel } = {}
	for _, child in holder:GetChildren() do
		if child:IsA("TextLabel") and child.TextTransparency == 0 then
			table.insert(banners, child)
		end
	end
	table.sort(banners, function(left, right)
		return left.LayoutOrder < right.LayoutOrder
	end)
	for index = 1, #banners - FEED.MaxVisible + 1 do
		fadeBanner(banners[index])
	end

	feedCount += 1
	local banner = UiTheme.Label(holder, {
		name = "Banner",
		text = fill(template, a, b),
		size = UDim2.fromOffset(0, FEED.Height),
		textSize = FEED.TextSize,
		font = UiTheme.TitleFont,
		color = if kind == "Kill" then Colors.Accent else Colors.Text,
		layoutOrder = feedCount,
	})
	banner.AutomaticSize = Enum.AutomaticSize.X
	banner.TextTruncate = Enum.TextTruncate.None
	banner.BackgroundTransparency = 0.15
	banner.BackgroundColor3 = if kind == "Kill" then Colors.Ink else Colors.Bad
	UiTheme.Corner(banner)
	UiTheme.Stroke(banner, Colors.Accent, 2, 0.2)
	UiTheme.New("UIPadding", { PaddingLeft = UDim.new(0, 18), PaddingRight = UDim.new(0, 18) }, banner)
	local pop = UiTheme.New("UIScale", { Scale = 0.4 }, banner)
	UiTheme.Tween(pop, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
	task.delay(FEED.HoldSeconds, fadeBanner, banner)
end

local function clearAll()
	for userId in bubbles do
		dropBubble(userId)
	end
	local holder = feedHolder
	if holder then
		for _, child in holder:GetChildren() do
			if child:IsA("TextLabel") then
				child:Destroy()
			end
		end
	end
	pendingShooter = nil
	shotHitFoe = false
	activeUserId = nil
end

local function isOffMap(x: number, y: number): boolean
	return x < 0 or x > Terrain.Width() or y < -TankConfig.KillFloorMargin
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
			say(victim, "LastWords", true)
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
		say(victim, "LastWords", true)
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
	if hitFoe then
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

local function buildFeed()
	local gui = janitor:Add(UiTheme.Screen("QuipFeed", FEED_DISPLAY_ORDER, false), "Destroy") :: ScreenGui
	local holder = UiTheme.Frame(
		gui,
		UDim2.fromOffset(FEED.Width, (FEED.Height + 6) * FEED.MaxVisible),
		UDim2.new(0.5, 0, 0, FEED.Y),
		nil,
		"Feed"
	)
	holder.AnchorPoint = Vector2.new(0.5, 0)
	holder.BackgroundTransparency = 1
	UiTheme.BindScale(holder)
	UiTheme.New("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 6),
	}, holder)
	feedHolder = holder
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
	buildFeed()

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
