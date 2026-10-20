--!strict
-- Pcall-guarded wrapper over Roblox AnalyticsService: onboarding and join funnels, economy events and an
-- anonymous per-leave log. Every call no-ops where the engine service is unavailable.
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Funnel = require("@game/ReplicatedStorage/Shared/Config/Core/OnboardingFunnel")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")

local JoinTelemetryPacket = Packet("JoinTelemetry")

local AnalyticsService = {}

local serviceLog = Log.new("AnalyticsService")
local RobloxAnalytics: any

-- Session-scoped. Joined, DataLoaded and Spawned fire server-side on the join path; Revealed is the client saying
-- the loading screen handed off, the only step that proves the player saw the game. Names are dashboard-stable.
local JOIN_FUNNEL_NAME = "join funnel"
local JOIN_STEPS: { string } = {
	"Joined",
	"DataLoaded",
	"Spawned",
	"Revealed",
}
local JOIN_SPAWNED = table.find(JOIN_STEPS, "Spawned") :: number
local JOIN_REVEALED = table.find(JOIN_STEPS, "Revealed") :: number

-- FunnelStep is saved as STORED_BASE + step. Anything lower was saved under an older numbering of the funnel,
-- whose numbers mean other steps now. The numberings kept here, newest first, each map their steps onto the one
-- after them: base 9000 had no RollsCollect or AimShown; base 8000 had no SecondTurn, ThirdShot or ResultsShown, no Play menu, Supply Drop CLAIM, QUESTS or
-- shop marks, no ThirdMatchQueued and no StarterPackShown; base 7000 had no second shot, no panel open/close steps and no SecondMatchQueued (GuideTanks and
-- GuideWeapons map to the panel closed, which they had to be to get further); base 6000 had no Starter Pack or Daily
-- step (a player who had finished it stays finished); base 5000 had no match milestones (a player past a guide step
-- had played the matches it waits for); base 4000 had no HintDrive and a GuideLevels nobody reached (it resumes at
-- GuideTanks); base 3000 still had the tutorial rematch's three steps (a player inside them resumes at TRAINING
-- DONE!). A player saved under anything older is past onboarding if they have played, else starts over.
local STORED_BASE = 10000
local OLDER_NUMBERINGS: { { base: number, steps: { number } } } = {
	{
		base = 9000,
		steps = {
			1, 2, 3, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22,
			23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41,
		},
	},
	{
		base = 8000,
		steps = { 1, 2, 3, 4, 5, 6, 7, 9, 11, 13, 14, 15, 16, 17, 18, 20, 21, 23, 24, 25, 26, 28, 30, 32, 35, 36, 37, 38, 39 },
	},
	{ base = 7000, steps = { 1, 2, 3, 4, 5, 6, 7, 9, 10, 12, 15, 17, 18, 21, 22, 23, 24, 25, 26, 27, 28, 29 } },
	{ base = 6000, steps = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 19, 20, 22 } },
	{ base = 5000, steps = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 16, 17, 18, 19, 20 } },
	{ base = 4000, steps = { 1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 11, 12, 13, 14, 15, 16, 17, 18 } },
	{ base = 3000, steps = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 13, 13, 13, 14, 15, 16, 18 } },
}
-- Progression paths: how long players take to clear each account level and each rank.
local LEVEL_PATH = "AccountLevel"
local RANK_PATH = "Rank"

-- Cache of the persisted FunnelStep so hot paths skip the profile read.
local funnelStep: { [number]: number } = {}
-- Respawns re-run SpawnPlayer; only the first join counts.
local loggedJoinSteps: { [number]: { [number]: boolean } } = {}

-- A per-server budget kept well under Roblox's analytics rate limit, which also grows with the player count: a
-- runaway caller loses its own events here instead of getting every event on the server throttled.
local BUDGET_WINDOW = 60
local BUDGET_BASE = 60
local BUDGET_PER_PLAYER = 10
local budgetStart = os.clock()
local budgetUsed = 0
local budgetDropped = 0

local function withinBudget(): boolean
	local now = os.clock()
	if now - budgetStart >= BUDGET_WINDOW then
		if budgetDropped > 0 then
			serviceLog:Warn("analytics events went over the per-minute budget; %d dropped last minute", budgetDropped)
		end
		budgetStart, budgetUsed, budgetDropped = now, 0, 0
	end
	if budgetUsed >= BUDGET_BASE + BUDGET_PER_PLAYER * #Players:GetPlayers() then
		budgetDropped += 1
		return false
	end
	budgetUsed += 1
	return true
end

local function safeLog(fn: (...any) -> ...any, ...)
	if not withinBudget() then
		return
	end
	local ok, err = pcall(fn, ...)
	if not ok then
		serviceLog:Warn("a Roblox AnalyticsService call failed: %s; that event is dropped", tostring(err))
	end
end

local function getSessionId(player: Player): string
	local id = player:GetAttribute("AnalyticsSessionId")
	if not id then
		id = player.UserId .. "_" .. tostring(os.time()) .. "_" .. tostring(math.random(1000, 9999))
		player:SetAttribute("AnalyticsSessionId", id)
	end
	return tostring(id)
end

-- The step a value saved under an older numbering means now, or nil when it is from none of them.
local function migrated(saved: number): number?
	for index, numbering in OLDER_NUMBERINGS do
		if saved > numbering.base and saved < numbering.base + 1000 then
			local step = numbering.steps[saved - numbering.base] or 0
			for newer = index - 1, 1, -1 do
				step = OLDER_NUMBERINGS[newer].steps[step] or step
			end
			return step
		end
	end
	return nil
end

-- Nil until the profile loads: seeding from an unloaded profile would read 0 and replay old steps.
local function readFunnelStep(player: Player): number?
	local cached = funnelStep[player.UserId]
	if cached then return cached end
	if player:GetAttribute("DataLoaded") ~= true then return nil end
	local DataManager = Loader.DataManager
	if not DataManager then return nil end
	local saved = tonumber(DataManager:GetValue(player, "FunnelStep")) or 0
	local step = saved - STORED_BASE
	local older = if saved > 0 and saved < STORED_BASE then migrated(saved) else nil
	if older then
		step = older
		pcall(function() DataManager:SetValue(player, "FunnelStep", STORED_BASE + step) end)
	elseif saved > 0 and saved < STORED_BASE then
		local played = tonumber(DataManager:GetValue(player, "Stats.MatchesPlayed")) or 0
		step = if played > 0 then Funnel.Final else 0
		pcall(function() DataManager:SetValue(player, "FunnelStep", STORED_BASE + step) end)
	end
	step = math.max(0, step)
	funnelStep[player.UserId] = step
	return step
end

local function saveFunnelStep(player: Player, step: number)
	local DataManager = Loader.DataManager
	if DataManager then
		pcall(function() DataManager:SetValue(player, "FunnelStep", STORED_BASE + step) end)
	end
end

-- Raises the stored step without logging, so a player already past a step doesn't replay it.
function AnalyticsService:MarkOnboardingStep(player: Player, step: number)
	if not player or not player.Parent then return end
	step = math.floor(tonumber(step) or 0)
	if step <= 0 then return end
	local prev = readFunnelStep(player)
	if not prev or prev >= step then return end
	funnelStep[player.UserId] = step
	saveFunnelStep(player, step)
end

function AnalyticsService:GetOnboardingStep(player: Player): number
	if not player then return 0 end
	return readFunnelStep(player) or 0
end

-- At most once per player lifetime. Steps are a ladder: only the step reached is sent, because Roblox completes
-- any earlier step that was skipped. Returns true if anything new was logged.
function AnalyticsService:LogOnboardingStep(player: Player, step: number): boolean
	if not player or not player.Parent then return false end
	step = math.floor(tonumber(step) or 0)
	local stepName = Funnel.Names[step]
	if not stepName or step < Funnel.Started then return false end

	local prev = readFunnelStep(player)
	if not prev or prev >= step then return false end

	funnelStep[player.UserId] = step
	saveFunnelStep(player, step)

	if not RobloxAnalytics then return true end
	safeLog(function()
		RobloxAnalytics:LogOnboardingFunnelStepEvent(player, step, stepName)
	end)
	return true
end

-- One step of a recurring funnel (FunnelService), under that attempt's session id.
function AnalyticsService:LogFunnelStep(player: Player, funnelName: string, sessionId: string, step: number, stepName: string)
	if not RobloxAnalytics or not player or not player.Parent then return end
	safeLog(function()
		RobloxAnalytics:LogFunnelStepEvent(player, funnelName, sessionId, step, stepName)
	end)
end

-- Returns true if the step was newly logged.
function AnalyticsService:LogJoinStep(player: Player, step: number): boolean
	if not player or not player.Parent then return false end
	local stepName = JOIN_STEPS[step]
	if not stepName then return false end

	local userId = player.UserId
	loggedJoinSteps[userId] = loggedJoinSteps[userId] or {}
	if loggedJoinSteps[userId][step] then return false end
	loggedJoinSteps[userId][step] = true

	if RobloxAnalytics then
		local sessionId = getSessionId(player)
		safeLog(function()
			RobloxAnalytics:LogFunnelStepEvent(player, JOIN_FUNNEL_NAME, sessionId, step, stepName)
		end)
	end
	return true
end

function AnalyticsService:LogCustom(player: Player, eventName: string, value: number?, customData: any?)
	if not RobloxAnalytics then return end
	if not player or not player.Parent then return end

	safeLog(function()
		if customData then
			RobloxAnalytics:LogCustomEvent(player, eventName, value or 1, customData)
		else
			RobloxAnalytics:LogCustomEvent(player, eventName, value or 1)
		end
	end)
end

-- Roblox groups anything past its currency, 20 transaction-type and 100 SKU limits into "Other", so there are
-- two currencies (Medals, Keys), built-in transaction names only, and SKU details must stay bounded.
local CURRENCY_NAME = "Medals"
local CURRENCIES: { [string]: boolean } = { Medals = true, Keys = true }

-- The bucket is the SKU part before ":". Unlisted buckets fall back to Gameplay.
local SKU_TX: { [string]: string } = {
	Daily      = "TimedReward",
	Playtime   = "TimedReward",
	Round      = "Gameplay",
	Quest      = "Gameplay",
	Group      = "Gameplay",
	RobuxPack  = "IAP",
	-- Medals paid back for a Robux purchase that could not be delivered.
	RobuxRefund = "IAP",
	SkinDuplicate = "IAP",
	Admin      = "Gameplay",
	Shop       = "Shop",
	ShopRefund = "Shop",
	CrateRefund = "Shop",
	StreakSaveRefund = "Shop",
	BotTakeoverRefund = "Shop",
	SpectatorAirdropRefund = "Shop",
	CrateOpen  = "Shop",
	DraftReroll = "Shop",
	DraftAllWeapons = "Shop",
	QuestSkip  = "Shop",
	QuestReset = "Shop",
	QuestCompleteAll = "Shop",
}

-- Buckets whose detail is a short fixed list (shop entries, products, crates, items) keep it; any other detail
-- (levels, quest positions) is dropped, so the SKU count stays far under the cap.
local DETAILED_BUCKETS: { [string]: boolean } = {
	Shop = true,
	RobuxPack = true,
	RobuxRefund = true,
	CrateOpen = true,
	Crate = true,
	MedalCrate = true,
	Item = true,
}

local function txTypeFor(sku: string): string
	local bucket = string.match(sku, "^([^:]+)") or sku
	return SKU_TX[bucket] or "Gameplay"
end

local function boundedSku(sku: string): string
	local bucket = string.match(sku, "^([^:]+)") or sku
	return if DETAILED_BUCKETS[bucket] then sku else bucket
end

local function currencyBalance(player: Player, currency: string?): number
	local DataManager = Loader.DataManager
	if not DataManager then return 0 end
	return tonumber(DataManager:GetValue(player, currency or CURRENCY_NAME)) or 0
end

-- Custom-field values are capped at 8,000 unique combinations, so every value is bucketed.
local CF3 = Enum.AnalyticsCustomFieldKeys.CustomField03.Name

-- Session length, not lifetime playtime: how far into a sitting the income arrives.
local function sessionBucket(player: Player): string
	local joinTime = tonumber(player:GetAttribute("JoinTime"))
	if not joinTime then return "t:?" end
	local secs = os.time() - joinTime
	if secs < 300 then return "t:0-5m" end
	if secs < 900 then return "t:5-15m" end
	if secs < 1800 then return "t:15-30m" end
	if secs < 3600 then return "t:30-60m" end
	if secs < 7200 then return "t:1-2h" end
	return "t:2h+"
end

local function dimensions(player: Player): { [string]: string }
	return {
		[CF3] = sessionBucket(player),
	}
end

-- Raw passthrough; prefer LogCurrencySource/LogCurrencySink.
function AnalyticsService:LogEconomyEvent(
	player: Player, flowType: any, currencyType: string, amount: number,
	endingBalance: number, transactionType: string, itemSku: string, customFields: any?
)
	if not RobloxAnalytics then return end
	if not player or not player.Parent then return end

	safeLog(function()
		if customFields then
			RobloxAnalytics:LogEconomyEvent(player, flowType, currencyType, amount,
				endingBalance, transactionType, itemSku, customFields)
		else
			RobloxAnalytics:LogEconomyEvent(player, flowType, currencyType, amount,
				endingBalance, transactionType, itemSku)
		end
	end)
end

-- Trickle buckets are summed per (flow, sku) and sent once per window, on leave and on shutdown: same totals,
-- far fewer events. A flushed event carries the balance at flush time.
local COALESCE_WINDOW = 30

-- Grants paid in bursts: claiming every reached level at once, Mastery stars and Collection steps landing together.
local TRICKLE_BUCKETS: { [string]: boolean } = {
	Level = true,
	Mastery = true,
	Collection = true,
}

local function isTrickle(sku: string): boolean
	local bucket = string.match(sku, "^([^:]+)") or sku
	return TRICKLE_BUCKETS[bucket] == true
end

type Bucket = { flow: any, currency: string, sku: string, amount: number }
local coalesced: { [Player]: { [string]: Bucket } } = {}

local function accumulate(player: Player, flow: any, currency: string, sku: string, amount: number)
	local buckets = coalesced[player]
	if not buckets then
		buckets = {}
		coalesced[player] = buckets
	end
	-- A source and a sink with the same sku must never be summed together.
	local key = `{flow}|{currency}|{sku}`
	local bucket = buckets[key]
	if bucket then
		bucket.amount += amount
	else
		buckets[key] = { flow = flow, currency = currency, sku = sku, amount = amount }
	end
end

local function flushPlayer(player: Player)
	local buckets = coalesced[player]
	coalesced[player] = nil
	if not buckets then return end
	-- The API needs a live player; a leaver loses the tail of their trickle.
	if not (player and player.Parent) then return end

	local dims = dimensions(player)
	for _, bucket in pairs(buckets) do
		if bucket.amount > 0 then
			AnalyticsService:LogEconomyEvent(player, bucket.flow, bucket.currency, bucket.amount,
				currencyBalance(player, bucket.currency), txTypeFor(bucket.sku), bucket.sku, dims)
		end
	end
end

local function flushAll()
	for player in pairs(coalesced) do
		flushPlayer(player)
	end
end

-- `currency` is "Medals" (the default) or "Keys"; `sku` is the grant's source, e.g. "Shop:Rookie".
function AnalyticsService:LogCurrencySource(player: Player, amount: number, sku: string, currency: string?)
	if not player or not player.Parent then return end
	amount = math.floor(tonumber(amount) or 0)
	if amount <= 0 or not CURRENCIES[currency or CURRENCY_NAME] then return end
	sku = boundedSku(sku)
	if isTrickle(sku) then
		accumulate(player, Enum.AnalyticsEconomyFlowType.Source, currency or CURRENCY_NAME, sku, amount)
		return
	end
	self:LogEconomyEvent(player, Enum.AnalyticsEconomyFlowType.Source, currency or CURRENCY_NAME,
		amount, currencyBalance(player, currency), txTypeFor(sku), sku, dimensions(player))
end

function AnalyticsService:LogCurrencySink(player: Player, amount: number, sku: string, currency: string?)
	if not player or not player.Parent then return end
	amount = math.floor(tonumber(amount) or 0)
	if amount <= 0 or not CURRENCIES[currency or CURRENCY_NAME] then return end
	sku = boundedSku(sku)
	self:LogEconomyEvent(player, Enum.AnalyticsEconomyFlowType.Sink, currency or CURRENCY_NAME,
		amount, currencyBalance(player, currency), txTypeFor(sku), sku, dimensions(player))
end

function AnalyticsService:Init()
	local ok, svc = pcall(function()
		return game:GetService("AnalyticsService")
	end)
	if ok and svc then
		RobloxAnalytics = svc
	else
		serviceLog:Warn("Roblox AnalyticsService is unavailable; every analytics event is skipped on this server")
	end
end

-- Where do players quit? Leave lines carry no UserId or name, only where they were, and a per-server tally.
local leaveTally: { [string]: number } = {}
local leaveTotal = 0
local TALLY_EVERY = 10
-- A join still on the loading screen this long is warned about, and reported as an error past the second mark; a
-- loading screen that took longer than SLOW_REVEAL_SECONDS is warned about once it hands off.
local SLOW_LOADING_SECONDS = 30
local STUCK_LOADING_SECONDS = 90
local SLOW_REVEAL_SECONDS = 20
local log = Log.new("Join")
-- os.clock() at join, and the loading screen's own time once it handed off, by UserId.
local joinedAt: { [number]: number } = {}
local revealedAfter: { [number]: number } = {}
-- The loading screen's stage as the client last reported it. Nothing reported means its controllers have not
-- started: the game is still downloading or the client is still copying its screens.
local loadingStage: { [number]: string } = {}
local LOADING_STAGES: { [string]: true } = {
	Download = true,
	Server = true,
	Save = true,
	Controllers = true,
	FirstMatch = true,
	Arena = true,
	Art = true,
	Lobby = true,
}
local MAX_STAGE_TIMES = 12

local PHASE_NAMES: { [string]: string } = { Countdown = "Starting", Active = "Playing", Ending = "Results" }

-- Where a player is right now, from their attributes and their match. Called as they leave, so every read is guarded.
local function stageOf(player: Player): string
	if player:GetAttribute("DataLoaded") ~= true then
		return "Loading:Profile"
	end
	if revealedAfter[player.UserId] == nil then
		return `Loading:Screen:{loadingStage[player.UserId] or "Download"}`
	end
	local ok, match = pcall(function()
		return Loader.RoundService:MatchOf(player)
	end)
	if ok and match then
		local phase = Loader.RoundService:GetPhase(match.id)
		return `Match:{match.practice or "Real"}:{PHASE_NAMES[phase] or phase}`
	end
	if player:GetAttribute("InMatch") == true then
		return if player:GetAttribute("FirstMatchRound") ~= nil then "Match:First" else "Match"
	end
	if ServerRole.IsMatchServer() then
		return "MatchServer:Waiting"
	end
	local queue = player:GetAttribute("QueueMode")
	if type(queue) == "string" then
		return `Queue:{queue}`
	end
	if player:GetAttribute("RoomId") ~= nil then
		return "Lobby:Room"
	end
	local guide = player:GetAttribute("LobbyGuide")
	if type(guide) == "string" then
		return `Guide:{guide}`
	end
	return "Lobby"
end

local function dumpTally(reason: string)
	if leaveTotal <= 0 then return end
	local rows = {}
	for bucket, n in pairs(leaveTally) do
		table.insert(rows, { bucket = bucket, n = n })
	end
	table.sort(rows, function(a, b) return a.n > b.n end)
	local parts = {}
	for _, r in ipairs(rows) do
		table.insert(parts, ("%s=%d(%d%%)"):format(r.bucket, r.n, math.floor(r.n / leaveTotal * 100 + 0.5)))
	end
	print(("[LeaveStats] %s — %d leave(s) this server | %s"):format(reason, leaveTotal, table.concat(parts, "  ")))
end

local function sessionBand(session: number): string
	if session < 0 then return "?" end
	if session <= 10 then return "0-10s" end
	if session <= 60 then return "10-60s" end
	if session <= 300 then return "1-5m" end
	if session <= 1800 then return "5-30m" end
	return "30m+"
end

local function funnelName(player: Player): string
	local step = funnelStep[player.UserId] or 0
	return if step >= Funnel.Final then "Done" else Funnel.NameFor(step)
end

local function logLeave(player: Player)
	local joined = joinedAt[player.UserId]
	local session = if joined then math.floor(os.clock() - joined) else -1
	local stage = stageOf(player)
	local funnel = funnelName(player)

	leaveTally[stage] = (leaveTally[stage] or 0) + 1
	leaveTotal += 1

	-- The dashboard groups by unique message text, so the warn stays bounded; exact seconds only go to print.
	print(("[Leave] stage=%s funnel=%s session=%ss"):format(stage, funnel, session >= 0 and tostring(session) or "?"))
	warn(("[Leave] stage=%s funnel=%s band=%s"):format(stage, funnel, sessionBand(session)))
	-- Leaving before the game ever showed is the loss to chase: an error, so it is in /errors and the error report.
	if stage:sub(1, 8) == "Loading:" then
		log:Error("player left still loading (%s) after %s; see [JoinTiming]", stage, sessionBand(session))
	end

	if leaveTotal % TALLY_EVERY == 0 then dumpTally("rolling") end
end

-- The client's "Stage=secs ..." list, rebuilt from known stage names only, and the stage that took longest.
local function stageTimesOf(raw: any): (string, string)
	if type(raw) ~= "string" then
		return "", "?"
	end
	local parts = {}
	local slowest, slowestSecs = "?", -1
	for name, digits in string.gmatch(string.sub(raw, 1, 250), "(%a+)=(%d+)") do
		local secs = tonumber(digits) or 0
		if LOADING_STAGES[name] and #parts < MAX_STAGE_TIMES then
			table.insert(parts, `{name}={secs}`)
			if secs > slowestSecs then
				slowest, slowestSecs = name, secs
			end
		end
	end
	return table.concat(parts, " "), slowest
end

-- Warns while a join sits on the loading screen, and reports it as an error once it is plainly stuck.
local function watchLoading(player: Player)
	local userId = player.UserId
	for _, mark in { SLOW_LOADING_SECONDS, STUCK_LOADING_SECONDS } do
		local joined = joinedAt[userId]
		if not joined then
			return
		end
		task.wait(math.max(0, joined + mark - os.clock()))
		if not player.Parent or revealedAfter[userId] ~= nil then
			return
		end
		local text = ("still loading after %ds (%s, funnel=%s)"):format(mark, stageOf(player), funnelName(player))
		if mark >= STUCK_LOADING_SECONDS then
			log:Error(text)
		else
			log:Warn(text)
		end
	end
end

function AnalyticsService:LogProgressionComplete(player: Player, path: string, level: number)
	if not RobloxAnalytics or not player or not player.Parent or level < 1 then return end
	safeLog(function()
		RobloxAnalytics:LogProgressionCompleteEvent(player, path, level, `{path} {level}`)
	end)
end

function AnalyticsService:Start()
	-- Reaching a level or rank clears the one below it.
	GameEvents.AccountLevelUp:Connect(function(player: Player, level: number)
		AnalyticsService:LogProgressionComplete(player, LEVEL_PATH, level - 1)
	end)
	GameEvents.RankChanged:Connect(function(player: Player, newRank: number, oldRank: number)
		for rank = oldRank, newRank - 1 do
			AnalyticsService:LogProgressionComplete(player, RANK_PATH, rank)
		end
	end)
	local function logJoin(player: Player)
		joinedAt[player.UserId] = os.clock()
		if player:GetAttribute("JoinTime") == nil then
			player:SetAttribute("JoinTime", os.time())
		end
		task.spawn(watchLoading, player)
		AnalyticsService:LogJoinStep(player, 1)
		if not player:GetAttribute("DataLoaded") then
			player:GetAttributeChangedSignal("DataLoaded"):Wait()
		end
		-- DataLoaded is false on a failed load: the player is being kicked.
		if not player.Parent or player:GetAttribute("DataLoaded") ~= true then return end
		AnalyticsService:LogJoinStep(player, 2)
		warn(("[Join] funnel=%s"):format(Funnel.NameFor(AnalyticsService:GetOnboardingStep(player))))
		if not player.Character then
			player.CharacterAdded:Wait()
		end
		AnalyticsService:LogJoinStep(player, JOIN_SPAWNED)
	end
	Players.PlayerAdded:Connect(function(player) task.spawn(logJoin, player) end)
	for _, player in ipairs(Players:GetPlayers()) do task.spawn(logJoin, player) end

	-- LogJoinStep dedupes, so a repeated or spoofed packet cannot spam the custom event.
	JoinTelemetryPacket.OnServerEvent:Connect(function(player, data)
		if type(data) == "table" and data.revealSeconds == nil then
			if LOADING_STAGES[data.stage] and revealedAfter[player.UserId] == nil then
				loadingStage[player.UserId] = data.stage
			end
			return
		end
		if AnalyticsService:LogJoinStep(player, JOIN_REVEALED) then
			-- Past the loading screen even when the reported time is missing or garbled.
			revealedAfter[player.UserId] = math.floor(os.clock() - (joinedAt[player.UserId] or os.clock()))
			local secs = (type(data) == "table") and tonumber(data.revealSeconds) or nil
			if secs and secs == secs and secs >= 0 then
				secs = math.clamp(math.round(secs), 0, 600)
				revealedAfter[player.UserId] = secs
				AnalyticsService:LogCustom(player, "JoinRevealSeconds", secs)
				local stages, slowest = stageTimesOf(data.stages)
				if secs > SLOW_REVEAL_SECONDS then
					log:Warn(
						"slow loading screen: %ds before the game showed (funnel=%s, slowest=%s)",
						secs,
						funnelName(player),
						slowest
					)
				end
				print(("[JoinTiming] #%s client REVEALED after %ds (loading screen handed off) %s")
					:format(tostring(player:GetAttribute("JoinTag") or "?"), secs, stages))
			end
		end
	end)

	task.spawn(function()
		while true do
			task.wait(COALESCE_WINDOW)
			flushAll()
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		pcall(logLeave, player)
		pcall(flushPlayer, player)
		loggedJoinSteps[player.UserId] = nil
		funnelStep[player.UserId] = nil
		joinedAt[player.UserId] = nil
		revealedAfter[player.UserId] = nil
		loadingStage[player.UserId] = nil
	end)

	game:BindToClose(function()
		pcall(flushAll)
		dumpTally("server closing")
	end)
end

return AnalyticsService
