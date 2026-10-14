--!strict
-- XP tracks: each track saves its total XP, and the level is derived from a per-level cost curve.
local DEFAULT_CHANGED_DELAY = 0.2

export type TrackProgress = {
	xp: number,
	level: number,
	levelXp: number,
	nextXp: number?,
}

export type Options = {
	name: string,
	tracks: { string },
	maxLevel: number,
	-- XP needed to go from `level` to `level + 1`.
	xpForLevel: (level: number) -> number,
	-- The saved { [track] = totalXp } table for this player (mutated in place), or nil while data isn't loaded.
	getState: (player: Player) -> any,
	changedDelay: number?,
	onChanged: ((player: Player) -> ())?,
	onXP: ((player: Player, track: string, amount: number) -> ())?,
	onLevelUp: ((player: Player, track: string, level: number, previous: number) -> ())?,
}

type TracksData = {
	name: string,
	_options: Options,
	_valid: { [string]: boolean },
	_scheduled: { [Player]: boolean },
}

local TracksClass = {}
TracksClass.__index = TracksClass

export type Tracks = typeof(setmetatable({} :: TracksData, TracksClass))

local Tracks = {}

local function isAmount(value: any): boolean
	return type(value) == "number" and value == value and value > 0 and value < math.huge
end

function Tracks.new(options: Options): Tracks
	local valid = {}
	for _, track in ipairs(options.tracks) do
		valid[track] = true
	end
	return setmetatable({
		name = options.name,
		_options = options,
		_valid = valid,
		_scheduled = {},
	} :: TracksData, TracksClass)
end

-- Returns the level for a total XP, the XP earned inside that level, and the cost of the next level (nil at max).
function TracksClass.LevelFor(self: Tracks, xp: number): (number, number, number?)
	local maxLevel = self._options.maxLevel
	local level = 1
	local remaining = math.max(0, xp)
	while level < maxLevel do
		local cost = self._options.xpForLevel(level)
		if cost > remaining then
			break
		end
		remaining -= math.max(cost, 0)
		level += 1
	end
	local nextXp = if level < maxLevel then self._options.xpForLevel(level) else nil
	return level, remaining, nextXp
end

function TracksClass._state(self: Tracks, player: Player): { [string]: number }?
	local state = self._options.getState(player)
	if type(state) ~= "table" then
		return nil
	end
	for track in pairs(self._valid) do
		local xp = state[track]
		if type(xp) ~= "number" or xp ~= xp or xp < 0 or xp == math.huge then
			state[track] = 0
		end
	end
	return state
end

function TracksClass._changed(self: Tracks, player: Player)
	local onChanged = self._options.onChanged
	if not onChanged or self._scheduled[player] then
		return
	end
	self._scheduled[player] = true
	task.delay(self._options.changedDelay or DEFAULT_CHANGED_DELAY, function()
		self._scheduled[player] = nil
		if player.Parent then
			onChanged(player)
		end
	end)
end

function TracksClass.AddXP(self: Tracks, player: Player, track: string, amount: number): boolean
	if not self._valid[track] or not isAmount(amount) then
		return false
	end
	local state = self:_state(player)
	if not state then
		return false
	end
	local previous = self:LevelFor(state[track])
	state[track] += amount
	local level = self:LevelFor(state[track])

	local onXP = self._options.onXP
	if onXP then
		task.spawn(onXP, player, track, amount)
	end
	local onLevelUp = self._options.onLevelUp
	if onLevelUp and level > previous then
		task.spawn(onLevelUp, player, track, level, previous)
	end
	self:_changed(player)
	return true
end

function TracksClass.SetXP(self: Tracks, player: Player, track: string, xp: number): boolean
	if not self._valid[track] or type(xp) ~= "number" or xp ~= xp or xp < 0 or xp == math.huge then
		return false
	end
	local state = self:_state(player)
	if not state then
		return false
	end
	state[track] = xp
	self:_changed(player)
	return true
end

function TracksClass.GetXP(self: Tracks, player: Player, track: string): number
	local state = self:_state(player)
	return if state and self._valid[track] then state[track] else 0
end

function TracksClass.GetLevel(self: Tracks, player: Player, track: string): number
	return (self:LevelFor(self:GetXP(player, track)))
end

function TracksClass.GetProgress(self: Tracks, player: Player, track: string): TrackProgress
	local xp = self:GetXP(player, track)
	local level, levelXp, nextXp = self:LevelFor(xp)
	return { xp = xp, level = level, levelXp = levelXp, nextXp = nextXp }
end

function TracksClass.GetAll(self: Tracks, player: Player): { [string]: TrackProgress }
	local all = {}
	for track in pairs(self._valid) do
		all[track] = self:GetProgress(player, track)
	end
	return all
end

function TracksClass.GetLevels(self: Tracks, player: Player): { [string]: number }
	local levels = {}
	for track in pairs(self._valid) do
		levels[track] = self:GetLevel(player, track)
	end
	return levels
end

return Tracks
