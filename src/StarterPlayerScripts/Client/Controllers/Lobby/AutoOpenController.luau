--!strict
-- There is no inventory screen: whatever reward item the player is given (a crate from a level-up, a daily reward's
-- wheel spin, a timer gift's pick-a-card) opens by itself, one at a time, each in the usual reveal. It waits for the
-- lobby: nothing opens over a match, its result screen, the doors back, a reveal already up or an open panel. The
-- lobby guide's own crates wait for the step that opens them. Opening goes through the same OpenCrate request as
-- ever, so the server still checks every item is owned.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local FirstMatchConfig = require(ReplicatedStorage.Shared.Config.FirstMatchConfig)
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local ArenaContext = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaContext"))

local OpenCrate = Packet("OpenCrate")
local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")

local POLL_SECONDS = 0.5
-- A beat between one reveal closing and the next item opening.
local BETWEEN_SECONDS = 0.6
-- How long an open waits for the server's answer before trying again.
local ANSWER_SECONDS = 6
local PICK_CARD = "PickCard"
-- The lobby guide's crates and the step that opens each.
local GUIDE_STEPS: { [string]: string } = {
	[FirstMatchConfig.LevelCrate] = "Crate",
	[FirstMatchConfig.VictoryCrate] = "WeaponCrate",
	[FirstMatchConfig.MedalBag] = "Complete",
}

local AutoOpenController = {}

local player = Players.LocalPlayer
local items: { [string]: number } = {}
local running = true

local function inLobby(): boolean
	local doors = Loader.TransitionController
	return player:GetAttribute("InMatch") ~= true
		and not ArenaContext.inArena
		and not UiFocus.IsFocused()
		and (doors == nil or doors:IsOpen())
end

-- A guide crate stays put while the guide has yet to reach (or is on) the step that opens it.
local function held(itemId: string): boolean
	local step = GUIDE_STEPS[itemId]
	local current = player:GetAttribute("LobbyGuide")
	if not step or type(current) ~= "string" then
		return false
	end
	local flow = FirstMatchConfig.LobbyFlow
	local at, opens = table.find(flow, current), table.find(flow, step)
	return at ~= nil and opens ~= nil and at <= opens
end

-- The first item (in CrateConfig order) that can be opened now.
local function nextItem(): string?
	local best: string? = nil
	for itemId, count in items do
		local item = CrateConfig.Items[itemId]
		if item and item.opener and count > 0 and not held(itemId) then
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
	if itemId == PICK_CARD then
		-- Pick-a-card asks the player to choose before anything is opened.
		Loader.RewardRevealController:PickCard()
	else
		OpenCrate:Fire({ crateId = itemId, count = math.min(before, CrateConfig.MaxOpenPerRequest) })
	end
	waitUntil(function()
		return (items[itemId] or 0) < before
	end, ANSWER_SECONDS)
	-- Its reveal (or the cards) takes the screen; the next one waits until it is claimed.
	waitUntil(UiFocus.IsFocused, 1)
	waitUntil(function()
		return not UiFocus.IsFocused()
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
		while running do
			local itemId = if inLobby() then nextItem() else nil
			if itemId then
				open(itemId)
			else
				task.wait(POLL_SECONDS)
			end
		end
	end)
end

return AutoOpenController
