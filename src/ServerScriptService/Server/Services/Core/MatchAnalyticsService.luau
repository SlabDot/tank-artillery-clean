--!strict
-- Custom analytics events for match health: how many matches carry bots, how often players abandon a match, and how
-- long they wait in the queue and why they leave it. Each event's fields are bucketed (the dashboard caps custom
-- field combinations), and its value is the number to average (bots in the match, seconds waited, turns played).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local GameModes = require(ReplicatedStorage.Shared.Util.Match.GameModes)

local CF1 = Enum.AnalyticsCustomFieldKeys.CustomField01.Name
local CF2 = Enum.AnalyticsCustomFieldKeys.CustomField02.Name
local CF3 = Enum.AnalyticsCustomFieldKeys.CustomField03.Name
local WAIT_BUCKETS = { 10, 30, 60, 120 }

local MatchAnalyticsService = {}

-- Bots in each running match, counted when it starts.
local botsIn: { [number]: number } = {}

-- The kind of round, as the dashboard splits it: a full real match, a real one with bots in empty seats, or practice.
local function matchKind(matchId: number): string
	local practice = Loader.RoundService:PracticeKind(matchId)
	if practice then
		return `Practice:{practice}`
	end
	return if (botsIn[matchId] or 0) > 0 then "BotFilled" else "AllPlayers"
end

local function waitBucket(seconds: number): string
	for _, limit in WAIT_BUCKETS do
		if seconds < limit then
			return `<{limit}s`
		end
	end
	return `{WAIT_BUCKETS[#WAIT_BUCKETS]}s+`
end

local function log(player: Player, eventName: string, value: number, fields: { [string]: string })
	Loader.AnalyticsService:LogCustom(player, eventName, value, fields)
end

-- One event per player who saw match `matchId` out; `resultFor` names their result.
local function logCompleted(matchId: number, resultFor: (Player) -> string)
	local RoundService = Loader.RoundService
	local mode = tostring(RoundService:GetMode(matchId))
	local kind = matchKind(matchId)
	local turns = Loader.TurnService:TurnNumber(matchId)
	for _, player in RoundService:GetPlayers(matchId) do
		if player.Parent and RoundService:GetStatus(player) ~= "Left" then
			log(player, "MatchCompleted", turns, { [CF1] = mode, [CF2] = kind, [CF3] = resultFor(player) })
		end
	end
end

function MatchAnalyticsService:Init() end

function MatchAnalyticsService:Start()
	GameEvents.RoundStarted:Connect(function(matchId: number, players: { Player })
		local bots = math.max(0, #Loader.ArenaService:Tanks(matchId) - #players)
		botsIn[matchId] = bots
		local mode = tostring(Loader.RoundService:GetMode(matchId))
		local kind = matchKind(matchId)
		for _, player in players do
			log(player, "MatchStarted", bots, { [CF1] = mode, [CF2] = kind, [CF3] = `bots:{bots}` })
		end
	end)

	GameEvents.PlayerLeftRound:Connect(function(player: Player, reason: string)
		local match = Loader.RoundService:MatchOf(player)
		if not match then
			return
		end
		log(player, "MatchAbandoned", Loader.TurnService:TurnNumber(match.id), {
			[CF1] = tostring(match.mode),
			[CF2] = matchKind(match.id),
			[CF3] = reason,
		})
	end)

	-- Team rounds are scored on TeamRoundEnded, which names the winning side; RoundEnded names one player.
	GameEvents.RoundEnded:Connect(function(matchId: number, outcome: GameEvents.RoundOutcome, winner: Player?)
		if GameModes.IsTeams(Loader.RoundService:GetMode(matchId)) then
			return
		end
		logCompleted(matchId, function(player: Player): string
			return if outcome ~= "Won" then outcome elseif winner == player then "Won" else "Lost"
		end)
	end)
	GameEvents.TeamRoundEnded:Connect(function(matchId: number, winnerTeam: number?)
		logCompleted(matchId, function(player: Player): string
			if winnerTeam == nil then
				return "Draw"
			end
			return if Loader.RoundService:GetTeam(player) == winnerTeam then "Won" else "Lost"
		end)
	end)
	GameEvents.MatchClosed:Connect(function(matchId: number)
		botsIn[matchId] = nil
	end)

	GameEvents.QueueJoined:Connect(function(player: Player)
		log(player, "QueueJoined", 1, {})
	end)

	GameEvents.QueueLeft:Connect(function(player: Player, reason: string, seconds: number)
		log(player, "QueueLeft", math.floor(seconds + 0.5), { [CF1] = reason, [CF2] = waitBucket(seconds) })
	end)
end

return MatchAnalyticsService
