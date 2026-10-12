--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local CollectionConfig = require(ReplicatedStorage.Shared.Config.Progression.CollectionConfig)
local ClientReady = require(ReplicatedStorage.Shared.Util.Core.ClientReady)
local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)
local UiMotion = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("UiMotion"))
local UiFocus = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("UiFocus"))
local RewardFly = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("RewardFly"))
local GrantCard = require(script.Parent:WaitForChild("GrantCard"))

local CollectionState = Packet("CollectionState")
local ClaimCollection = Packet("ClaimCollection")

local GUI_NAME = "LobbyCollection"
local ROOT_NAME = "Collection"
local FOCUS_KEY = "Collection"
local CARD_NAME = "level_card"
local BREAKDOWN = {
	{ key = "Weapon", label = "WEAPONS" },
	{ key = "WeaponLevel", label = "LEVELS" },
	{ key = "WeaponStar", label = "STARS" },
	{ key = "MasteryTier", label = "MASTERY" },
	{ key = "Skin", label = "SKINS" },
	{ key = "Explosion", label = "BLASTS" },
}

local CollectionController = {}
CollectionController.Changed = Signal.new()

local janitor = Janitor.new()
local state = { points = 0, level = 1, claimed = 1, counts = {} :: { [string]: number } }
local root: GuiObject? = nil
local cards: { GuiObject } = {}

local function count(value: any, low: number): number
	return if type(value) == "number" and value == value then math.max(low, math.floor(value)) else low
end

local function find(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function setText(parent: Instance?, name: string, text: string)
	local label = find(parent, name)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

local function show(parent: Instance?, name: string, visible: boolean)
	local item = find(parent, name)
	if item and item:IsA("GuiObject") then
		item.Visible = visible
	end
end

function CollectionController:Level(): number
	return state.level
end

function CollectionController:Claimable(): number
	return math.max(0, state.level - state.claimed)
end

-- The cards show the oldest unclaimed level first, then the ones after it.
local function firstShown(): number
	return state.claimed + 1
end

local function paint()
	local frame = root
	if not frame then
		return
	end
	local level = state.level
	local floor, ceiling = CollectionConfig.PointsFor(level), CollectionConfig.PointsFor(level + 1)
	setText(frame, "level_text", `COLLECTION LEVEL {level}`)
	setText(frame, "progress_text", `{state.points - floor}/{ceiling - floor}`)
	local fill = find(find(frame, "points_bar"), "BarMoving")
	if fill and fill:IsA("GuiObject") then
		fill.Size = UDim2.fromScale(math.clamp((state.points - floor) / (ceiling - floor), 0, 1), 1)
	end
	local parts = {}
	for _, row in BREAKDOWN do
		table.insert(parts, `{row.label} {state.counts[row.key] or 0}`)
	end
	setText(frame, "breakdown_text", table.concat(parts, " · "))
	setText(frame, "next_text", `NEXT: {GrantCard.Label(CollectionConfig.RewardFor(state.claimed + 1))}`)
	for index, card in cards do
		local cardLevel = firstShown() + index - 1
		local grants = CollectionConfig.RewardFor(cardLevel)
		local claimable = cardLevel == state.claimed + 1 and cardLevel <= level
		setText(card, "tier_text", `LEVEL {cardLevel}`)
		setText(card, "quest_title", GrantCard.Label(grants))
		local icon = find(card, "quest_icon")
		if icon and icon:IsA("ImageLabel") then
			icon.Image = GrantCard.Icon(frame, grants)
		end
		show(card, "done_icon", false)
		show(card, "claim_button", claimable)
		show(card, "locked_text", not claimable)
		setText(
			card,
			"locked_text",
			if cardLevel <= level then "CLAIM THE ONE BEFORE" else `{CollectionConfig.PointsFor(cardLevel)} PTS`
		)
	end
end

local function close()
	local frame = root
	UiFocus.Unfocus(FOCUS_KEY)
	if frame then
		UiMotion.Close(frame, function()
			frame.Visible = false
		end)
	end
end

function CollectionController:Open()
	local frame = root
	if not frame then
		return
	end
	paint()
	UiFocus.Focus(FOCUS_KEY, close)
	UiMotion.Open(frame)
end

local function apply(data: any)
	if type(data) ~= "table" then
		return
	end
	state.points = count(data.points, 0)
	state.level = count(data.level, 1)
	state.claimed = count(data.claimed, 1)
	table.clear(state.counts)
	if type(data.counts) == "table" then
		for _, row in BREAKDOWN do
			state.counts[row.key] = count(data.counts[row.key], 0)
		end
	end
	paint()
	CollectionController.Changed:Fire()
end

local function bind(gui: Instance)
	janitor:Cleanup()
	table.clear(cards)
	local frame = gui:FindFirstChild(ROOT_NAME)
	if not frame or not frame:IsA("GuiObject") then
		warn(`[CollectionController] {GUI_NAME}/{ROOT_NAME} is missing`)
		return
	end
	root = frame
	frame.Visible = false
	local holder = find(frame, "levels")
	local children: { Instance } = if holder then holder:GetChildren() else {}
	for _, card in children do
		if card.Name == CARD_NAME and card:IsA("GuiObject") then
			table.insert(cards, card)
		end
	end
	table.sort(cards, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for _, card in cards do
		local claim = find(card, "claim_button")
		if claim and claim:IsA("GuiButton") then
			janitor:Add(claim.Activated:Connect(function()
				if CollectionController:Claimable() > 0 then
					Sfx.Play("UI_Pop")
					RewardFly.Claimed(card)
					ClaimCollection:Fire({})
				end
			end), "Disconnect")
		end
	end
	local closeButton = find(frame, "close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(close), "Disconnect")
	end
	UiMotion.Buttons(frame)
	paint()
end

function CollectionController:Init() end

function CollectionController:Start()
	CollectionState.OnClientEvent:Connect(apply)
	ClientReady.BindGui(GUI_NAME, bind)
end

return CollectionController
