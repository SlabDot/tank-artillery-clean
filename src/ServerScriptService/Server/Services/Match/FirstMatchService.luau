--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PlayerProfile = require(ServerScriptService.Modules.PlayerProfile)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local FirstMatchConfig = require(ReplicatedStorage.Shared.Config.FirstMatchConfig)
local Funnel = require(ReplicatedStorage.Shared.Config.OnboardingFunnel)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local ServerRole = require(ReplicatedStorage.Shared.Util.ServerRole)

local StarterClaimed = Packet("StarterClaimed")
local TutorialStep = Packet("TutorialStep")

local CLAIM_POLL_SECONDS = 0.25
local HINT_STEPS: { [string]: number } = {
	Drive = Funnel.HintDrive,
	Aim = Funnel.HintAim,
	Weapon = Funnel.HintWeapon,
}

local FirstMatchService = {}

local log = Log.new("FirstMatchService")
local fellBack: { [Player]: boolean } = {}
local claimed: { [Player]: boolean } = {}

local function isNew(player: Player): boolean
	return FirstMatchConfig.Enabled and Loader.DataManager:GetValue(player, "Stats.MatchesPlayed") == 0
end

local function inFirstMatch(player: Player): boolean
	local match = Loader.RoundService:MatchOf(player)
	return match ~= nil and match.practice == "First"
end

-- Only players who began the funnel as new players are logged: a veteran's first shot would otherwise fill in
-- every step before it.
local function funnel(player: Player, step: number)
	local Analytics = Loader.AnalyticsService
	if step == Funnel.Started or Analytics:GetOnboardingStep(player) >= Funnel.Started then
		Analytics:LogOnboardingStep(player, step)
	end
end

local function cameBackWithRequest(player: Player): boolean
	local data: any = player:GetJoinData().TeleportData
	return type(data) == "table" and type(data.again) == "table"
end

-- True when `player`'s starter rolls play in the first match rather than as soon as their profile loads.
function FirstMatchService:OwnsStarterRolls(player: Player): boolean
	if ServerRole.IsMatchServer() then
		return Loader.MatchServerService:Kind() == "First"
	end
	return isNew(player) and not fellBack[player]
end

-- Sends `player` into their first match; the rolls play in the lobby instead if they never get there.
function FirstMatchService:Send(player: Player)
	if not Loader.MatchmakingService:StartFirstMatch(player) then
		self:_fallBack(player)
		return
	end
	if ServerRole.IsMatchServer() or not ServerRole.CanTeleport() then
		return
	end
	task.delay(FirstMatchConfig.TeleportGiveUpSeconds, function()
		if player.Parent then
			self:_fallBack(player)
		end
	end)
end

function FirstMatchService:_fallBack(player: Player)
	if fellBack[player] or not player.Parent then
		return
	end
	fellBack[player] = true
	log:Warn("%s's first match did not start; showing the starter rolls in the lobby", player.Name)
	Loader.CrateService:ShowStarterRolls(player)
end

-- Opens the starter rolls for every player in the first match who has not had them, and waits until each has
-- claimed theirs (or left, or the wait ran out).
function FirstMatchService:AwaitRolls(matchId: number)
	local waiting: { Player } = {}
	for _, player in Loader.RoundService:GetPlayers(matchId) do
		claimed[player] = nil
		if Loader.CrateService:ShowStarterRolls(player, FirstMatchConfig.RollsDelaySeconds) then
			table.insert(waiting, player)
			funnel(player, Funnel.RollsShown)
		end
	end
	local giveUp = os.clock() + FirstMatchConfig.ClaimWaitSeconds
	while os.clock() < giveUp do
		local pending = false
		for _, player in waiting do
			if player.Parent and not claimed[player] then
				pending = true
			end
		end
		if not pending then
			return
		end
		task.wait(CLAIM_POLL_SECONDS)
	end
end

local function onProfileLoaded(player: Player)
	if ServerRole.IsMatchServer() then
		return
	end
	if not isNew(player) then
		local Analytics = Loader.AnalyticsService
		if Analytics:GetOnboardingStep(player) < Funnel.Started then
			-- Played before the funnel existed: past it, without logging steps they never took.
			Analytics:MarkOnboardingStep(player, Funnel.Final)
		end
		funnel(player, Funnel.LobbyShown)
		return
	end
	funnel(player, Funnel.Started)
	if not cameBackWithRequest(player) then
		FirstMatchService:Send(player)
	end
end

local function onRoundEnded(matchId: number, _outcome: GameEvents.RoundOutcome, winner: Player?)
	if Loader.RoundService:PracticeKind(matchId) ~= "First" then
		return
	end
	for _, player in Loader.RoundService:GetPlayers(matchId) do
		if player.Parent then
			funnel(player, Funnel.MatchFinished)
			Loader.AnalyticsService:LogCustom(player, "FirstMatchWon", if winner == player then 1 else 0)
		end
	end
end

function FirstMatchService:Init() end

function FirstMatchService:Start()
	StarterClaimed.OnServerEvent:Connect(function(player: Player)
		claimed[player] = true
		if inFirstMatch(player) then
			funnel(player, Funnel.RollsClaimed)
		end
	end)
	TutorialStep.OnServerEvent:Connect(function(player: Player, data: any)
		local step = if type(data) == "table" then HINT_STEPS[data.step] else nil
		if step and inFirstMatch(player) then
			funnel(player, step)
		end
	end)
	GameEvents.RoundStarted:Connect(function(matchId: number, players: { Player })
		if Loader.RoundService:PracticeKind(matchId) ~= "First" then
			return
		end
		for _, player in players do
			funnel(player, Funnel.MatchStarted)
		end
	end)
	GameEvents.ShotFired:Connect(function(player: Player)
		funnel(player, Funnel.FirstShot)
	end)
	GameEvents.RoundEnded:Connect(onRoundEnded)
	GameEvents.QueueJoined:Connect(function(player: Player)
		if not isNew(player) then
			funnel(player, Funnel.QueueEntered)
		end
	end)
	PlayerProfile.OnLoaded(onProfileLoaded)
	Players.PlayerRemoving:Connect(function(player)
		fellBack[player] = nil
		claimed[player] = nil
	end)
end

return FirstMatchService
