--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Funnel = require("@game/ReplicatedStorage/Shared/Config/Core/OnboardingFunnel")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")

local StarterClaimed = Packet("StarterClaimed")
local TutorialStep = Packet("TutorialStep")
local AimHint = Packet("AimHint")

local CLAIM_POLL_SECONDS = 0.25
-- The client asks again only when its tank, the wind or the weapon changed; the key just matches answers to asks.
local AIM_HINT_GAP = 0.3
local AIM_HINT_KEY_MAX = 80
-- The lobby guide step (one of FirstMatchConfig.LobbyFlow) a player back from their first match is on.
local LOBBY_GUIDE_ATTRIBUTE = "LobbyGuide"
-- 1 in a player's first match against the Rookie Bot, 2 in the rematch the lobby guide sends them to.
local ROUND_ATTRIBUTE = "FirstMatchRound"
local REMATCH_GAP = 10
local REMATCH_TRIES = 3
local REMATCH_CHECK_SECONDS = 30
local HINT_STEPS: { [string]: number } = {
	Drive = Funnel.HintDrive,
	Aim = Funnel.HintAim,
}
-- The funnel step that finishes each guide step. Play finishes by joining a queue.
local GUIDE_STEPS: { [string]: number } = {
	Crate = Funnel.GuideCrate,
	Tanks = Funnel.GuideTanks,
	WeaponCrate = Funnel.GuideWeaponCrate,
	Weapons = Funnel.GuideWeapons,
	Complete = Funnel.TrainingComplete,
	BuyCrate = Funnel.GuideBuyCrate,
	Play = Funnel.QueueEntered,
	Invite = Funnel.InviteShown,
}
local GUIDE_CRATES: { [string]: string } = {
	Crate = FirstMatchConfig.LevelCrate,
}
-- The victory crate fills the player's Supply Drop, where the guide has them CLAIM it.
local GUIDE_DROPS: { [string]: string } = {
	WeaponCrate = FirstMatchConfig.VictoryCrate,
}

local FirstMatchService = {}

local log = Log.new("FirstMatchService")
local fellBack: { [Player]: boolean } = {}
local claimed: { [Player]: boolean } = {}
local guideAt: { [Player]: number } = {}
local lastRematch: { [Player]: number } = {}
local rematchFailures: { [Player]: number } = {}
-- Set while a reported guide step is being carried out, which can yield before the step moves on.
local finishing: { [Player]: boolean } = {}
-- Players who left the guide on READY? and came back: they go on to play on their own.
local pastPlay: { [Player]: boolean } = {}
-- The level whose road reward is the guide's level-up crate (RewardsConfig.LevelRewards[2]).
local GUIDE_LEVEL = 2
-- The step a client reports to skip the rest of the tutorial.
local SKIP_STEP = "Skip"
-- Guide changes held until their match closes, so no guide step (or its crate reveal) starts on the result screen.
local afterMatch: { [number]: { () -> () } } = {}

-- A skipped tutorial is over for good, even for a player who quit their first match before finishing it.
local function isNew(player: Player): boolean
	return FirstMatchConfig.Enabled
		and Loader.DataManager:GetValue(player, "Stats.MatchesPlayed") == 0
		and Loader.AnalyticsService:GetOnboardingStep(player) < Funnel.Final
end

-- Forcing the guide hands out its crates on every join, so it only ever works in Studio.
local function forced(): boolean
	return FirstMatchConfig.ForceLobbyGuide and RunService:IsStudio()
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

-- A player whose region bars paid random items is never sent to buy a crate (the shop hides them anyway), and the
-- invite waits for their first real match.
local function applies(player: Player, step: string): boolean
	if step == "BuyCrate" then
		-- One short of the crate (the quest Medals already spent) is never sent to a shop that turns them away.
		local crate = CrateConfig.Crates[FirstMatchConfig.BuyCrate]
		local price = if crate and crate.packs[1] then crate.packs[1].medals or 0 else 0
		return RandomItemPolicy.IsAllowed(player) and Loader.CurrencyService:Get(player, "Medals") >= price
	elseif step == "Invite" then
		local played = tonumber(Loader.DataManager:GetValue(player, "Stats.MatchesPlayed")) or 0
		return played >= FirstMatchConfig.InviteAfterMatches
	end
	return true
end

-- The first step at or after `from` that applies to them; past the end once there is none.
local function nextApplicable(player: Player, from: number): number
	local flow = FirstMatchConfig.LobbyFlow
	local index = from
	while flow[index] and not applies(player, flow[index]) do
		index += 1
	end
	return index
end

-- Where in the lobby guide a player's funnel progress puts them; past the end once they have finished it.
local function guideIndexFor(player: Player): number
	local reached = Loader.AnalyticsService:GetOnboardingStep(player)
	for index, step in FirstMatchConfig.LobbyFlow do
		if reached < GUIDE_STEPS[step] then
			return nextApplicable(player, index)
		end
	end
	return #FirstMatchConfig.LobbyFlow + 1
end

local function guideDue(player: Player): boolean
	if not FirstMatchConfig.LobbyGuideEnabled then
		return false
	end
	if forced() then
		return true
	end
	local played = tonumber(Loader.DataManager:GetValue(player, "Stats.MatchesPlayed")) or 0
	local reached = Loader.AnalyticsService:GetOnboardingStep(player)
	return played <= FirstMatchConfig.LobbyGuideMaxMatches and reached >= Funnel.MatchFinished
end

local function setGuideIndex(player: Player, index: number)
	guideAt[player] = index
	local step = FirstMatchConfig.LobbyFlow[index]
	-- The pack's clock otherwise waits for a lobby free of the guide, so it would never be on offer at Play.
	if step == "Play" then
		Loader.MonetizationService:StartStarterOffer(player)
	end
	player:SetAttribute(LOBBY_GUIDE_ATTRIBUTE, step)
end

-- Puts a player in the lobby on the guide step their progress has reached (forced: wherever this session got to).
local function refreshGuide(player: Player)
	if ServerRole.IsMatchServer() or not guideDue(player) then
		player:SetAttribute(LOBBY_GUIDE_ATTRIBUTE, nil)
		return
	end
	local index = nextApplicable(player, if forced() then guideAt[player] or 1 else guideIndexFor(player))
	local flow = FirstMatchConfig.LobbyFlow
	if flow[index] == "Play" and not forced() and (guideAt[player] == nil or pastPlay[player]) then
		pastPlay[player] = true
		index = nextApplicable(player, index + 1)
	end
	setGuideIndex(player, index)
end

-- Ends the tutorial for good: progress moves past the guide's last step, so no server shows it again.
-- Marked rather than logged: a logged step back-fills every one before it, which would count a skip as finishing.
local function skipGuide(player: Player)
	local Analytics = Loader.AnalyticsService
	Analytics:LogCustom(player, "TutorialSkipped", Analytics:GetOnboardingStep(player))
	Analytics:MarkOnboardingStep(player, Funnel.Final)
	guideAt[player] = #FirstMatchConfig.LobbyFlow + 1
	player:SetAttribute(LOBBY_GUIDE_ATTRIBUTE, nil)
end

local function advanceGuide(player: Player)
	local index = (guideAt[player] or 1) + 1
	if not forced() then
		index = math.max(index, guideIndexFor(player))
	end
	setGuideIndex(player, nextApplicable(player, index))
end

-- Fills the victory weapon's XP to its next upgrade, so the guide's upgrade step has one ready.
local function readyUpgrade(player: Player)
	local upgrades = Loader.WeaponUpgradeService
	local weaponId = FirstMatchConfig.CrateWeapon
	local needed = WeaponLevel.XpForNext(upgrades:Level(player, weaponId))
	local missing = if needed then needed - upgrades:Xp(player, weaponId) else 0
	if missing > 0 then
		upgrades:AddXp(player, weaponId, missing)
		upgrades:SendLevels(player)
	end
end

-- Opens the guide's crate for them (a forced test run is given one to open); true when it opened.
local function openGuideCrate(player: Player, itemId: string): boolean
	local inventory = Loader.InventoryService
	if inventory:ItemCount(player, itemId) == 0 and forced() then
		inventory:AddItem(player, itemId, 1)
	end
	if inventory:ItemCount(player, itemId) == 0 then
		return false
	end
	local ok, reason = Loader.CrateService:OpenItem(player, itemId, 1)
	if not ok then
		log:Warn("%s's guide crate %s did not open: %s", player.Name, itemId, tostring(reason))
	end
	return ok
end

-- A drop with no room (every prize already filled) gets the crate opened straight away.
local function fillDrop(player: Player, step: string)
	local itemId = GUIDE_DROPS[step]
	if Loader.SupplyDropService:GuidePrize(player, itemId) then
		return
	end
	if Loader.InventoryService:AddItem(player, itemId, 1) then
		Loader.CrateService:OpenItem(player, itemId, 1)
	else
		log:Error("could not give %s the guide's %s", player.Name, itemId)
	end
end

-- The first Beginner quests pay the Medals the Skin Crate step spends; what the player left unclaimed is claimed
-- for them.
local function claimBeginnerQuests(player: Player)
	local Quests = Loader.QuestService
	local state = Quests:GetState(player)
	local board = state and state.boards.Beginner
	for _, quest in (if board then board.quests else {}) do
		if quest.complete and not quest.claimed then
			Quests:Claim(player, "Beginner", quest.id)
		end
	end
end

local function rematch(player: Player)
	local now = os.clock()
	if now - (lastRematch[player] or -math.huge) < REMATCH_GAP or player:GetAttribute("InMatch") == true then
		return
	end
	lastRematch[player] = now
	local function failed()
		log:Warn("%s's rematch against the Rookie Bot did not start", player.Name)
		rematchFailures[player] = (rematchFailures[player] or 0) + 1
		-- Rather than a TRY IT OUT! that never works: the guide carries on without the rematch.
		if rematchFailures[player] >= REMATCH_TRIES then
			advanceGuide(player)
		end
	end
	if not Loader.MatchmakingService:StartFirstMatch(player) then
		failed()
		return
	end
	-- A live lobby only starts the server reservation and teleport here; if the player is still in this lobby and
	-- out of any match a while later, it did not work.
	task.delay(REMATCH_CHECK_SECONDS, function()
		local stillWaiting = player.Parent ~= nil
			and lastRematch[player] == now
			and player:GetAttribute("InMatch") ~= true
			and player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) == "Rematch"
		if stillWaiting then
			failed()
		end
	end)
end

local function finishGuideStep(player: Player, step: string)
	if step == "Rematch" then
		rematch(player)
		return
	end
	local reached = Loader.AnalyticsService:GetOnboardingStep(player)
	-- The step is logged once the crate is opened (GameEvents.CrateOpened); until then a re-report finds it already
	-- waiting in the drop (GuidePrize). Its weapon's upgrade is readied with it, for the WEAPONS step after the claim.
	if step == "WeaponCrate" and (reached < Funnel.GuideWeaponCrate or forced()) then
		fillDrop(player, step)
		readyUpgrade(player)
	elseif step == "Complete" then
		claimBeginnerQuests(player)
	end
	-- The level-up crate is the level road's reward, claimed there by the player; one who closed the road without
	-- claiming still gets it.
	if step == "Crate" then
		Loader.RewardService:ClaimLevel(player, GUIDE_LEVEL)
	end
	local crate = GUIDE_CRATES[step]
	if crate then
		openGuideCrate(player, crate)
	end
	if step ~= "Play" and step ~= "WeaponCrate" then
		funnel(player, GUIDE_STEPS[step])
	end
	advanceGuide(player)
end

local function cameBackWithRequest(player: Player): boolean
	local data: any = player:GetJoinData().TeleportData
	return type(data) == "table" and type(data.again) == "table"
end

-- True once the lobby guide has given `player` the victory weapon, so a first match is the rematch that teaches it.
function FirstMatchService:IsRematch(player: Player): boolean
	local played = tonumber(Loader.DataManager:GetValue(player, "Stats.MatchesPlayed")) or 0
	return played >= 1 and Loader.AnalyticsService:GetOnboardingStep(player) >= Funnel.GuideWeapons
end

-- The weapon a player's hand must hold in their rematch, so its hint has something to pick; nil anywhere else.
function FirstMatchService:FeaturedWeapon(player: Player): string?
	return if inFirstMatch(player) and self:IsRematch(player) then FirstMatchConfig.CrateWeapon else nil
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
	-- Usually it plays right here; only a lobby full of matches sends it off by teleport, which can fail.
	if ServerRole.IsMatchServer() or not ServerRole.CanTeleport() or Loader.RoundService:MatchOf(player) ~= nil then
		return
	end
	task.delay(FirstMatchConfig.TeleportGiveUpSeconds, function()
		if player.Parent and Loader.RoundService:MatchOf(player) == nil then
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
		if Analytics:GetOnboardingStep(player) >= Funnel.MatchFinished then
			funnel(player, Funnel.LobbyShown)
		end
		-- Warmed here so the guide's later policy checks answer without yielding.
		task.spawn(RandomItemPolicy.IsAllowed, player)
		-- Checking the random-item policy can yield, and profile-loaded hooks run one after another.
		task.spawn(refreshGuide, player)
		return
	end
	funnel(player, Funnel.Started)
	if not cameBackWithRequest(player) then
		FirstMatchService:Send(player)
	end
end

local function whenClosed(matchId: number, callback: () -> ())
	local list = afterMatch[matchId] or {}
	afterMatch[matchId] = list
	table.insert(list, callback)
end

-- A win in the rematch moves the lobby guide on to TRAINING COMPLETE!, once they are back in the lobby.
local function onRematchWon(player: Player, matchId: number)
	whenClosed(matchId, function()
		if player.Parent and player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) == "Rematch" then
			advanceGuide(player)
		end
	end)
end

-- After a real match the funnel counts it as their first one finished (unless the match was abandoned), and the
-- guide may have its invite step waiting.
local function onRealRoundEnded(matchId: number, outcome: GameEvents.RoundOutcome)
	for _, player in Loader.RoundService:GetPlayers(matchId) do
		local reached = Loader.AnalyticsService:GetOnboardingStep(player)
		if reached >= Funnel.QueueEntered and reached < Funnel.RealMatchFinished and outcome ~= "Abandoned" then
			funnel(player, Funnel.RealMatchFinished)
			reached = Funnel.RealMatchFinished
		end
		if reached >= Funnel.QueueEntered and reached < Funnel.Final then
			whenClosed(matchId, function()
				-- Someone who left the results early may already be in their next match: that one's end refreshes it.
				if player.Parent and not Loader.RoundService:MatchOf(player) then
					refreshGuide(player)
				end
			end)
		end
	end
end

local function onRoundEnded(matchId: number, outcome: GameEvents.RoundOutcome, winner: Player?)
	if Loader.RoundService:PracticeKind(matchId) ~= "First" then
		onRealRoundEnded(matchId, outcome)
		return
	end
	for _, player in Loader.RoundService:GetPlayers(matchId) do
		if not player.Parent then
			continue
		end
		local round = player:GetAttribute(ROUND_ATTRIBUTE)
		player:SetAttribute(ROUND_ATTRIBUTE, nil)
		if round == 2 then
			Loader.AnalyticsService:LogCustom(player, "RematchWon", if winner == player then 1 else 0)
			if winner == player then
				onRematchWon(player, matchId)
			end
			continue
		end
		-- Quitting the first match is not finishing it: no guide follows, and they are sent to it again next join.
		if outcome == "Abandoned" then
			continue
		end
		funnel(player, Funnel.MatchFinished)
		Loader.AnalyticsService:LogCustom(player, "FirstMatchWon", if winner == player then 1 else 0)
		-- A draw or a loss can leave them short of the level whose road reward the guide's first step claims.
		Loader.RewardService:RaiseToLevel(player, GUIDE_LEVEL)
		whenClosed(matchId, function()
			if player.Parent and not Loader.RoundService:MatchOf(player) then
				-- Played in this lobby, the player is back without a fresh join (which logs it on a match server's return).
				if not ServerRole.IsMatchServer() then
					funnel(player, Funnel.LobbyShown)
				end
				refreshGuide(player)
			end
		end)
	end
end

function FirstMatchService:Init() end

local function checkConfig()
	for _, itemId in { FirstMatchConfig.LevelCrate, FirstMatchConfig.VictoryCrate, FirstMatchConfig.MedalBag } do
		if not CrateConfig.Items[itemId] then
			log:Error("FirstMatchConfig names unknown item %s", itemId)
		end
	end
	if not SkinConfig.Exists(FirstMatchConfig.CrateSkin) then
		log:Error("FirstMatchConfig.CrateSkin %s is not a skin", FirstMatchConfig.CrateSkin)
	end
	if not WeaponConfig.Weapons[FirstMatchConfig.CrateWeapon] then
		log:Error("FirstMatchConfig.CrateWeapon %s is not a weapon", FirstMatchConfig.CrateWeapon)
	end
end

function FirstMatchService:Start()
	checkConfig()
	StarterClaimed.OnServerEvent:Connect(function(player: Player)
		claimed[player] = true
		if inFirstMatch(player) then
			funnel(player, Funnel.RollsClaimed)
		end
	end)
	TutorialStep.OnServerEvent:Connect(function(player: Player, data: any)
		local name = if type(data) == "table" then data.step else nil
		if type(name) ~= "string" then
			return
		end
		-- A skip only counts while there is a tutorial to skip: each one also sends an analytics event.
		if name == SKIP_STEP then
			-- Skipping the lobby guide keeps its victory crate (the level crate and quest Medals wait on their own).
			local inGuide = player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) ~= nil
			if inGuide and Loader.AnalyticsService:GetOnboardingStep(player) < Funnel.GuideWeaponCrate then
				fillDrop(player, "WeaponCrate")
				readyUpgrade(player)
			end
			if inGuide or inFirstMatch(player) then
				skipGuide(player)
			end
			return
		end
		local hint = HINT_STEPS[name]
		if hint and inFirstMatch(player) then
			funnel(player, hint)
			-- How often the lesson had to do a step for the player (drive them, set the aim): where it loses them.
			if data.assisted == true then
				Loader.AnalyticsService:LogCustom(player, "TutorialAssisted", hint)
			end
		elseif
			GUIDE_STEPS[name]
			and player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) == name
			and not inFirstMatch(player)
			and not finishing[player]
		then
			finishing[player] = true
			local ok, err = pcall(finishGuideStep, player, name)
			finishing[player] = nil
			if not ok then
				log:Error("guide step %s for %s failed: %s", name, player.Name, tostring(err))
			end
		end
	end)
	PacketGuard.connect(AimHint, "AimHint", AIM_HINT_GAP, function(player: Player, data: any)
		local weaponId = if type(data) == "table" then data.weaponId else nil
		local key = if type(data) == "table" then data.key else nil
		if type(weaponId) ~= "string" or type(key) ~= "string" or #key > AIM_HINT_KEY_MAX or not inFirstMatch(player) then
			return
		end
		local BotService: any = Loader.BotService
		local angle, power = BotService:CoachAim(player, weaponId)
		AimHint:FireClient(player, { key = key, angle = angle, power = power })
	end)
	GameEvents.RoundStarted:Connect(function(matchId: number, players: { Player })
		if Loader.RoundService:PracticeKind(matchId) ~= "First" then
			return
		end
		for _, player in players do
			local rematchRound = FirstMatchService:IsRematch(player)
			player:SetAttribute(ROUND_ATTRIBUTE, if rematchRound then 2 else 1)
			if not rematchRound then
				funnel(player, Funnel.MatchStarted)
			end
		end
	end)
	GameEvents.ShotFired:Connect(function(player: Player)
		if inFirstMatch(player) then
			funnel(player, Funnel.FirstShot)
		end
	end)
	GameEvents.RoundEnded:Connect(onRoundEnded)
	GameEvents.CrateOpened:Connect(function(player: Player, itemId: string)
		if itemId == FirstMatchConfig.VictoryCrate and player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) ~= nil then
			funnel(player, Funnel.GuideWeaponCrate)
		end
	end)
	GameEvents.MatchClosed:Connect(function(matchId: number)
		local list: { () -> () } = afterMatch[matchId] or {}
		afterMatch[matchId] = nil
		for _, callback in list do
			task.spawn(callback)
		end
	end)
	-- Only a finished guide ends the funnel; queueing out of it early would otherwise mark every guide step done.
	GameEvents.QueueJoined:Connect(function(player: Player)
		local guide = player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE)
		local reached = Loader.AnalyticsService:GetOnboardingStep(player)
		if not isNew(player) and reached >= Funnel.TrainingComplete and (guide == nil or guide == "Play") then
			funnel(player, Funnel.QueueEntered)
		end
	end)
	PlayerProfile.OnLoaded(onProfileLoaded)
	Players.PlayerRemoving:Connect(function(player)
		fellBack[player] = nil
		claimed[player] = nil
		guideAt[player] = nil
		rematchFailures[player] = nil
		lastRematch[player] = nil
		finishing[player] = nil
		pastPlay[player] = nil
	end)
end

return FirstMatchService
