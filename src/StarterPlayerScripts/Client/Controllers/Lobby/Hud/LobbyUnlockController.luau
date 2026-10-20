--!strict
-- A new player's lobby starts small: each HUD button shows once they have played enough matches for its feature
-- (LobbyPaceConfig.Unlocks). A feature unlocking right here (back from a match) shows at once, so the lobby guide can
-- point at it, and gets its NEW! moment when the lobby's pace gives it a turn: the buttons pop and a toast names them.
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local LobbyPaceConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/LobbyPaceConfig")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiMotion = require("../../Core/Ui/UiMotion")
local LobbyPace = require("../LobbyPace")

local HUD_GUI = "LobbyHud"
local HUD_ROOT = "HUD_3"
local MOMENT = "Unlock"
local POLL_SECONDS = 0.5
local UNLOCK_SOUND = "Reveal_Chime"

local LobbyUnlockController = {}

local log = Log.new("LobbyUnlockController")

local root: Instance? = nil
local known = 0
-- Features unlocked this session that have not had their NEW! moment yet (only those with an UnlockNames entry).
local fresh: { string } = {}
local celebrating = false

local function part(path: string): GuiObject?
	local node: Instance? = root
	for _, name in string.split(path, "/") do
		node = node and node:FindFirstChild(name)
	end
	return if node and node:IsA("GuiObject") then node else nil
end

local function apply()
	for feature, paths in LobbyPaceConfig.HudParts do
		local shown = LobbyPace.IsUnlocked(feature)
		for _, path in paths do
			local target = part(path)
			if target then
				target.Visible = shown
			else
				log:WarnOnce(
					path,
					"%s/%s/%s is missing; the %s unlock cannot show or hide it",
					HUD_GUI,
					HUD_ROOT,
					path,
					feature
				)
			end
		end
	end
end

local function celebrate()
	if celebrating then
		return
	end
	celebrating = true
	task.spawn(function()
		while not LobbyPace.Ready(MOMENT) do
			task.wait(POLL_SECONDS)
		end
		LobbyPace.Shown(MOMENT)
		local names = {}
		for _, feature in fresh do
			table.insert(names, LobbyPaceConfig.UnlockNames[feature])
			local paths: { string } = LobbyPaceConfig.HudParts[feature] or {}
			for _, path in paths do
				local target = part(path)
				if target and target.Visible then
					UiMotion.Pop(target, LobbyPaceConfig.UnlockPop)
				end
			end
		end
		table.clear(fresh)
		celebrating = false
		Sfx.Play(UNLOCK_SOUND)
		local notifications = Loader.NotificationController
		if notifications and #names > 0 then
			notifications:Show(`NEW: {table.concat(names, ", ")}!`, "success")
		end
	end)
end

local function onMatchesChanged()
	local played = LobbyPace.MatchesPlayed()
	for feature, needed in LobbyPaceConfig.Unlocks do
		local named = LobbyPaceConfig.UnlockNames[feature] ~= nil
		if named and needed > known and needed <= played and not table.find(fresh, feature) then
			table.insert(fresh, feature)
		end
	end
	known = math.max(known, played)
	apply()
	if #fresh > 0 then
		celebrate()
	end
end

function LobbyUnlockController:Init() end

function LobbyUnlockController:Start()
	if ServerRole.IsMatchServer() then
		return
	end
	local gui = ClientReady.WaitForGui(HUD_GUI)
	root = gui:FindFirstChild(HUD_ROOT)
	if not root then
		log:WarnOnce(HUD_ROOT, "%s/%s is missing; lobby HUD unlocks are not applied", HUD_GUI, HUD_ROOT)
		return
	end
	apply()
	LobbyPace.WaitForMatches()
	-- What a join finds unlocked is just there; only features unlocked during this session get their moment.
	known = LobbyPace.MatchesPlayed()
	apply()
	LobbyPace.OnUnlocksChanged(onMatchesChanged)
end

return LobbyUnlockController
