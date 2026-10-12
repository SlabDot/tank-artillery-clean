--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local MasteryConfig = require(ReplicatedStorage.Shared.Config.Progression.MasteryConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local ClientReady = require(ReplicatedStorage.Shared.Util.Core.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Ui.Format)
local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)
local UiMotion = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("UiMotion"))
local UiFocus = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("UiFocus"))
local RewardFly = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("RewardFly"))
local GrantCard = require(script.Parent:WaitForChild("GrantCard"))

local MasteryState = Packet("MasteryState")
local ClaimMastery = Packet("ClaimMastery")

local GUI_NAME = "LobbyMastery"
local ROOT_NAME = "Mastery"
local FOCUS_KEY = "Mastery"
local CARD_NAME = "tier_card"
local DONE_COLOR = Color3.fromRGB(29, 255, 93)

type Progress = { tier: number, Uses: number, Damage: number, Kills: number }

local MasteryController = {}
MasteryController.Changed = Signal.new()

local janitor = Janitor.new()
local weapons: { [string]: Progress } = {}
local root: GuiObject? = nil
local cards: { GuiObject } = {}
local shownId: string? = nil

local function count(value: any): number
	return if type(value) == "number" and value == value then math.max(0, math.floor(value)) else 0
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

function MasteryController:Get(weaponId: string): Progress?
	return weapons[weaponId]
end

-- Tiers of `weaponId` done but not claimed yet: 0 or 1, since tiers are claimed in order.
function MasteryController:Claimable(weaponId: string): number
	local progress = weapons[weaponId]
	local tier = if progress then MasteryConfig.Tiers[progress.tier + 1] else nil
	return if progress and tier and (progress :: any)[tier.stat] >= tier.goal then 1 else 0
end

function MasteryController:ClaimableCount(): number
	local total = 0
	for id in weapons do
		total += self:Claimable(id)
	end
	return total
end

local function paintCard(card: GuiObject, index: number, progress: Progress)
	local tier = MasteryConfig.Tiers[index]
	card.Visible = tier ~= nil
	if not tier then
		return
	end
	local have = math.min((progress :: any)[tier.stat] or 0, tier.goal)
	local claimed = index <= progress.tier
	local isNext = index == progress.tier + 1
	local done = have >= tier.goal
	setText(card, "tier_text", `TIER {index}`)
	setText(card, "quest_title", string.upper(string.format(MasteryConfig.StatText[tier.stat], Format.Comma(tier.goal))))
	setText(card, "progress_text", `{Format.Comma(have)}/{Format.Comma(tier.goal)}`)
	local fill = find(card, "BarMoving")
	if fill and fill:IsA("GuiObject") then
		fill.Size = UDim2.fromScale(if claimed then 1 else have / tier.goal, 1)
	end
	local frame = root
	local icon = find(card, "quest_icon")
	local art = if frame then frame:GetAttribute(`Icon_{tier.stat}`) else nil
	if icon and icon:IsA("ImageLabel") and type(art) == "string" then
		icon.Image = art
	end
	local reward = find(card, "reward_icon")
	if reward and reward:IsA("ImageLabel") and frame then
		reward.Image = GrantCard.Icon(frame, tier.grants)
	end
	setText(card, "reward_text", GrantCard.Label(tier.grants))
	show(card, "done_icon", claimed)
	show(card, "claim_button", isNext and done)
	show(card, "locked_text", not claimed and not (isNext and done))
	setText(card, "locked_text", if isNext then "IN PROGRESS" else "LOCKED")
	local title = find(card, "quest_title")
	if title and title:IsA("TextLabel") then
		title.TextColor3 = if claimed then DONE_COLOR else Color3.new(1, 1, 1)
	end
end

local function paint()
	local frame, id = root, shownId
	if not frame or not id then
		return
	end
	local weapon = WeaponConfig.Weapons[id]
	local progress = weapons[id] or { tier = 0, Uses = 0, Damage = 0, Kills = 0 }
	setText(frame, "weapon_name", string.upper(if weapon then weapon.name else id))
	setText(frame, "done_count", `{progress.tier}/{#MasteryConfig.Tiers}`)
	for index, card in cards do
		paintCard(card, index, progress)
	end
end

local function close()
	local frame = root
	shownId = nil
	UiFocus.Unfocus(FOCUS_KEY)
	if frame then
		UiMotion.Close(frame, function()
			frame.Visible = false
		end)
	end
end

function MasteryController:Open(weaponId: string)
	local frame = root
	if not frame or not WeaponConfig.Weapons[weaponId] then
		return
	end
	shownId = weaponId
	paint()
	UiFocus.Focus(FOCUS_KEY, close)
	UiMotion.Open(frame)
end

local function apply(data: any)
	if type(data) ~= "table" or type(data.weapons) ~= "table" then
		return
	end
	table.clear(weapons)
	for id, entry in data.weapons do
		if type(id) == "string" and WeaponConfig.Weapons[id] and type(entry) == "table" then
			weapons[id] = {
				tier = math.clamp(count(entry.tier), 0, #MasteryConfig.Tiers),
				Uses = count(entry.Uses),
				Damage = count(entry.Damage),
				Kills = count(entry.Kills),
			}
		end
	end
	paint()
	MasteryController.Changed:Fire()
end

local function bind(gui: Instance)
	janitor:Cleanup()
	table.clear(cards)
	local frame = gui:FindFirstChild(ROOT_NAME)
	if not frame or not frame:IsA("GuiObject") then
		warn(`[MasteryController] {GUI_NAME}/{ROOT_NAME} is missing`)
		return
	end
	root = frame
	frame.Visible = false
	local holder = find(frame, "tiers")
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
				local id = shownId
				if id and MasteryController:Claimable(id) > 0 then
					Sfx.Play("UI_Pop")
					RewardFly.Claimed(card)
					ClaimMastery:Fire({ weaponId = id })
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

function MasteryController:Init() end

function MasteryController:Start()
	MasteryState.OnClientEvent:Connect(apply)
	ClientReady.BindGui(GUI_NAME, bind)
end

return MasteryController
