--!strict
-- There is no inventory screen: whatever reward item the player is given (a crate from a level-up, a daily reward's
-- wheel spin, a timer gift's pick-a-card) opens by itself, one at a time, each in the usual reveal. One the player has
-- just claimed opens at once, over the menu they claimed it in; one that was already waiting takes its turn in the
-- lobby's pace (LobbyPace: no panel open, a calm moment after arriving or after the last popup). The rest follow one
-- after another, even over a lobby menu (the reveal hides the menu and brings it back). Nothing opens
-- over a match, its result screen, the doors back, a reveal or other popup already up, or the lobby guide (which opens
-- its own crates at its own steps). Opening goes through the same OpenCrate request as ever, so the server still
-- checks every item is owned.
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local UiFocus = require("../../Core/Ui/UiFocus")
local ArenaContext = require("../../Arena/View/ArenaContext")
local LobbyPace = require("../LobbyPace")

local OpenCrate = Packet("OpenCrate")
local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")

local POLL_SECONDS = 0.5
local MOMENT = "Reveal"
-- A beat between one reveal closing and the next item opening.
local BETWEEN_SECONDS = 0.6
-- How long an open waits for the server's answer before trying again.
local ANSWER_SECONDS = 6
local GUIDE_ATTRIBUTE = "LobbyGuide"
-- An item given this recently, in the lobby, was just claimed: it opens without waiting for the lobby's pace.
local CLAIMED_SECONDS = 4
local PANEL_PREFIX = "Panel:"
-- Focus keys of plain menus, which a reveal may open over.
local MENU_KEYS: { [string]: boolean } = { Collection = true, Mastery = true, CodePanel = true }

local AutoOpenController = {}

local log = Log.new("AutoOpenController")

local player = Players.LocalPlayer
local items: { [string]: number } = {}
local running = true
local known = false
local claimedAt = -math.huge
-- Items the server would not open, by the count they were refused at: skipped until that count changes, so a crate
-- that can't open yet never retries (and shows its refusal) over and over.
local refused: { [string]: number } = {}

local function isMenu(key: string): boolean
	return MENU_KEYS[key] == true or string.sub(key, 1, #PANEL_PREFIX) == PANEL_PREFIX
end

-- Something other than a menu has the screen: a reveal, the cards, a popup.
local function busy(): boolean
	return UiFocus.HeldBeyond(isMenu)
end

local function inLobby(): boolean
	local doors = Loader.TransitionController
	return player:GetAttribute("InMatch") ~= true
		and player:GetAttribute(GUIDE_ATTRIBUTE) == nil
		and not ArenaContext.inArena
		and not busy()
		and (doors == nil or doors:IsOpen())
end

-- The first item (in CrateConfig order) that can be opened now.
local function nextItem(): string?
	local best: string? = nil
	for itemId, count in items do
		local item = CrateConfig.Items[itemId]
		if item and item.opener and count > 0 and refused[itemId] ~= count then
			if not best or item.order < CrateConfig.Items[best].order then
				best = itemId
			end
		end
	end
	return best
end

local function waitUntil(check: () -> boolean, timeout: number): boolean
	local giveUp = os.clock() + timeout
	while running and not check() and os.clock() < giveUp do
		task.wait(POLL_SECONDS)
	end
	return check()
end

local function open(itemId: string)
	local before = items[itemId] or 0
	local item = CrateConfig.Items[itemId]
	local isPick = item ~= nil and item.opener == "PickCard"
	if isPick then
		-- Pick-a-card asks the player to choose before anything is opened.
		Loader.RewardRevealController:PickCard(itemId)
	else
		OpenCrate:Fire({ crateId = itemId, count = math.min(before, CrateConfig.MaxOpenPerRequest) })
	end
	-- The count only drops once a card is chosen, which can take the player longer than ANSWER_SECONDS.
	local opened = waitUntil(function()
		return (items[itemId] or 0) < before or (isPick and busy())
	end, ANSWER_SECONDS)
	if not opened then
		refused[itemId] = items[itemId] or before
		log:Info(
			"auto-open of %s got no answer within %ds; leaving it until its count changes",
			itemId,
			ANSWER_SECONDS
		)
		return
	end
	-- Its reveal (or the cards) takes the screen; the next one waits until it is claimed.
	waitUntil(busy, 1)
	waitUntil(function()
		return not busy()
	end, math.huge)
	task.wait(BETWEEN_SECONDS)
end

function AutoOpenController:Init() end

function AutoOpenController:Start()
	InventoryUpdate.OnClientEvent:Connect(function(data: any)
		local fresh = if type(data) == "table" then data.items else nil
		if type(fresh) ~= "table" then
			return
		end
		local gained = false
		for itemId, count in fresh do
			if type(itemId) == "string" and type(count) == "number" then
				local item = CrateConfig.Items[itemId]
				gained = gained or (item ~= nil and item.opener ~= nil and count > (items[itemId] or 0))
			end
		end
		if known and gained and player:GetAttribute("InMatch") ~= true then
			claimedAt = os.clock()
		end
		known = true
		table.clear(items)
		for itemId, count in fresh do
			if type(itemId) == "string" and type(count) == "number" then
				items[itemId] = count
			end
		end
	end)
	task.spawn(function()
		ClientReady.WaitForLoadingDone()
		RequestInventory:Fire({})
		local chaining = false
		while running do
			local itemId = if inLobby() then nextItem() else nil
			chaining = chaining and itemId ~= nil
			local claimed = os.clock() - claimedAt < CLAIMED_SECONDS
			if itemId and (chaining or claimed or LobbyPace.Ready(MOMENT)) then
				if not chaining then
					LobbyPace.Shown(MOMENT)
					chaining = true
				end
				open(itemId)
			else
				task.wait(POLL_SECONDS)
			end
		end
	end)
end

return AutoOpenController
