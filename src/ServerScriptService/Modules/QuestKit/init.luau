--!strict
-- Game-agnostic quest boards: an ordered chain or a parallel set, progressed by counted events or read values.
local Players = game:GetService("Players")

local Types = require("@game/ServerScriptService/Modules/QuestKit/Types")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local DEFAULT_CHANGED_DELAY = 0.2

export type QuestId = Types.QuestId
export type Mode = Types.Mode
export type Filter = Types.Filter
export type Facts = Types.Facts
export type Definition = Types.Definition
export type KindSpec = Types.KindSpec
export type RewardHandler = Types.RewardHandler
export type PendingReward = Types.PendingReward
export type State = Types.State
export type QuestView = Types.QuestView
export type Options = Types.Options

type Entry = Types.Entry
type BoardData = Types.BoardData

local BoardClass = {}
BoardClass.__index = BoardClass

export type Board = typeof(setmetatable({} :: BoardData, BoardClass))

local QuestKit = {}

local log = Log.new("QuestKit")

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = deepCopy(v)
	end
	return out
end

function QuestKit.Matches(filter: Filter?, facts: Facts?): boolean
	if not filter then
		return true
	end
	for key, expected in pairs(filter) do
		local actual = facts and facts[key]
		if type(expected) == "table" then
			if actual == nil or not table.find(expected, actual) then
				return false
			end
		elseif actual ~= expected then
			return false
		end
	end
	return true
end

function QuestKit.new(options: Options): Board
	local self = setmetatable({
		name = options.name,
		mode = options.mode or "Chain",
		_options = options,
		_quests = options.quests,
		_byKey = {},
		_kinds = {},
		_bound = {},
		_rewards = {},
		_connections = {},
		_scheduled = {},
		_claiming = {},
		_retrying = {},
	} :: BoardData, BoardClass)

	for position, quest in ipairs(options.quests) do
		local key = tostring(quest.id)
		if not self._byKey[key] then
			self._byKey[key] = { quest = quest, position = position }
		end
	end

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._scheduled[player] = nil
			self._claiming[player] = nil
			self._retrying[player] = nil
		end)
	)

	return self
end

function BoardClass.DefineKind(self: Board, kind: string, spec: KindSpec?)
	self._kinds[kind] = spec or {}
end

function BoardClass.DefineReward(self: Board, reward: string, handler: RewardHandler)
	self._rewards[reward] = handler
end

-- Count kind: `map` turns the signal's arguments into (player, amount, facts); return nil to ignore the event.
function BoardClass.Track(self: Board, signal: any, kind: string, map: (...any) -> (Player?, number?, Facts?))
	self._bound[kind] = true
	table.insert(
		self._connections,
		signal:Connect(function(...)
			local args = table.pack(...)
			local ok, err = pcall(function()
				local player, amount, facts = map(table.unpack(args, 1, args.n))
				if player then
					self:Record(player, kind, amount or 1, facts)
				end
			end)
			if not ok then
				log:Error("board %s: '%s' tracker threw: %s; the event is not counted", self.name, kind, tostring(err))
			end
		end)
	)
end

-- Value kind: re-read after the signal fires. Deferred so the emitting system finishes writing its state first.
function BoardClass.RefreshOn(self: Board, signal: any, kind: string, getPlayer: (...any) -> Player?)
	self._bound[kind] = true
	table.insert(
		self._connections,
		signal:Connect(function(...)
			local ok, player = pcall(getPlayer, ...)
			if not ok or typeof(player) ~= "Instance" then
				return
			end
			task.defer(function()
				if player.Parent then
					self:Refresh(player, kind)
				end
			end)
		end)
	)
end

function BoardClass._state(self: Board, player: Player): State?
	local raw = self._options.getState(player)
	if type(raw) ~= "table" then
		return nil
	end
	if type(raw.Progress) ~= "table" then
		raw.Progress = {}
	end
	if type(raw.Claimed) ~= "table" then
		raw.Claimed = {}
	end
	if type(raw.Pending) ~= "table" then
		raw.Pending = {}
	end
	if self.mode == "Chain" then
		if type(raw.Index) ~= "number" then
			raw.Index = 1
		end
		-- Heals a save where the claim was recorded but the index never advanced.
		local quest = self._quests[raw.Index]
		while quest and raw.Claimed[tostring(quest.id)] do
			raw.Index += 1
			quest = self._quests[raw.Index]
		end
	end
	return raw :: State
end

function BoardClass._active(self: Board, state: State): { Entry }
	local active = {}
	if self.mode == "Chain" then
		local index = state.Index or 1
		local quest = self._quests[index]
		if quest and not state.Claimed[tostring(quest.id)] then
			table.insert(active, { quest = quest, position = index })
		end
		return active
	end
	for position, quest in ipairs(self._quests) do
		if not state.Claimed[tostring(quest.id)] then
			table.insert(active, { quest = quest, position = position })
		end
	end
	return active
end

function BoardClass._changed(self: Board, player: Player)
	local onChanged = self._options.onChanged
	if not onChanged or self._scheduled[player] then
		return
	end
	self._scheduled[player] = true
	task.delay(self._options.changedDelay or DEFAULT_CHANGED_DELAY, function()
		self._scheduled[player] = nil
		if not player.Parent then
			return
		end
		local ok, err = pcall(function()
			onChanged(player)
		end)
		if not ok then
			log:Error("board %s: onChanged threw: %s; this change is not pushed", self.name, tostring(err))
		end
	end)
end

function BoardClass._setProgress(self: Board, player: Player, state: State, quest: Definition, value: number): boolean
	local key = tostring(quest.id)
	local old = state.Progress[key] or 0
	local new = math.clamp(value, 0, quest.target)
	if new == old then
		return false
	end
	state.Progress[key] = new
	if new >= quest.target and old < quest.target then
		local onCompleted = self._options.onCompleted
		if onCompleted then
			task.spawn(onCompleted, player, quest)
		end
		if self._options.autoClaim then
			task.defer(function()
				if player.Parent then
					self:Claim(player, quest.id)
				end
			end)
		end
	end
	return true
end

function BoardClass.Record(self: Board, player: Player, kind: string, amount: number, facts: Facts?)
	if type(amount) ~= "number" or amount ~= amount or amount <= 0 then
		return
	end
	local spec = self._kinds[kind]
	if not spec or spec.read then
		return
	end
	local state = self:_state(player)
	if not state then
		return
	end
	local changed = false
	for _, entry in ipairs(self:_active(state)) do
		local quest = entry.quest
		if quest.kind == kind and QuestKit.Matches(quest.filter, facts) then
			local current = state.Progress[tostring(quest.id)] or 0
			changed = self:_setProgress(player, state, quest, current + amount) or changed
		end
	end
	if changed then
		self:_changed(player)
	end
end

function BoardClass.Refresh(self: Board, player: Player, kind: string?)
	local state = self:_state(player)
	if not state then
		return
	end
	local changed = false
	for _, entry in ipairs(self:_active(state)) do
		local quest = entry.quest
		local spec = self._kinds[quest.kind]
		local read = spec and spec.read
		if read and (kind == nil or quest.kind == kind) then
			local ok, value = pcall(read, player, quest.filter, quest)
			if ok and type(value) == "number" and value == value then
				changed = self:_setProgress(player, state, quest, value) or changed
			elseif not ok then
				log:Error(
					"board %s: '%s' read threw: %s; progress left unchanged",
					self.name,
					quest.kind,
					tostring(value)
				)
			end
		end
	end
	if changed then
		self:_changed(player)
	end
end

function BoardClass._tryGrant(self: Board, player: Player, reward: string, value: any, quest: Definition?, quiet: boolean?): boolean
	local handler = self._rewards[reward]
	if not handler then
		if not quiet then
			log:Error("board %s: no handler for reward '%s'; not granted", self.name, reward)
		end
		return false
	end
	local ok, result = pcall(handler, player, value, quest)
	if not ok then
		if not quiet then
			log:Error("board %s: '%s' reward handler threw: %s; not granted", self.name, reward, tostring(result))
		end
		return false
	end
	return result ~= false
end

function BoardClass.Claim(self: Board, player: Player, id: QuestId): (boolean, string?)
	local state = self:_state(player)
	if not state then
		return false, "NotLoaded"
	end
	local key = tostring(id)
	local entry = self._byKey[key]
	if not entry then
		return false, "UnknownQuest"
	end
	local quest = entry.quest
	if state.Claimed[key] then
		return false, "AlreadyClaimed"
	end
	if self.mode == "Chain" and entry.position ~= state.Index then
		return false, "NotActive"
	end
	if (state.Progress[key] or 0) < quest.target then
		return false, "NotComplete"
	end
	if self._claiming[player] then
		return false, "Busy"
	end

	-- Rewards go out before the next quest activates, so reward cash can't count toward an Earn quest after it.
	self._claiming[player] = true
	for reward, value in pairs(quest.rewards or {}) do
		if not self:_tryGrant(player, reward, value, quest) then
			log:Warn("board %s: '%s' reward for quest %s not granted; kept pending for a retry", self.name, reward, key)
			table.insert(state.Pending, { quest = key, reward = reward, value = deepCopy(value) })
		end
	end
	state.Claimed[key] = true
	state.Progress[key] = nil
	if self.mode == "Chain" then
		state.Index = entry.position + 1
	end
	self._claiming[player] = nil

	local onClaimed = self._options.onClaimed
	if onClaimed then
		task.spawn(onClaimed, player, quest)
	end
	self:Refresh(player)
	self:_changed(player)
	return true
end

-- Retries rewards that couldn't be granted at claim time. Returns how many are still pending.
function BoardClass.RetryPending(self: Board, player: Player): number
	local state = self:_state(player)
	if not state then
		return 0
	end
	-- A handler can yield (a policy lookup): a second retry meanwhile would pay the same entries again, and rewriting
	-- the list afterwards would drop rewards a claim added during the wait.
	if self._retrying[player] then
		return #state.Pending
	end
	self._retrying[player] = true
	for _, pending in ipairs(table.clone(state.Pending)) do
		local settled = true
		if type(pending) == "table" and type(pending.reward) == "string" then
			local entry = self._byKey[tostring(pending.quest)]
			local quest = if entry then entry.quest else nil
			settled = self:_tryGrant(player, pending.reward, pending.value, quest, true)
		end
		local index = if settled then table.find(state.Pending, pending) else nil
		if index then
			table.remove(state.Pending, index)
		end
	end
	self._retrying[player] = nil
	return #state.Pending
end

function BoardClass.Complete(self: Board, player: Player, id: QuestId?): boolean
	local state = self:_state(player)
	if not state then
		return false
	end
	local changed = false
	for _, entry in ipairs(self:_active(state)) do
		if id == nil or tostring(entry.quest.id) == tostring(id) then
			changed = self:_setProgress(player, state, entry.quest, entry.quest.target) or changed
		end
	end
	if changed then
		self:_changed(player)
	end
	return changed
end

function BoardClass.SetIndex(self: Board, player: Player, index: number): boolean
	local state = self:_state(player)
	if not state or self.mode ~= "Chain" then
		return false
	end
	local clamped = math.clamp(math.floor(index), 1, #self._quests + 1)
	state.Index = clamped
	state.Progress = {}
	state.Claimed = {}
	for position = 1, clamped - 1 do
		state.Claimed[tostring(self._quests[position].id)] = true
	end
	self:Refresh(player)
	self:_changed(player)
	return true
end

function BoardClass.Reset(self: Board, player: Player)
	local state = self:_state(player)
	if not state then
		return
	end
	-- Pending stays: those rewards were already earned.
	state.Progress = {}
	state.Claimed = {}
	if self.mode == "Chain" then
		state.Index = 1
	end
	self:Refresh(player)
	self:_changed(player)
end

function BoardClass.GetViews(self: Board, player: Player): { QuestView }
	local views = {}
	local state = self:_state(player)
	if not state then
		return views
	end
	for _, entry in ipairs(self:_active(state)) do
		local progress = state.Progress[tostring(entry.quest.id)] or 0
		table.insert(views, {
			quest = entry.quest,
			position = entry.position,
			progress = progress,
			claimable = progress >= entry.quest.target,
		})
	end
	return views
end

function BoardClass.IsComplete(self: Board, player: Player): boolean
	local state = self:_state(player)
	return state ~= nil and #self:_active(state) == 0
end

function BoardClass.GetQuest(self: Board, id: QuestId): Definition?
	local entry = self._byKey[tostring(id)]
	return entry and entry.quest
end

function BoardClass.Count(self: Board): number
	return #self._quests
end

-- Structural problems: duplicate ids, unknown or unbound kinds, bad targets, rewards with no handler.
-- `check` adds game-specific problems (e.g. catalog ids) through `report`.
function BoardClass.Validate(self: Board, check: ((quest: Definition, report: (string) -> ()) -> ())?): { string }
	local problems = {}
	local seen: { [string]: boolean } = {}
	for position, quest in ipairs(self._quests) do
		local label = ("quest %s (#%d)"):format(tostring(quest.id), position)
		local function report(message: string)
			table.insert(problems, label .. ": " .. message)
		end
		local key = tostring(quest.id)
		if seen[key] then
			report("duplicate id")
		end
		seen[key] = true
		local spec = self._kinds[quest.kind]
		if not spec then
			report(("unknown kind '%s'"):format(tostring(quest.kind)))
		elseif not self._bound[quest.kind] then
			report(("kind '%s' has no Track/RefreshOn binding"):format(quest.kind))
		end
		if type(quest.target) ~= "number" or quest.target <= 0 then
			report("target must be a positive number")
		end
		for reward in pairs(quest.rewards or {}) do
			if not self._rewards[reward] then
				report(("no handler for reward '%s'"):format(tostring(reward)))
			end
		end
		if check then
			check(quest, report)
		end
	end
	return problems
end

function BoardClass.Destroy(self: Board)
	for _, connection in ipairs(self._connections) do
		connection:Disconnect()
	end
	table.clear(self._connections)
end

return QuestKit
