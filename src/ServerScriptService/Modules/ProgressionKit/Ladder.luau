--!strict
-- Point ladders: points are summed from named sources and placed on ascending tier thresholds.
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

export type Options = {
	name: string,
	-- Ascending; tier 1 starts at thresholds[1].
	thresholds: { number },
	sources: { [string]: (player: Player) -> number },
	-- previous is nil on a player's first computation.
	onChanged: ((player: Player, points: number, index: number, previous: number?) -> ())?,
}

type Entry = { points: number, index: number }

type LadderData = {
	name: string,
	_options: Options,
	_cache: { [Player]: Entry },
	_pending: { [Player]: boolean },
}

local LadderClass = {}
LadderClass.__index = LadderClass

export type Ladder = typeof(setmetatable({} :: LadderData, LadderClass))

local Ladder = {}

local log = Log.new("ProgressionKit")

function Ladder.new(options: Options): Ladder
	return setmetatable({
		name = options.name,
		_options = options,
		_cache = {},
		_pending = {},
	} :: LadderData, LadderClass)
end

function LadderClass.IndexFor(self: Ladder, points: number): number
	local index = 1
	for i, threshold in ipairs(self._options.thresholds) do
		if points < threshold then
			break
		end
		index = i
	end
	return index
end

function LadderClass.ThresholdFor(self: Ladder, index: number): number?
	return self._options.thresholds[index]
end

function LadderClass.Recompute(self: Ladder, player: Player): (number, number)
	local total = 0
	for name, source in pairs(self._options.sources) do
		local ok, value = pcall(source, player)
		if ok and type(value) == "number" and value == value then
			total += value
		elseif not ok then
			log:Error("ladder %s: source '%s' threw: %s; counting it as 0 points", self.name, name, tostring(value))
		end
	end
	local index = self:IndexFor(total)
	local previous = self._cache[player]
	self._cache[player] = { points = total, index = index }

	local onChanged = self._options.onChanged
	if onChanged and (not previous or previous.points ~= total or previous.index ~= index) then
		task.spawn(onChanged, player, total, index, if previous then previous.index else nil)
	end
	return total, index
end

-- Coalesces bursts (several placements in one frame) into one recompute.
function LadderClass.RecomputeSoon(self: Ladder, player: Player)
	if self._pending[player] then
		return
	end
	self._pending[player] = true
	task.defer(function()
		self._pending[player] = nil
		if player.Parent then
			self:Recompute(player)
		end
	end)
end

function LadderClass.GetPoints(self: Ladder, player: Player): number
	local entry = self._cache[player]
	if entry then
		return entry.points
	end
	return (self:Recompute(player))
end

function LadderClass.GetIndex(self: Ladder, player: Player): number
	local entry = self._cache[player]
	if entry then
		return entry.index
	end
	local _, index = self:Recompute(player)
	return index
end

function LadderClass.Forget(self: Ladder, player: Player)
	self._cache[player] = nil
	self._pending[player] = nil
end

return Ladder
