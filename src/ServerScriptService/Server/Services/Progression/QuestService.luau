--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local QuestKit = require("@game/ServerScriptService/Modules/QuestKit")
local WalletKit = require("@game/ServerScriptService/Modules/Economy/WalletKit")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local QuestConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/QuestConfig")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local QuestState = Packet("QuestState")
local RequestQuests = Packet("RequestQuests")
local ClaimQuest = Packet("ClaimQuest")
local SkipQuest = Packet("SkipQuest")
local ResetDailyQuests = Packet("ResetDailyQuests")
local ClaimAllQuests = Packet("ClaimAllQuests")
local Notify = Packet("Notify")

local PROFILE_KEYS: { [string]: string } = { Daily = "DailyQuests", Beginner = "Quests" }
local BOARD_ORDER: { QuestConfig.BoardId } = { "Daily", "Beginner" }
local ACTION_GAP = 0.25
local DAY_CHECK_SECONDS = 30
local MAX_ID_LENGTH = 64
-- Quests count bot practice and stages too; a training round alone and custom games (friends trading wins) don't.
local UNSCORED_PRACTICE: { [string]: boolean } = { Solo = true, Custom = true }
local BOT_PRACTICE: { [string]: boolean } = { Bot = true, Stage = true }

type BoardId = QuestConfig.BoardId
type Runtime = {
	id: BoardId,
	config: QuestConfig.Board,
	kit: QuestKit.Board,
	byId: { [string]: QuestConfig.Quest },
	positions: { [string]: number },
}

export type QuestRow = {
	id: string,
	text: string,
	kind: string,
	progress: number,
	target: number,
	complete: boolean,
	claimed: boolean,
	locked: boolean,
	skipCost: number,
	rewards: { medals: number, item: string? },
}

export type BoardState = {
	title: string,
	quests: { QuestRow },
	resetsAt: number?,
	resetCost: number?,
}

export type State = { boards: { [string]: BoardState } }

local QuestService = {}

local log = Log.new("QuestService")
local boards: { [string]: Runtime } = {}
local matchFinished = Signal.new()
local medals: WalletKit.Wallet
local lastAction: { [Player]: number } = {}
local teamMatchPending: number? = nil
local lastDay = 0

local function today(): number
	return os.time() // QuestConfig.DaySeconds
end

local function dailyPicks(day: number): { string }
	local ids = {}
	for _, quest in QuestConfig.Daily.quests do
		table.insert(ids, quest.id)
	end
	local random = Random.new(day)
	for i = #ids, 2, -1 do
		local j = random:NextInteger(1, i)
		ids[i], ids[j] = ids[j], ids[i]
	end
	return table.move(ids, 1, math.min(QuestConfig.DailyCount, #ids), 1, {})
end

-- A reset prefers quests that were not in the last set, topping up from it when the pool is small.
local function freshPicks(previous: { string }): { string }
	local fresh, repeats = {}, {}
	for _, quest in QuestConfig.Daily.quests do
		table.insert(if table.find(previous, quest.id) then repeats else fresh, quest.id)
	end
	local random = Random.new()
	random:Shuffle(fresh)
	random:Shuffle(repeats)
	table.move(repeats, 1, #repeats, #fresh + 1, fresh)
	return table.move(fresh, 1, math.min(QuestConfig.DailyCount, #fresh), 1, {})
end

-- Unpicked daily quests are marked claimed so QuestKit's Set board treats only today's picks as active.
local function rollDaily(raw: any, day: number, chosen: { string }?)
	local picks = chosen or dailyPicks(day)
	local claimed = {}
	for _, quest in QuestConfig.Daily.quests do
		if not table.find(picks, quest.id) then
			claimed[quest.id] = true
		end
	end
	raw.Progress = {}
	raw.Claimed = claimed
	raw.Weapons = {}
	raw.Picks = picks
	raw.Day = day
end

local function boardTable(id: string, player: Player): any
	local data = PlayerProfile.Get(player)
	local raw = data and data[PROFILE_KEYS[id]]
	if type(raw) ~= "table" then
		return nil
	end
	if id == "Daily" then
		local day = today()
		if raw.Day ~= day or type(raw.Picks) ~= "table" then
			rollDaily(raw, day)
		end
	end
	return raw
end

local function medalBalance(player: Player): number?
	local data = PlayerProfile.Get(player)
	return if data then tonumber(data.Medals) or 0 else nil
end

-- The price of swapping a daily quest for another (RefreshDaily); quests are never sold finished.
local function skipCost(runtime: Runtime, quest: QuestConfig.Quest): number
	return quest.skipCost or runtime.config.skipCost or 0
end

local function row(runtime: Runtime, raw: any, quest: QuestConfig.Quest, locked: boolean): QuestRow
	local claimed = raw.Claimed[quest.id] == true
	local progress = math.min(tonumber(raw.Progress[quest.id]) or 0, quest.target)
	return {
		id = quest.id,
		text = quest.text,
		kind = quest.kind,
		progress = if claimed then quest.target else math.floor(progress),
		target = quest.target,
		complete = claimed or progress >= quest.target,
		claimed = claimed,
		locked = locked and not claimed,
		skipCost = skipCost(runtime, quest),
		rewards = { medals = quest.rewards.Medals or 0, item = quest.rewards.Item },
	}
end

local function rows(runtime: Runtime, player: Player): { QuestRow }
	runtime.kit:GetViews(player)
	local raw = boardTable(runtime.id, player)
	local list = {}
	if not raw or type(raw.Progress) ~= "table" or type(raw.Claimed) ~= "table" then
		return list
	end
	if runtime.id == "Daily" then
		for _, id in raw.Picks do
			local quest = runtime.byId[tostring(id)]
			if quest then
				table.insert(list, row(runtime, raw, quest, false))
			end
		end
		return list
	end
	local index = tonumber(raw.Index) or 1
	for position, quest in runtime.config.quests do
		table.insert(list, row(runtime, raw, quest, position > index))
	end
	return list
end

local function hasUnclaimed(list: { QuestRow }): boolean
	for _, entry in list do
		if not entry.claimed then
			return true
		end
	end
	return false
end

local function findView(runtime: Runtime, player: Player, questId: string): QuestKit.QuestView?
	for _, view in runtime.kit:GetViews(player) do
		if tostring(view.quest.id) == questId then
			return view
		end
	end
	return nil
end

local function notify(player: Player, text: string, kind: string)
	Notify:FireClient(player, { text = text, kind = kind })
end

local function noteWeapon(player: Player, weaponId: string)
	for id, runtime in boards do
		local raw = boardTable(id, player)
		if not raw then
			continue
		end
		for _, view in runtime.kit:GetViews(player) do
			if view.quest.kind ~= "DistinctWeapons" then
				continue
			end
			if type(raw.Weapons) ~= "table" then
				raw.Weapons = {}
			end
			local key = tostring(view.quest.id)
			local used = if type(raw.Weapons[key]) == "table" then raw.Weapons[key] else {}
			used[weaponId] = true
			raw.Weapons[key] = used
		end
	end
end

local function retryPending(runtime: Runtime, player: Player)
	local left = runtime.kit:RetryPending(player)
	if left > 0 then
		local key = `{player.UserId}:{runtime.id}`
		log:WarnOnce(key, "%s quest rewards still unpaid after a retry; kept pending for the next retry", runtime.id)
	end
end

local function settleMatch(matchId: number, won: (Player) -> boolean)
	local RoundService = Loader.RoundService
	for _, player in RoundService:GetPlayers(matchId) do
		if player.Parent and RoundService:GetStatus(player, matchId) ~= "Left" then
			matchFinished:Fire(player, won(player))
		end
	end
end

local function isBotPractice(matchId: number?): boolean
	return BOT_PRACTICE[Loader.RoundService:PracticeKind(matchId) or ""] == true
end

-- Practice reports no bot as a victim to GameEvents.TankDamaged/TankDestroyed (rewards and stats skip it), so quests
-- read those hits from TankHit instead.
local function botPracticeShooter(victimId: number, shooterId: number?): Player?
	local shooter = shooterId and Players:GetPlayerByUserId(shooterId)
	if not shooter or Players:GetPlayerByUserId(victimId) then
		return nil
	end
	local match = Loader.RoundService:MatchOf(shooter)
	return if match and isBotPractice(match.id) then shooter else nil
end

local function bindKinds(runtime: Runtime)
	local kit = runtime.kit
	for _, kind in { "Win", "Play", "Damage", "Kill", "Shot", "Earn" } do
		kit:DefineKind(kind)
	end
	kit:DefineKind("DistinctWeapons", {
		read = function(player: Player, _filter: QuestKit.Filter?, quest: QuestKit.Definition): number
			local raw = boardTable(runtime.id, player)
			local used = raw and type(raw.Weapons) == "table" and raw.Weapons[tostring(quest.id)]
			local count = 0
			if type(used) == "table" then
				for _ in used do
					count += 1
				end
			end
			return count
		end,
	})

	kit:Track(matchFinished, "Play", function(player: Player)
		return player, 1
	end)
	kit:Track(matchFinished, "Win", function(player: Player, won: boolean)
		return if won then player else nil, 1
	end)
	kit:Track(GameEvents.TankDamaged, "Damage", function(victim: Player, attacker: Player?, amount: number)
		if not attacker or attacker == victim or Loader.RoundService:AreTeammates(attacker, victim) then
			return nil
		end
		return attacker, amount
	end)
	kit:Track(GameEvents.TankDestroyed, "Kill", function(_victim: Player, killer: Player?)
		return killer, 1
	end)
	kit:Track(GameEvents.TankHit, "Damage", function(victimId: number, shooterId: number?, amount: number)
		return botPracticeShooter(victimId, shooterId), amount
	end)
	kit:Track(GameEvents.TankHit, "Kill", function(victimId: number, shooterId: number?, _amount: number, killed: boolean)
		return if killed then botPracticeShooter(victimId, shooterId) else nil, 1
	end)
	kit:Track(GameEvents.ShotFired, "Shot", function(player: Player, weaponId: string)
		return player, 1, { weapon = weaponId }
	end)
	kit:Track(GameEvents.CurrencyEarned, "Earn", function(player: Player, amount: number, source: string)
		return player, amount, { source = source }
	end)
	kit:RefreshOn(GameEvents.ShotFired, "DistinctWeapons", function(player: Player)
		return player
	end)

	kit:DefineReward("Medals", function(player: Player, value: any)
		local amount = math.floor(tonumber(value) or 0)
		return amount <= 0 or Loader.InventoryService:AddMedals(player, amount, "Quest")
	end)
	kit:DefineReward("Item", function(player: Player, value: any)
		local id = tostring(value)
		if not RandomItemPolicy.IsAllowed(player) then
			local medals = QuestConfig.NoRandomMedals[id] or 0
			return medals <= 0 or Loader.InventoryService:AddMedals(player, medals, "Quest")
		end
		return Loader.InventoryService:GrantOne(player, { kind = "Item", id = id, amount = 1 }, "Quest")
	end)
end

local function newBoard(id: BoardId, config: QuestConfig.Board, mode: QuestKit.Mode): Runtime
	local byId, positions, definitions = {}, {}, {}
	for position, quest in config.quests do
		byId[quest.id] = quest
		positions[quest.id] = position
		table.insert(definitions, {
			id = quest.id,
			kind = quest.kind,
			target = quest.target,
			filter = quest.filter,
			rewards = quest.rewards :: any,
		})
	end
	local runtime: Runtime
	local kit = QuestKit.new({
		name = id,
		mode = mode,
		quests = definitions,
		getState = function(player: Player)
			return boardTable(id, player)
		end,
		onChanged = function(player: Player)
			QuestService:SendState(player)
		end,
		onCompleted = function(player: Player, quest: QuestKit.Definition)
			local key = tostring(quest.id)
			local entry = runtime.byId[key]
			notify(player, `Quest complete: {if entry then entry.text else key}`, "success")
			GameEvents.QuestCompleted:Fire(player, runtime.positions[key] or 0)
		end,
		onClaimed = function(player: Player, quest: QuestKit.Definition)
			local raw = boardTable(id, player)
			if raw and type(raw.Weapons) == "table" then
				raw.Weapons[tostring(quest.id)] = nil
			end
			retryPending(runtime, player)
		end,
	})
	runtime = { id = id, config = config, kit = kit, byId = byId, positions = positions }
	bindKinds(runtime)
	return runtime
end

local function parse(data: any, needsQuest: boolean): (Runtime?, string?)
	if type(data) ~= "table" or type(data.board) ~= "string" then
		return nil, nil
	end
	local runtime = boards[data.board]
	if not runtime then
		return nil, nil
	end
	if not needsQuest then
		return runtime, nil
	end
	local questId = data.questId
	if type(questId) ~= "string" or #questId > MAX_ID_LENGTH or not runtime.byId[questId] then
		return nil, nil
	end
	return runtime, questId
end

local function allowAction(player: Player): boolean
	local now = os.clock()
	if now - (lastAction[player] or 0) < ACTION_GAP then
		return false
	end
	lastAction[player] = now
	return true
end

function QuestService:GetState(player: Player): State?
	if not PlayerProfile.IsLoaded(player) then
		return nil
	end
	local state: State = { boards = {} }
	for _, id in BOARD_ORDER do
		local runtime = boards[id]
		if not runtime then
			continue
		end
		local list = rows(runtime, player)
		state.boards[id] = {
			title = runtime.config.title,
			quests = list,
			resetsAt = if id == "Daily" then (today() + 1) * QuestConfig.DaySeconds else nil,
			resetCost = if id == "Daily" then QuestConfig.DailyResetCost else nil,
		}
	end
	return state
end

function QuestService:SendState(player: Player)
	local state = self:GetState(player)
	if state then
		QuestState:FireClient(player, state)
	end
end

function QuestService:Claim(player: Player, boardId: string, questId: string): boolean
	local runtime = boards[boardId]
	if not runtime then
		return false
	end
	local ok, reason = runtime.kit:Claim(player, questId)
	if not ok then
		log:Debug("%s claim %s/%s refused: %s", player.Name, boardId, questId, tostring(reason))
		self:SendState(player)
		return false
	end
	GameEvents.QuestClaimed:Fire(player, questId)
	return true
end

local function nextClaimable(runtime: Runtime, player: Player): string?
	for _, entry in rows(runtime, player) do
		if entry.complete and not entry.claimed and not entry.locked then
			return entry.id
		end
	end
	return nil
end

-- Every finished quest on every board. A Beginner chain unlocks its next quest only as one is claimed, so each board
-- is walked until nothing is left to claim.
function QuestService:ClaimAll(player: Player): number
	local claimed = 0
	for _, id in BOARD_ORDER do
		local runtime = boards[id]
		if not runtime then
			continue
		end
		for _ = 1, runtime.kit:Count() do
			local questId = nextClaimable(runtime, player)
			if not questId or not self:Claim(player, id, questId) then
				break
			end
			claimed += 1
		end
	end
	self:SendState(player)
	return claimed
end

-- Swaps one unfinished daily quest for one not on today's board. The Daily board sells fresh quests, never finished
-- ones: paying to complete a quest made the quest pointless.
function QuestService:RefreshDaily(player: Player, questId: string): boolean
	local runtime = boards.Daily
	local raw = runtime and boardTable("Daily", player)
	local view = runtime and findView(runtime, player, questId)
	if not runtime or not raw or not view or view.claimable then
		self:SendState(player)
		return false
	end
	local slot = table.find(raw.Picks, questId)
	local pool = {}
	for _, quest in runtime.config.quests do
		if not table.find(raw.Picks, quest.id) then
			table.insert(pool, quest.id)
		end
	end
	if not slot or #pool == 0 then
		self:SendState(player)
		return false
	end
	local cost = skipCost(runtime, runtime.byId[questId])
	if not medals:Spend(player, { Medals = cost }, "QuestRefresh") then
		notify(player, `You need {cost} Medals for a new quest.`, "error")
		self:SendState(player)
		return false
	end
	local fresh = pool[math.random(#pool)]
	raw.Picks[slot] = fresh
	raw.Claimed[questId] = true
	raw.Claimed[fresh] = nil
	raw.Progress[fresh] = nil
	if type(raw.Weapons) == "table" then
		raw.Weapons[questId] = nil
		raw.Weapons[fresh] = nil
	end
	runtime.kit:Refresh(player)
	log:Info("%s swapped daily quest %s for %s for %d medals", player.Name, questId, fresh, cost)
	self:SendState(player)
	return true
end

-- A whole fresh set of daily quests, any time; finished quests are claimed first so no reward is lost.
function QuestService:ResetDaily(player: Player, free: boolean?): boolean
	local runtime = boards.Daily
	local raw = runtime and boardTable("Daily", player)
	if not runtime or not raw then
		return false
	end
	-- Claimed before paying: a finished quest that can't be claimed blocks the reset rather than being rolled away.
	for _, entry in rows(runtime, player) do
		if entry.complete and not entry.claimed and not self:Claim(player, "Daily", entry.id) then
			log:Warn(
				"daily quest reset stopped: finished quest %s could not be claimed; player told",
				tostring(entry.id)
			)
			notify(player, "Claim your finished quests first.", "error")
			return false
		end
	end
	local cost = if free then 0 else QuestConfig.DailyResetCost
	if cost > 0 and not medals:Spend(player, { Medals = cost }, "QuestReset") then
		notify(player, `You need {cost} Medals for new daily quests.`, "error")
		self:SendState(player)
		return false
	end
	rollDaily(raw, today(), freshPicks(if type(raw.Picks) == "table" then raw.Picks else {}))
	runtime.kit:Refresh(player)
	log:Info("%s reset their daily quests for %d medals", player.Name, cost)
	self:SendState(player)
	return true
end

-- Admin and Studio tools: finish quests without claiming them, or start a board over.
function QuestService:AdminComplete(player: Player, boardId: string): boolean
	local runtime = boards[boardId]
	if not runtime or not PlayerProfile.IsLoaded(player) then
		return false
	end
	runtime.kit:Complete(player)
	self:SendState(player)
	return true
end

function QuestService:AdminReset(player: Player, boardId: string): boolean
	local runtime = boards[boardId]
	if not runtime or not PlayerProfile.IsLoaded(player) then
		return false
	end
	if boardId == "Daily" then
		return self:ResetDaily(player, true)
	end
	runtime.kit:Reset(player)
	self:SendState(player)
	return true
end

-- Admin and Studio tools only (`free`): quests are never sold finished, a daily one is swapped instead (RefreshDaily).
function QuestService:CompleteAll(player: Player, boardId: string, free: boolean?): boolean
	local runtime = boards[boardId]
	if not free or not runtime or not PlayerProfile.IsLoaded(player) then
		return false
	end
	if not hasUnclaimed(rows(runtime, player)) then
		self:SendState(player)
		return false
	end
	local kit = runtime.kit
	for _ = 1, kit:Count() + 1 do
		local views = kit:GetViews(player)
		if #views == 0 then
			break
		end
		for _, view in views do
			kit:Complete(player, view.quest.id)
			kit:Claim(player, view.quest.id)
		end
	end
	log:Info("%s completed every %s quest (admin)", player.Name, boardId)
	self:SendState(player)
	return true
end

function QuestService:Init()
	medals = WalletKit.new({
		name = "QuestMedals",
		onChanged = function(player: Player, currency: string, delta: number, reason: string)
			if delta < 0 then
				Loader.AnalyticsService:LogCurrencySink(player, -delta, reason, currency)
			end
		end,
		currencies = {
			Medals = {
				get = medalBalance,
				add = function(player: Player, amount: number, source: string)
					return Loader.InventoryService:AddMedals(player, amount, source)
				end,
				remove = function(player: Player, amount: number)
					local balance = medalBalance(player)
					if balance == nil or balance < amount then
						return false
					end
					return Loader.DataManager:AdjustValue(player, "Medals", -amount) ~= nil
				end,
			},
		},
	})
	boards.Daily = newBoard("Daily", QuestConfig.Daily, "Set")
	boards.Beginner = newBoard("Beginner", QuestConfig.Beginner, "Chain")
end

function QuestService:Start()
	for id, runtime in boards do
		for _, problem in runtime.kit:Validate() do
			log:Error("QuestConfig.%s is invalid: %s", id, tostring(problem))
		end
	end

	GameEvents.ShotFired:Connect(function(player: Player, weaponId: string)
		if type(weaponId) == "string" then
			noteWeapon(player, weaponId)
		end
	end)
	GameEvents.RoundEnded:Connect(function(matchId: number, outcome: GameEvents.RoundOutcome, winner: Player?)
		teamMatchPending = nil
		if outcome == "Abandoned" then
			return
		end
		if GameModes.IsTeams(Loader.RoundService:GetMode(matchId)) then
			teamMatchPending = matchId
			return
		end
		local botPractice = isBotPractice(matchId)
		settleMatch(matchId, function(player)
			return player == winner
				or (outcome == "Won" and botPractice and Loader.RoundService:WinnerUserId(matchId) == player.UserId)
		end)
	end)
	GameEvents.TeamRoundEnded:Connect(function(matchId: number, winnerTeam: number?)
		if teamMatchPending ~= matchId then
			return
		end
		teamMatchPending = nil
		-- RoundService names no winner for these, but the winning side still arrives here.
		local unscored = UNSCORED_PRACTICE[Loader.RoundService:PracticeKind(matchId) or ""]
		settleMatch(matchId, function(player)
			local scored = not unscored or Loader.RoundService:EarnedWin(matchId, player)
			return scored and winnerTeam ~= nil and Loader.RoundService:GetTeam(player) == winnerTeam
		end)
	end)

	PacketGuard.connect(RequestQuests, "RequestQuests", 1, function(player)
		self:SendState(player)
	end)
	ClaimQuest.OnServerEvent:Connect(function(player: Player, data: any)
		local runtime, questId = parse(data, true)
		if runtime and questId and allowAction(player) then
			self:Claim(player, runtime.id, questId)
		end
	end)
	ClaimAllQuests.OnServerEvent:Connect(function(player: Player)
		if allowAction(player) then
			self:ClaimAll(player)
		end
	end)
	-- The row's paid button swaps a daily quest for another; no board sells a quest finished.
	SkipQuest.OnServerEvent:Connect(function(player: Player, data: any)
		local runtime, questId = parse(data, true)
		if runtime and runtime.id == "Daily" and questId and allowAction(player) then
			self:RefreshDaily(player, questId)
		end
	end)
	ResetDailyQuests.OnServerEvent:Connect(function(player: Player)
		if allowAction(player) then
			self:ResetDaily(player)
		end
	end)

	PlayerProfile.OnLoaded(function(player)
		for _, runtime in boards do
			retryPending(runtime, player)
			runtime.kit:Refresh(player)
		end
		self:SendState(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastAction[player] = nil
	end)

	lastDay = today()
	task.spawn(function()
		while true do
			task.wait(DAY_CHECK_SECONDS)
			local day = today()
			if day ~= lastDay then
				lastDay = day
				for _, player in Players:GetPlayers() do
					self:SendState(player)
				end
			end
		end
	end)
end

return QuestService
