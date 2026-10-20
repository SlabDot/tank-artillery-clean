--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

-- Polled rather than written per change: leaderstats replicate to every client, so a tick
-- coalesces bursts into at most one broadcast.
local TICK_INTERVAL = 1

local LeaderstatsService = {}

local log = Log.new("LeaderstatsService")
local stats: {
	[Player]: { folder: Folder, time: StringValue, currency: IntValue, wins: IntValue, streak: IntValue },
} = {}

local function dataReady(player: Player): boolean
	return player ~= nil and player.Parent ~= nil and player:GetAttribute("DataLoaded") == true
end

-- Matches LeaderboardService's "time" format so the player list and the physical Playtime
-- board read the same way.
local function formatTime(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local h = math.floor(seconds / 3600)
	local m = math.floor(seconds / 60) % 60
	if h > 0 then
		return ("%dh %dm"):format(h, m)
	end
	return ("%dm"):format(m)
end

function LeaderstatsService:_push(player: Player)
	local entry = stats[player]
	if not entry or not dataReady(player) then return end

	local DataManager = Loader.DataManager
	if not DataManager then return end
	local profile = DataManager:GetProfile(player)
	if not profile or not profile.Data then return end
	local data = profile.Data

	entry.currency.Value = math.max(0, math.floor(tonumber(data.Medals) or 0))
	local wins = if type(data.Stats) == "table" then tonumber(data.Stats.Wins) else nil
	entry.wins.Value = math.max(0, math.floor(wins or 0))
	entry.streak.Value = math.max(0, math.floor(tonumber(data.WinStreak) or 0))

	-- profile.Playtime is only banked on release, so the current session is added on top.
	local lifetime = math.max(0, tonumber(data.Playtime) or 0)
	local joined = tonumber(data.LastTimeJoined) or 0
	if joined > 0 then
		lifetime += math.max(0, os.time() - joined)
	end
	entry.time.Value = formatTime(lifetime)
end

-- Reuses an existing leaderstats folder (place-file leftovers, a hot reload) instead of
-- stacking duplicate stat columns.
local function ensureChild(parent: Instance, name: string, className: string): any
	local existing = parent:FindFirstChild(name)
	if existing and existing.ClassName == className then
		return existing
	end
	if existing then existing:Destroy() end
	local instance = Instance.new(className)
	instance.Name = name
	instance.Parent = parent
	return instance
end

function LeaderstatsService:_build(player: Player)
	if stats[player] then return end

	local folder = ensureChild(player, "leaderstats", "Folder") :: Folder

	-- Creation order is the column order in the player list, which sorts by the first column.
	local wins = ensureChild(folder, "🏆 Wins", "IntValue") :: IntValue
	local streak = ensureChild(folder, "🔥 Streak", "IntValue") :: IntValue
	local currency = ensureChild(folder, "Medals", "IntValue") :: IntValue
	local time = ensureChild(folder, "Time", "StringValue") :: StringValue

	stats[player] = {
		folder = folder,
		time = time,
		currency = currency,
		wins = wins,
		streak = streak,
	}
	self:_push(player)
end

-- Wait for the profile before building, so the stats never flash 0/0m for a beat.
function LeaderstatsService:_onPlayerAdded(player: Player)
	if not dataReady(player) then
		player:GetAttributeChangedSignal("DataLoaded"):Wait()
		if not dataReady(player) then return end
	end
	self:_build(player)
end

function LeaderstatsService:Refresh(player: Player)
	self:_push(player)
end

function LeaderstatsService:Init() end

function LeaderstatsService:Start()
	Players.PlayerAdded:Connect(function(player)
		task.spawn(function()
			self:_onPlayerAdded(player)
		end)
	end)
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:_onPlayerAdded(player)
		end)
	end

	Players.PlayerRemoving:Connect(function(player)
		stats[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_INTERVAL)
			for player in pairs(stats) do
				if player.Parent == nil then
					stats[player] = nil
				else
					local ok, err = pcall(function()
						self:_push(player)
					end)
					if not ok then log:Error("updating leaderstats threw: %s; retrying next tick", tostring(err)) end
				end
			end
		end
	end)
end

return LeaderstatsService
