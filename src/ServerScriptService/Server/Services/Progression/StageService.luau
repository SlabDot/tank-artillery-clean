--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local GuideGate = require("@game/ReplicatedStorage/Shared/Util/Match/GuideGate")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")

local RequestStages = Packet("RequestStages")
local StageState = Packet("StageState")
local PlayStage = Packet("PlayStage")
local StageResult = Packet("StageResult")
local Notify = Packet("Notify")

local STARS_KEY = "CampaignStars"
local DAILY_KEY = "DailyChallenge"
local CHEST_PREFIX = "Chest:"
local PLAY_GAP = 2

-- The Campaign and Daily Challenges (StageConfig): which stages a player may play, starting them, and scoring them
-- in stars when they end. A stage counts like a practice duel; only its own first-clear and chest Medals pay extra.
local StageService = {}

local log = Log.new("StageService")
local lastPlay: { [Player]: number } = {}
-- The daily challenge a player's SKIP prompt was for, so the receipt clears that one.
local skipFor: { [Player]: string } = {}

local function data(): any
	return Loader.DataManager
end

local function starsOf(player: Player): { [string]: number }
	local saved = data():GetValue(player, STARS_KEY)
	return if type(saved) == "table" then saved else {}
end

local function today(): number
	return StageConfig.Day(os.time())
end

-- Today's board, reset when the saved one is from another day.
local function dailyOf(player: Player): { Day: number, Cleared: { [string]: boolean }, Chest: boolean }
	local saved = data():GetValue(player, DAILY_KEY)
	if type(saved) ~= "table" or saved.Day ~= today() then
		local fresh = { Day = today(), Cleared = {}, Chest = false }
		data():SetValue(player, DAILY_KEY, fresh)
		return fresh
	end
	if type(saved.Cleared) ~= "table" then
		saved.Cleared = {}
	end
	return saved
end

local function chapterStars(stars: { [string]: number }, chapter: StageConfig.Chapter): number
	local total = 0
	for _, stage in chapter.stages do
		total += stars[stage.id] or 0
	end
	return total
end

-- A chapter opens once the chapters before it hold its `starsToUnlock`; a stage once the one before it is cleared.
function StageService:IsUnlocked(player: Player, stageId: string): boolean
	if StageConfig.IsDaily(stageId) then
		return table.find(StageConfig.DailyPicks(today()), stageId) ~= nil
	end
	local chapter, index = StageConfig.ChapterOf(stageId)
	if not chapter or not index then
		return false
	end
	local stars = starsOf(player)
	local before = 0
	for _, other in StageConfig.Chapters do
		if other == chapter then
			break
		end
		before += chapterStars(stars, other)
	end
	if before < chapter.starsToUnlock then
		return false
	end
	return index == 1 or (stars[chapter.stages[index - 1].id] or 0) > 0
end

local function stateFor(player: Player): { [string]: any }
	local stars = starsOf(player)
	local unlocked = {}
	local chests = {}
	for _, chapter in StageConfig.Chapters do
		for _, stage in chapter.stages do
			unlocked[stage.id] = StageService:IsUnlocked(player, stage.id)
		end
		chests[chapter.id] = stars[CHEST_PREFIX .. chapter.id] == 1
	end
	local daily = dailyOf(player)
	return {
		stars = stars,
		chests = chests,
		unlocked = unlocked,
		day = daily.Day,
		picks = StageConfig.DailyPicks(daily.Day),
		dailyCleared = daily.Cleared,
		dailyChest = daily.Chest,
	}
end

function StageService:Send(player: Player)
	if player.Parent and player:GetAttribute("DataLoaded") == true then
		StageState:FireClient(player, stateFor(player))
	end
end

-- Starts stage `stageId` for `player` if they may play it; false (with a note) if not.
function StageService:Play(player: Player, stageId: string): boolean
	local stage = StageConfig.Get(stageId)
	if not stage or player:GetAttribute("DataLoaded") ~= true then
		return false
	end
	if not StageConfig.IsDaily(stageId) and not StageConfig.CampaignOpen then
		Notify:FireClient(player, { text = "The Campaign is coming soon!", kind = "warn" })
		return false
	end
	if not self:IsUnlocked(player, stageId) then
		Notify:FireClient(player, { text = "That stage is still locked", kind = "warn" })
		return false
	end
	if GuideGate.Busy(player) then
		Notify:FireClient(player, { text = "Finish the tutorial first", kind = "warn" })
		return false
	end
	local Matchmaking = Loader.MatchmakingService
	if Matchmaking:StartStage(player, stage) then
		return true
	end
	Notify:FireClient(player, { text = Matchmaking:WhyNotPractice(player) or "Can't start right now", kind = "warn" })
	return false
end

local function enemiesAlive(matchId: number, tank: any): boolean
	for _, other in Loader.ArenaService:Tanks(matchId) do
		local enemy = other ~= tank and (other.team == 0 or other.team ~= tank.team)
		if enemy and other.alive then
			return true
		end
	end
	return false
end

local function pay(player: Player, medals: number, source: string): number
	if medals > 0 and Loader.InventoryService:AddMedals(player, medals, source) then
		return medals
	end
	if medals > 0 then
		log:Error("paying %d Medals for %s failed; paid 0", medals, source)
	end
	return 0
end

local function scoreCampaign(player: Player, stage: StageConfig.Stage, earned: number): (number, number, boolean)
	local stars = starsOf(player)
	local best = stars[stage.id] or 0
	local medals = 0
	if earned > best then
		data():SetValue(player, `{STARS_KEY}.{stage.id}`, earned)
		if best == 0 then
			medals += pay(player, stage.firstClear or 0, `Stage:{stage.id}`)
		end
		best = earned
	end
	local chapter = StageConfig.ChapterOf(stage.id)
	local chest = false
	if chapter and earned > 0 and stars[CHEST_PREFIX .. chapter.id] ~= 1 then
		local cleared = true
		for _, other in chapter.stages do
			if (starsOf(player)[other.id] or 0) == 0 then
				cleared = false
			end
		end
		if cleared then
			data():SetValue(player, `{STARS_KEY}.{CHEST_PREFIX}{chapter.id}`, 1)
			medals += pay(player, chapter.chestMedals, `StageChest:{chapter.id}`)
			chest = true
		end
	end
	return best, medals, chest
end

-- `randomAllowed` is whether the all-three prize may be a random item; a bought SKIP reads it from the policy cache,
-- since it runs inside a receipt.
local function scoreDaily(
	player: Player,
	stage: StageConfig.Stage,
	won: boolean,
	randomAllowed: boolean
): (number, boolean)
	local daily = dailyOf(player)
	if not won or daily.Cleared[stage.id] or not table.find(StageConfig.DailyPicks(daily.Day), stage.id) then
		return 0, false
	end
	data():SetValue(player, `{DAILY_KEY}.Cleared.{stage.id}`, true)
	local medals = pay(player, StageConfig.DailyMedalsFor(stage), `Daily:{stage.id}`)
	local all = true
	for _, id in StageConfig.DailyPicks(daily.Day) do
		if id ~= stage.id and not daily.Cleared[id] then
			all = false
		end
	end
	if all and not daily.Chest then
		data():SetValue(player, `{DAILY_KEY}.Chest`, true)
		local prize = StageConfig.DailyPrize(daily.Day)
		local given = prize.kind == "Item"
			and prize.id ~= nil
			and randomAllowed
			and Loader.InventoryService:AddItem(player, prize.id, 1)
		if given then
			return medals, true
		end
		if prize.kind == "Item" and prize.id ~= nil and randomAllowed then
			log:Error("giving daily challenge prize %s failed; paying Medals instead", prize.id)
		end
		local amount = if prize.kind == "Medals" then prize.amount or 0 else StageConfig.DailyPrizeNoRandomMedals
		return medals + pay(player, amount, "DailyPrize"), true
	end
	return medals, false
end

-- Reads each player's tank before the arena is torn down: alive with no enemy left is a win.
local function score(matchId: number)
	local stage = Loader.RoundService:Stage(matchId)
	if not stage then
		return
	end
	for _, player in Loader.RoundService:GetPlayers(matchId) do
		if not player.Parent or player:GetAttribute("DataLoaded") ~= true then
			continue
		end
		local tank = Loader.ArenaService:TankOf(player)
		local won = tank ~= nil and tank.alive and not enemiesAlive(matchId, tank)
		local share = if tank and tank.maxHealth > 0 then tank.health / tank.maxHealth else 0
		local turns = if tank then Loader.TurnService:TurnsTaken(tank) else 0
		local earned = StageConfig.Stars(stage, won, share, turns)
		local best, medals, chest = earned, 0, false
		if StageConfig.IsDaily(stage.id) then
			medals, chest = scoreDaily(player, stage, won, RandomItemPolicy.IsAllowed(player))
		else
			best, medals, chest = scoreCampaign(player, stage, earned)
		end
		StageResult:FireClient(player, {
			id = stage.id,
			won = won,
			stars = earned,
			best = best,
			medals = medals,
			chest = chest,
			health = share,
			turns = turns,
		})
		StageService:Send(player)
		log:Info("%s %s stage %s: %d star(s)", player.Name, if won then "won" else "lost", stage.id, earned)
	end
end

-- Whether `stageId` is one of today's challenges this player hasn't cleared (so a SKIP may be sold for it).
function StageService:CanSkip(player: Player, stageId: any): boolean
	if type(stageId) ~= "string" or not StageConfig.IsDaily(stageId) or player:GetAttribute("DataLoaded") ~= true then
		return false
	end
	local daily = dailyOf(player)
	return table.find(StageConfig.DailyPicks(daily.Day), stageId) ~= nil and not daily.Cleared[stageId]
end

function StageService:SetSkipTarget(player: Player, stageId: string)
	skipFor[player] = stageId
end

-- A bought SKIP: clears the challenge it was bought for (or, if that one is already cleared or gone with the day,
-- the first one left today), paying its Medals and any all-three bonus. False when nothing is left to clear.
function StageService:GrantSkip(player: Player): boolean
	if player:GetAttribute("DataLoaded") ~= true then
		return false
	end
	local wanted = skipFor[player]
	skipFor[player] = nil
	local daily = dailyOf(player)
	local target = if wanted and self:CanSkip(player, wanted) then wanted else nil
	if not target then
		for _, id in StageConfig.DailyPicks(daily.Day) do
			if not daily.Cleared[id] then
				target = id
				break
			end
		end
	end
	local stage = if target then StageConfig.Get(target) else nil
	if not stage then
		return false
	end
	local medals, chest = scoreDaily(player, stage, true, RandomItemPolicy.Cached(player))
	StageResult:FireClient(player, { id = stage.id, won = true, stars = 0, best = 0, medals = medals, chest = chest, skipped = true })
	self:Send(player)
	log:Info("%s skipped daily %s", player.Name, stage.id)
	return true
end

function StageService:Init() end

function StageService:Start()
	for day, prize in StageConfig.DailyPrizes do
		if prize.kind == "Item" and not (prize.id and CrateConfig.Items[prize.id]) then
			log:Error("DailyPrizes[%d] names unknown item %s: it would pay Medals instead", day, tostring(prize.id))
		end
	end
	PacketGuard.connect(RequestStages, "RequestStages", 1, function(player)
		self:Send(player)
	end)
	PlayStage.OnServerEvent:Connect(function(player: Player, payload: any)
		local id = if type(payload) == "table" then payload.id else nil
		local now = os.clock()
		if type(id) ~= "string" or now - (lastPlay[player] or 0) < PLAY_GAP then
			return
		end
		lastPlay[player] = now
		self:Play(player, id)
	end)
	GameEvents.RoundEnded:Connect(function(matchId: number)
		score(matchId)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastPlay[player] = nil
		skipFor[player] = nil
	end)
end

return StageService
