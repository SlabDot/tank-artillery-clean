--!strict
-- One new idea per match after the first (MatchTipsConfig): on the player's first turn of their second, third and
-- fourth matches (the second turn for a tip about the last shot) a short tip shows in the first match's hint (FirstMatchController:ShowTip), ringing what it is about;
-- a newer player also gets a one-off tip the first time they run low on fuel or hold a weapon with limited shots.
-- At most one tip a match, never in the first match, never over a menu, and gone after a few seconds or a tap.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local MatchTipsConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/MatchTipsConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local UiFocus = require("../../Core/Ui/UiFocus")
local LobbyPace = require("../../Lobby/LobbyPace")
local ArenaContext = require("../View/ArenaContext")

local RoundState = Packet("RoundState")

local HUD_GUI = "MatchHud"
local FIRST_MATCH = "First"
local TAP_INPUTS: { [Enum.UserInputType]: boolean } = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.Touch] = true,
}

local MatchTipsController = {}

local player = Players.LocalPlayer
local match = Janitor.new()
local matchId: number? = nil
-- One-off tips already shown this session.
local seen: { [string]: boolean } = {}
local showing = false

local function hudPart(path: string?): GuiObject?
	local node: Instance? = if path then player.PlayerGui:FindFirstChild(HUD_GUI) else nil
	for _, name in string.split(path or "", "/") do
		node = node and node:FindFirstChild(name)
	end
	return if node and node:IsA("GuiObject") then node else nil
end

local function present(tip: MatchTipsConfig.Tip?)
	local lesson = Loader.FirstMatchController
	if not lesson then
		return
	end
	showing = tip ~= nil
	lesson:ShowTip(tip, if tip then hudPart(tip.target) else nil)
end

-- The first-time tip this turn calls for, if any.
local function firstTime(): string?
	local mine = ArenaContext.MyTank()
	if mine and not seen.LowFuel and mine.fuel <= mine.maxFuel * MatchTipsConfig.LowFuelShare then
		return "LowFuel"
	end
	local weapon = WeaponConfig.Weapons[ArenaContext.weaponId]
	if weapon and weapon.ammo ~= nil and not seen.LimitedAmmo then
		return "LimitedAmmo"
	end
	return nil
end

local function watch()
	local tipped = false
	local firstTurnChecked = false
	local turnStarted: number? = nil
	-- The player's turns so far this match, counted as each one starts.
	local turns = 0
	local hideAt = 0
	match:Add(UserInputService.InputBegan:Connect(function(input: InputObject)
		if showing and (TAP_INPUTS[input.UserInputType] or input.KeyCode == Enum.KeyCode.ButtonA) then
			hideAt = 0
		end
	end), "Disconnect")
	match:Add(RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local myTurn = ArenaContext.inArena and ArenaContext.CanAim()
		if myTurn and not turnStarted then
			turns += 1
		end
		turnStarted = if myTurn then turnStarted or now else nil
		if showing then
			if not myTurn or now >= hideAt or UiFocus.IsFocused() then
				present(nil)
			end
			return
		end
		local settled = turnStarted ~= nil and now - turnStarted >= MatchTipsConfig.TurnSettleSeconds
		if tipped or not settled or UiFocus.IsFocused() then
			return
		end
		local played = LobbyPace.MatchesPlayed()
		local tip: MatchTipsConfig.Tip? = nil
		local matchTip = MatchTipsConfig.Tips[played]
		if not firstTurnChecked and matchTip and matchTip.afterShot and turns < 2 then
			return
		elseif not firstTurnChecked then
			firstTurnChecked = true
			tip = matchTip
		elseif played < MatchTipsConfig.FirstTimeUntilMatches then
			local key = firstTime()
			if key then
				seen[key] = true
				tip = MatchTipsConfig.FirstTime[key]
			end
		end
		if tip then
			tipped = true
			hideAt = now + MatchTipsConfig.ShowSeconds
			present(tip)
		end
	end), "Disconnect")
end

local function onRoundState(data: any)
	if type(data) ~= "table" then
		return
	end
	local active = data.phase == "Active" and data.practice ~= FIRST_MATCH
	if active and matchId == data.matchId then
		return
	end
	match:Cleanup()
	if showing then
		present(nil)
	end
	matchId = if active then data.matchId else nil
	if active then
		watch()
	end
end

function MatchTipsController:Init() end

function MatchTipsController:Start()
	RoundState.OnClientEvent:Connect(onRoundState)
end

return MatchTipsController
