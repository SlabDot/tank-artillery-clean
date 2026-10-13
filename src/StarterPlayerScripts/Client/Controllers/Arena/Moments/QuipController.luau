--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local QuipConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/QuipConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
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
local FEED_BANNERS: { [string]: string } = { Kill = "banner_kill", SelfKill = "banner_self", TeamKill = "banner_team" }
local FEED_BANNER = "Banner"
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

local janitor = Janitor.new()
local rng = Random.new()
local feed: { list: GuiObject?, templates: { [string]: GuiObject } } = { list = nil, templates = {} }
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
		warn(`[QuipController] ReplicatedStorage.{ASSETS}.{BUBBLE_TEMPLATE} is missing, so quips are not shown`)
		return nil
	end
	local gui = template:Clone()
	local label = gui:FindFirstChild("Text", true)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
	local scale = gui:FindFirstChild("Pop", true)
	if scale and scale:IsA("UIScale") then
		scale.Scale = 0
	end
	local height = gui.Size.Y.Offset * ScreenFit.Scale()
	gui.StudsOffset = Vector3.new(0, bubbleOffset(hull, height), 0)
	gui.Adornee = hull
	gui.Parent = hull
	-- The tag grows and shrinks with the camera zoom, so the bubble follows it while it is up.
	local follow = hull:GetAttributeChangedSignal(TAG_TOP_ATTRIBUTE):Connect(function()
		gui.StudsOffset = Vector3.new(0, bubbleOffset(hull, height), 0)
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

local function fadeBanner(banner: GuiObject)
	if not banner.Parent or banner:GetAttribute("Fading") then
		return
	end
	banner:SetAttribute("Fading", true)
	for _, item in banner:GetDescendants() do
		if item:IsA("UIStroke") then
			UiTheme.Tween(item, FEED.FadeSeconds, { Transparency = 1 })
		elseif item:IsA("TextLabel") then
			UiTheme.Tween(item, FEED.FadeSeconds, { TextTransparency = 1 })
		elseif item:IsA("GuiObject") and item.BackgroundTransparency < 1 then
			UiTheme.Tween(item, FEED.FadeSeconds, { BackgroundTransparency = 1 })
		end
	end
	-- The banner is the HUD's stone plate, an image, so its art fades along with the rest.
	local goal: { [string]: any } = { BackgroundTransparency = 1 }
	if banner:IsA("ImageLabel") then
		goal.ImageTransparency = 1
	end
	UiTheme.Tween(banner, FEED.FadeSeconds, goal)
	task.delay(FEED.FadeSeconds + 0.05, function()
		banner:Destroy()
	end)
end

local function announce(kind: string, a: string, b: string)
	local list = feed.list
	local template = feed.templates[FEED_BANNERS[kind] or ""]
	local line = pick(FEED_LINES[kind])
	if not list or not template or not line then
		return
	end
	local banners: { GuiObject } = {}
	for _, child in list:GetChildren() do
		if child.Name == FEED_BANNER and child:IsA("GuiObject") and not child:GetAttribute("Fading") then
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
	local banner = template:Clone()
	banner.Name = FEED_BANNER
	banner.LayoutOrder = feedCount
	local label = banner:FindFirstChild("text", true)
	if label and label:IsA("TextLabel") then
		local killer = `<font color="{KILLER_COLOR}">{richEscape(a)}</font>`
		local victim = `<font color="{VICTIM_COLOR}">{richEscape(b)}</font>`
		label.RichText = true
		label.Text = fill(richEscape(line), killer, victim)
	end
	local fit = ScreenFit.Scale()
	local pop = banner:FindFirstChildOfClass("UIScale") or UiTheme.New("UIScale", { Name = "Pop" }, banner)
	pop.Scale = 0.4 * fit
	banner.Visible = true
	banner.Parent = list
	UiTheme.Tween(pop, 0.3, { Scale = fit }, Enum.EasingStyle.Back)
	task.delay(FEED.HoldSeconds, fadeBanner, banner)
end

local function clearAll()
	for userId in bubbles do
		dropBubble(userId)
	end
	local list = feed.list
	if list then
		for _, child in list:GetChildren() do
			if child.Name == FEED_BANNER then
				child:Destroy()
			end
		end
	end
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

-- MatchKillFeed/Feed holds `list` (where banners stack) and hidden banner templates, one per kind of kill.
local function bindFeed(gui: Instance)
	local root = gui:FindFirstChild(FEED_ROOT)
	local list = root and root:FindFirstChild("list")
	if not root or not root:IsA("GuiObject") or not list or not list:IsA("GuiObject") then
		warn(`[QuipController] {FEED_GUI}/{FEED_ROOT}/list is missing, so the kill feed is hidden`)
		return
	end
	for _, name in FEED_BANNERS do
		local template = root:FindFirstChild(name)
		if template and template:IsA("GuiObject") then
			template.Visible = false
			feed.templates[name] = template
		end
	end
	if not list:FindFirstChild("ViewScale") then
		UiTheme.BindScale(list)
	end
	feed.list = list
	root.Visible = true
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
