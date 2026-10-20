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
local LobbyPaceConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/LobbyPaceConfig")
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
-- Set (to 1) while a player is in their first match against the Rookie Bot, for the client's lesson and stickers.
local ROUND_ATTRIBUTE = "FirstMatchRound"
local HINT_STEPS: { [string]: number } = {
	Rolls = Funnel.RollsShown,
	RollsCollect = Funnel.RollsCollect,
	Drive = Funnel.HintDrive,
	AimShown = Funnel.AimShown,
	Aim = Funnel.HintAim,
	Results = Funnel.ResultsShown,
}
-- The funnel step that finishes each guide step. Play finishes by joining a queue; the garage steps once it closes.
local GUIDE_STEPS: { [string]: number } = {
	Crate = Funnel.GuideCrate,
	Tanks = Funnel.GuideTanksClosed,
	WeaponCrate = Funnel.GuideWeaponCrate,
	Weapons = Funnel.GuideWeaponsClosed,
	Complete = Funnel.TrainingComplete,
	BuyCrate = Funnel.GuideBuyCrate,
	StarterPack = Funnel.GuideStarterPack,
	Play = Funnel.QueueEntered,
	Invite = Funnel.InviteShown,
	Daily = Funnel.GuideDaily,
}
-- Progress inside a guide step the client reports (a panel opened, the skin equipped), each logged only once the
-- player is at or past `after` and short of it: they only say where a visit loses players, so a stray report changes
-- nothing.
local GUIDE_MARKS: { [string]: { step: number, after: number } } = {
	CrateOpen = { step = Funnel.GuideCrateOpen, after = Funnel.LobbyShown },
	TanksOpen = { step = Funnel.GuideTanksOpen, after = Funnel.GuideCrate },
	TanksEquipped = { step = Funnel.GuideTanks, after = Funnel.GuideTanksOpen },
	PlayOpen = { step = Funnel.PlayMenuOpened, after = Funnel.GuideTanksClosed },
	DropClaim = { step = Funnel.GuideDropClaim, after = Funnel.SecondMatchFinished },
	WeaponsOpen = { step = Funnel.GuideWeaponsOpen, after = Funnel.GuideWeaponCrate },
	WeaponsUpgraded = { step = Funnel.GuideWeapons, after = Funnel.GuideWeaponsOpen },
	QuestsOpen = { step = Funnel.GuideQuestsOpen, after = Funnel.ThirdMatchFinished },
	ShopOpen = { step = Funnel.GuideShopOpen, after = Funnel.TrainingComplete },
	ShopClosed = { step = Funnel.GuideShopClosed, after = Funnel.GuideBuyCrate },
	StarterShown = { step = Funnel.GuideStarterPackShown, after = Funnel.GuideBuyCrate },
}
-- The guide paused on a step whose feature waits for more matches points at PLAY instead (one nudge per visit),
-- kept until they join a queue (most new players left the lobby after one look at the Play menu); it moves nothing along.
local PLAY_NUDGE = "PlayNow"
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
-- Set while a reported guide step is being carried out, which can yield before the step moves on.
local finishing: { [Player]: boolean } = {}
-- Players who left the guide on READY? and came back: they go on to play on their own.
local pastPlay: { [Player]: boolean } = {}
-- The match count a player was last nudged to PLAY at, so each pause of the guide nudges once.
local playNudgedAt: { [Player]: number } = {}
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

local function matchesPlayed(player: Player): number
	return tonumber(Loader.DataManager:GetValue(player, "Stats.MatchesPlayed")) or 0
end

-- Only players who began the funnel as new players are logged: a veteran's first shot would otherwise fill in
-- every step before it.
local function funnel(player: Player, step: number)
	local Analytics = Loader.AnalyticsService
	if step == Funnel.Started or Analytics:GetOnboardingStep(player) >= Funnel.Started then
		Analytics:LogOnboardingStep(player, step)
	end
end

-- The match milestones between the guide's visits, once the guide steps before them are done: a player who played
-- before finishing a visit's steps is counted as they finish them.
local function catchUpMatches(player: Player)
	local played = matchesPlayed(player)
	for _, milestone in Funnel.MatchMilestones do
		local reached = Loader.AnalyticsService:GetOnboardingStep(player)
		if reached >= milestone.after and reached < milestone.step and played >= milestone.matches then
			funnel(player, milestone.step)
		end
	end
end

-- A player whose region bars paid random items is never sent to buy a crate (the shop hides them anyway), and the
-- invite waits for the match they queued for from READY?: it follows that match, and it must not take over the guide
-- while they queue (QueueEntered counts only from READY? or a finished guide).
local function applies(player: Player, step: string): boolean
	if step == "BuyCrate" then
		-- One short of the crate (the quest Medals already spent) is never sent to a shop that turns them away.
		local crate = CrateConfig.Crates[FirstMatchConfig.BuyCrate]
		local price = if crate and crate.packs[1] then crate.packs[1].medals or 0 else 0
		return RandomItemPolicy.IsAllowed(player) and Loader.CurrencyService:Get(player, "Medals") >= price
	elseif step == "StarterPack" then
		return Loader.MonetizationService:StarterOfferOpen(player)
	elseif step == "Invite" or step == "Daily" then
		local played = matchesPlayed(player)
		return played >= FirstMatchConfig.InviteAfterMatches
			and Loader.AnalyticsService:GetOnboardingStep(player) >= Funnel.RealMatchFinished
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
	local played = matchesPlayed(player)
	local reached = Loader.AnalyticsService:GetOnboardingStep(player)
	return played <= FirstMatchConfig.LobbyGuideMaxMatches and reached >= Funnel.MatchFinished
end

-- A step whose lobby feature the player has not played enough matches to see yet: the guide pauses on it and they
-- play on their own until it unlocks, so the guide spreads over their first few lobby visits.
local function waitsForMatches(player: Player, step: string?): boolean
	local feature = if step then LobbyPaceConfig.GuideSteps[step] else nil
	local needed = if feature then LobbyPaceConfig.Unlocks[feature] else nil
	if not needed or forced() then
		return false
	end
	return matchesPlayed(player) < needed
end

local finishGuideStep: (player: Player, step: string) -> ()

-- The client reports this step after a hint that can wait forever (a panel left open, its guide thread gone), and the
-- victory crate only reaches the Supply Drop with that report: once it is overdue the server finishes the step itself.
local function watchDropStep(player: Player)
	task.delay(FirstMatchConfig.DropStepSeconds, function()
		local due = player.Parent ~= nil
			and player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) == "WeaponCrate"
			and not finishing[player]
			and Loader.RoundService:MatchOf(player) == nil
		if not due then
			return
		end
		log:Warn("the client guide never reported WeaponCrate; filling the drop on the server")
		finishing[player] = true
		local ok, err = pcall(finishGuideStep, player, "WeaponCrate")
		finishing[player] = nil
		if not ok then
			log:Error("finishing guide step WeaponCrate threw: %s; the step is left unfinished", tostring(err))
		end
	end)
end

local function setGuideIndex(player: Player, index: number)
	guideAt[player] = index
	local step = FirstMatchConfig.LobbyFlow[index]
	if waitsForMatches(player, step) then
		local played = matchesPlayed(player)
		local nudge = step ~= nil and playNudgedAt[player] ~= played
		if nudge then
			playNudgedAt[player] = played
		end
		player:SetAttribute(LOBBY_GUIDE_ATTRIBUTE, if nudge then PLAY_NUDGE else nil)
		return
	end
	-- The pack's clock otherwise waits for a lobby free of the guide, so it would never be on offer at its step.
	if step == "StarterPack" or step == "Play" then
		Loader.MonetizationService:StartStarterOffer(player)
	end
	player:SetAttribute(LOBBY_GUIDE_ATTRIBUTE, step)
	if step == "WeaponCrate" then
		watchDropStep(player)
	end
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
		log:Warn("guide crate %s did not open: %s; it stays in the inventory", itemId, tostring(reason))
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
		log:Error("giving the guide's %s failed; the drop stays empty", itemId)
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

finishGuideStep = function(player: Player, step: string)
	local reached = Loader.AnalyticsService:GetOnboardingStep(player)
	-- The step is logged once the crate is opened (GameEvents.CrateOpened); until then a re-report finds it already
	-- waiting in the drop (GuidePrize). Its weapon's upgrade is readied with it, for the WEAPONS step after the claim.
	-- A failed fill still moves the guide on, so it never repeats VICTORY! with nothing to claim.
	if step == "WeaponCrate" and (reached < Funnel.GuideWeaponCrate or forced()) then
		local ok, err = pcall(function()
			fillDrop(player, step)
			readyUpgrade(player)
		end)
		if not ok then
			log:Error("filling the guide drop threw: %s; the drop stays empty", tostring(err))
		end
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
	catchUpMatches(player)
	advanceGuide(player)
end

-- Queueing, or starting a match any other way (Training Camp, a room), answers the PLAY nudge.
local function startedPlaying(player: Player)
	if player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE) == PLAY_NUDGE then
		player:SetAttribute(LOBBY_GUIDE_ATTRIBUTE, nil)
	end
	local reached = Loader.AnalyticsService:GetOnboardingStep(player)
	if reached >= Funnel.GuideTanks and reached < Funnel.SecondMatchFinished then
		funnel(player, Funnel.SecondMatchQueued)
	elseif reached >= Funnel.GuideWeapons and reached < Funnel.ThirdMatchFinished then
		funnel(player, Funnel.ThirdMatchQueued)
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
	log:Warn("a first match did not start; showing the starter rolls in the lobby")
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
		-- A match played on a match server ends after they have gone home, so its milestone is counted on arrival.
		catchUpMatches(player)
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

-- After a real match the funnel counts it as their first one finished (unless the match was abandoned), and the
-- guide may have its next step waiting (a paused one, or the invite).
local function onRealRoundEnded(matchId: number, outcome: GameEvents.RoundOutcome)
	for _, player in Loader.RoundService:GetPlayers(matchId) do
		local reached = Loader.AnalyticsService:GetOnboardingStep(player)
		if reached >= Funnel.QueueEntered and reached < Funnel.RealMatchFinished and outcome ~= "Abandoned" then
			funnel(player, Funnel.RealMatchFinished)
			reached = Funnel.RealMatchFinished
		end
		if reached >= Funnel.LobbyShown and reached < Funnel.Final then
			whenClosed(matchId, function()
				if player.Parent then
					catchUpMatches(player)
				end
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
		player:SetAttribute(ROUND_ATTRIBUTE, nil)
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
	for _, milestone in Funnel.MatchMilestones do
		local feature = LobbyPaceConfig.GuideSteps[milestone.guideStep]
		local needed = if feature then LobbyPaceConfig.Unlocks[feature] else nil
		if needed ~= milestone.matches then
			log:Error(
				"funnel step %s counts %d matches, but the guide's %s waits for %s; fix the config",
				Funnel.NameFor(milestone.step),
				milestone.matches,
				milestone.guideStep,
				tostring(needed)
			)
		end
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
		local mark = GUIDE_MARKS[name]
		if hint and inFirstMatch(player) then
			funnel(player, hint)
			-- How often the lesson had to do a step for the player (drive them, set the aim): where it loses them.
			if data.assisted == true then
				Loader.AnalyticsService:LogCustom(player, "TutorialAssisted", hint)
			end
		elseif mark then
			local reached = Loader.AnalyticsService:GetOnboardingStep(player)
			if not inFirstMatch(player) and reached >= mark.after and reached < mark.step then
				funnel(player, mark.step)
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
				log:Error("finishing guide step %s threw: %s; the step is left unfinished", name, tostring(err))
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
			for _, player in players do
				startedPlaying(player)
			end
			return
		end
		for _, player in players do
			player:SetAttribute(ROUND_ATTRIBUTE, 1)
			funnel(player, Funnel.MatchStarted)
		end
	end)
	GameEvents.ShotFired:Connect(function(player: Player)
		if not inFirstMatch(player) then
			return
		end
		local reached = Loader.AnalyticsService:GetOnboardingStep(player)
		if reached < Funnel.FirstShot then
			funnel(player, Funnel.FirstShot)
		elseif reached < Funnel.SecondShot then
			funnel(player, Funnel.SecondShot)
		else
			funnel(player, Funnel.ThirdShot)
		end
	end)
	-- Their turn coming back after the first shot means the bot has taken its turn.
	GameEvents.TurnStarted:Connect(function(player: Player)
		local reached = Loader.AnalyticsService:GetOnboardingStep(player)
		if inFirstMatch(player) and reached >= Funnel.FirstShot then
			funnel(player, Funnel.SecondTurn)
		end
	end)
	GameEvents.RoundEnded:Connect(onRoundEnded)
	GameEvents.CrateOpened:Connect(function(player: Player, itemId: string)
		local guide = player:GetAttribute(LOBBY_GUIDE_ATTRIBUTE)
		if itemId == FirstMatchConfig.VictoryCrate and guide ~= nil then
			funnel(player, Funnel.GuideWeaponCrate)
		end
		-- GuideBuyCrate is passed by closing the shop too, so the purchase itself is its own event.
		if itemId == FirstMatchConfig.BuyCrate and guide == "BuyCrate" then
			Loader.AnalyticsService:LogCustom(player, "GuideCrateBought", 1)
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
		startedPlaying(player)
		if not isNew(player) and reached >= Funnel.TrainingComplete and (guide == nil or guide == "Play") then
			funnel(player, Funnel.QueueEntered)
		end
	end)
	PlayerProfile.OnLoaded(onProfileLoaded)
	Players.PlayerRemoving:Connect(function(player)
		fellBack[player] = nil
		claimed[player] = nil
		guideAt[player] = nil
		finishing[player] = nil
		pastPlay[player] = nil
		playNudgedAt[player] = nil
	end)
end

return FirstMatchService
