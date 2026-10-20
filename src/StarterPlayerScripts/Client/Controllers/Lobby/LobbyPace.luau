--!strict
-- Paces what opens by itself in the lobby (LobbyPaceConfig): a calm moment after arriving, a gap after each popup
-- closes, one waiting moment at a time in priority order, and offers held back from new players and capped per
-- visit. Also says which lobby features the player's matches have unlocked.
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local LobbyPaceConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/LobbyPaceConfig")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local UiFocus = require("../Core/Ui/UiFocus")
local ArenaContext = require("../Arena/View/ArenaContext")
local LobbyPanels = require("./LobbyPanels")

local MATCHES_ATTRIBUTE = "MatchesPlayed"
local GUIDE_ATTRIBUTE = "LobbyGuide"
local IN_MATCH_ATTRIBUTE = "InMatch"
local WATCH_SECONDS = 0.25
local KNOWN_POLL_SECONDS = 0.25

local LobbyPace = {}

local log = Log.new("LobbyPace")

local player = Players.LocalPlayer
-- When each moment last asked to open.
local wishes: { [string]: number } = {}
-- Popups outside LobbyPanels and UiFocus that are on screen.
local busy: { [string]: boolean } = {}
local visit = { arrived = 0, offers = 0 }
local wasInLobby = false
local lastBusy = 0
local watching = false

local function inLobby(): boolean
	local doors = Loader.TransitionController
	return not ServerRole.IsMatchServer()
		and player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
		and not ArenaContext.inArena
		and (doors == nil or doors:IsOpen())
end

local function clear(): boolean
	return inLobby()
		and player:GetAttribute(GUIDE_ATTRIBUTE) == nil
		and LobbyPanels.Current() == nil
		and not UiFocus.IsFocused()
		and next(busy) == nil
end

local function watch()
	if watching then
		return
	end
	watching = true
	task.spawn(function()
		while true do
			local now = os.clock()
			local here = inLobby()
			if here and not wasInLobby then
				visit.arrived, visit.offers = now, 0
			end
			wasInLobby = here
			if not clear() then
				lastBusy = now
			end
			task.wait(WATCH_SECONDS)
		end
	end)
end

function LobbyPace.MatchesPlayed(): number
	return tonumber(player:GetAttribute(MATCHES_ATTRIBUTE)) or 0
end

-- Yields until the server has said how many matches the player has played.
function LobbyPace.WaitForMatches()
	while player:GetAttribute(MATCHES_ATTRIBUTE) == nil do
		task.wait(KNOWN_POLL_SECONDS)
	end
end

-- True once the player has played enough matches to see `feature` (a key of LobbyPaceConfig.Unlocks).
function LobbyPace.IsUnlocked(feature: string): boolean
	return LobbyPace.MatchesPlayed() >= (LobbyPaceConfig.Unlocks[feature] or 0)
end

-- Runs `callback` whenever the player's match count, and so what is unlocked, changes.
function LobbyPace.OnUnlocksChanged(callback: () -> ()): RBXScriptConnection
	return player:GetAttributeChangedSignal(MATCHES_ATTRIBUTE):Connect(callback)
end

local function allowed(moment: LobbyPaceConfig.Moment): boolean
	return not moment.offer
		or (
			LobbyPace.MatchesPlayed() >= LobbyPaceConfig.OfferAfterMatches
			and visit.offers < LobbyPaceConfig.MaxOffersPerVisit
		)
end

-- Asked repeatedly (at least every WishSeconds) by something that wants to open `kind` by itself, once it is ready
-- to; true when it may open now. It must then call Shown.
function LobbyPace.Ready(kind: string): boolean
	watch()
	local moment = LobbyPaceConfig.Moments[kind]
	if not moment then
		log:WarnOnce(kind, "LobbyPaceConfig.Moments has no %s; that moment never opens by itself", kind)
		return clear()
	end
	if not allowed(moment) then
		wishes[kind] = nil
		return false
	end
	local now = os.clock()
	wishes[kind] = now
	if not clear() or now - visit.arrived < LobbyPaceConfig.ArriveQuietSeconds then
		return false
	end
	if now - lastBusy < LobbyPaceConfig.GapSeconds then
		return false
	end
	for other, at in wishes do
		local rival = LobbyPaceConfig.Moments[other]
		local waiting = other ~= kind and now - at <= LobbyPaceConfig.WishSeconds
		if waiting and rival and rival.priority < moment.priority and allowed(rival) then
			return false
		end
	end
	return true
end

function LobbyPace.Shown(kind: string)
	wishes[kind] = nil
	local moment = LobbyPaceConfig.Moments[kind]
	if moment and moment.offer then
		visit.offers += 1
	end
	lastBusy = os.clock()
end

-- For a popup that neither LobbyPanels nor UiFocus knows about: the lobby is not clear while it is up.
function LobbyPace.SetBusy(key: string, on: boolean)
	if on then
		busy[key] = true
		lastBusy = os.clock()
	else
		busy[key] = nil
	end
end

return LobbyPace
