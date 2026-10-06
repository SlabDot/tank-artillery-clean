--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local DraftConfig = require(ReplicatedStorage.Shared.Config.DraftConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local DraftOffer = Packet("DraftOffer")
local DraftPick = Packet("DraftPick")
local DraftReroll = Packet("DraftReroll")
local DraftTakeAll = Packet("DraftTakeAll")
local RoundState = Packet("RoundState")

local GUI_NAME = "MatchWeaponRoll"
local ROOT_NAME = "Weapon_Rolling"
local CARD_NAMES = { "card_1", "card_2", "card_3" }
local TITLE_TEXT = "WEAPON ROLLING"
local FREE_TEXT = "FREE"
local POP_FROM = 0.8
local POP_SECONDS = 0.3
local HOVER_SCALE = 1.05
local PRESS_SCALE = 0.95
local FEEDBACK_SECONDS = 0.1
local DIM_FRACTION = 0.55

type Card = { root: GuiObject, title: TextLabel?, description: TextLabel? }

type View = {
	root: GuiObject,
	pop: UIScale,
	popBase: number,
	title: TextLabel?,
	cards: { Card },
	reroll: GuiObject?,
	rerollCost: TextLabel?,
	all: GuiObject?,
	allHolder: GuiObject?,
	allCost: TextLabel?,
}

type Offer = {
	choices: { string },
	rerollCost: number,
	canReroll: boolean,
	allCost: number,
	allOpen: boolean,
	endsAt: number,
}

local DraftController = {}

local janitor = Janitor.new()
local guiJanitor = Janitor.new()
local openJanitor = Janitor.new()
local view: View? = nil
local offer: Offer? = nil
local busy = false
local shownSeconds = -1
local baseTransparency: { [Instance]: number } = {}

local function rarityColor(weapon: WeaponConfig.Weapon): Color3
	for _, info in WeaponConfig.Rarities do
		if info.id == weapon.rarity then
			return info.color
		end
	end
	return WeaponConfig.Rarities[1].color
end

local function medals(): number
	local playerData = Players.LocalPlayer:FindFirstChild("PlayerData")
	local value = playerData and playerData:FindFirstChild("Medals")
	return if value and value:IsA("NumberValue") then value.Value else 0
end

local function textAt(parent: Instance?, name: string): TextLabel?
	local child = parent and parent:FindFirstChild(name, true)
	return if child and child:IsA("TextLabel") then child else nil
end

local function guiAt(parent: Instance?, name: string): GuiObject?
	local child = parent and parent:FindFirstChild(name)
	return if child and child:IsA("GuiObject") then child else nil
end

local function setDimmed(target: GuiObject, dimmed: boolean)
	local function apply(object: Instance)
		local key = if object:IsA("ImageLabel") or object:IsA("ImageButton")
			then "ImageTransparency"
			elseif object:IsA("TextLabel") or object:IsA("TextButton") then "TextTransparency"
			else nil
		if not key then
			return
		end
		local base = baseTransparency[object]
		if base == nil then
			base = (object :: any)[key]
			baseTransparency[object] = base
		end
		(object :: any)[key] = if dimmed then base + (1 - base) * DIM_FRACTION else base
	end
	apply(target)
	for _, descendant in target:GetDescendants() do
		apply(descendant)
	end
end

local function canReroll(current: Offer): boolean
	return current.canReroll and medals() >= current.rerollCost
end

local function canTakeAll(current: Offer): boolean
	return current.allOpen and medals() >= current.allCost
end

local function paintTimer()
	local current, v = offer, view
	if not current or not v then
		return
	end
	local seconds = math.max(0, math.ceil(current.endsAt - workspace:GetServerTimeNow()))
	if seconds == shownSeconds then
		return
	end
	shownSeconds = seconds
	if v.title then
		v.title.Text = `{TITLE_TEXT}  {seconds}`
	end
	if v.reroll then
		setDimmed(v.reroll, not canReroll(current))
	end
	if v.all then
		setDimmed(v.all, not canTakeAll(current))
	end
end

local function paint()
	local current, v = offer, view
	if not current or not v then
		return
	end
	for index, card in v.cards do
		local weapon = WeaponConfig.Weapons[current.choices[index] or ""]
		card.root.Visible = weapon ~= nil
		if not weapon then
			continue
		end
		if card.title then
			card.title.Text = weapon.name
		end
		if card.description then
			card.description.Text = `{DraftConfig.UsesPerCard} shot · {weapon.blurb}`
		end
		if card.title then
			card.title.TextColor3 = rarityColor(weapon)
		end
	end
	if v.rerollCost then
		v.rerollCost.Text = tostring(current.rerollCost)
	end
	if v.allCost then
		v.allCost.Text = if current.allCost > 0 then tostring(current.allCost) else FREE_TEXT
	end
	if v.allHolder then
		v.allHolder.Visible = current.allOpen
	end
	shownSeconds = -1
	paintTimer()
end

local function hide()
	offer = nil
	busy = false
	openJanitor:Cleanup()
	if view and view.root.Visible then
		view.root.Visible = false
		UiFocus.Unfocus("Draft")
	end
end

local function show()
	local v = view
	if not v then
		return
	end
	paint()
	if v.root.Visible then
		return
	end
	v.root.Visible = true
	UiFocus.Focus("Draft")
	v.pop.Scale = v.popBase * POP_FROM
	UiTheme.Tween(v.pop, POP_SECONDS, { Scale = v.popBase }, Enum.EasingStyle.Back)
	local cards = {}
	for _, card in v.cards do
		table.insert(cards, card.root)
	end
	UiMotion.Stagger(cards)
	openJanitor:Add(RunService.Heartbeat:Connect(paintTimer))
end

local function pick(index: number)
	local current = offer
	local weaponId = current and current.choices[index]
	if busy or not weaponId then
		return
	end
	busy = true
	DraftPick:Fire({ weaponId = weaponId })
end

local function reroll()
	local current = offer
	if busy or not current or not canReroll(current) then
		return
	end
	busy = true
	DraftReroll:Fire({})
end

local function takeAll()
	local current = offer
	if busy or not current or not canTakeAll(current) then
		return
	end
	busy = true
	DraftTakeAll:Fire({})
end

local function scaleOf(target: GuiObject): (UIScale, number)
	local existing = target:FindFirstChildOfClass("UIScale")
	if existing then
		return existing, existing.Scale
	end
	return guiJanitor:Add(UiTheme.New("UIScale", { Name = "Press" }, target)), 1
end

local function topZIndex(target: GuiObject): number
	local top = target.ZIndex
	for _, descendant in target:GetDescendants() do
		if descendant:IsA("GuiObject") then
			top = math.max(top, descendant.ZIndex)
		end
	end
	return top
end

local function makeClickable(target: GuiObject, onClick: () -> ())
	local scale, base = scaleOf(target)
	local button: GuiButton
	if target:IsA("GuiButton") then
		button = target :: any
	else
		button = guiJanitor:Add(UiTheme.New("TextButton", {
			Name = "Hit",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = "",
			AutoButtonColor = false,
			ZIndex = topZIndex(target) + 1,
		}, target))
	end
	local hovered = false
	local function settle()
		UiTheme.Tween(scale, FEEDBACK_SECONDS, { Scale = base * (if hovered then HOVER_SCALE else 1) })
	end
	guiJanitor:Add(button.MouseEnter:Connect(function()
		hovered = true
		settle()
	end))
	guiJanitor:Add(button.MouseLeave:Connect(function()
		hovered = false
		settle()
	end))
	guiJanitor:Add(button.MouseButton1Down:Connect(function()
		UiTheme.Tween(scale, FEEDBACK_SECONDS, { Scale = base * PRESS_SCALE })
	end))
	guiJanitor:Add(button.MouseButton1Up:Connect(settle))
	guiJanitor:Add(button.Activated:Connect(onClick))
end

local function bind(gui: Instance)
	guiJanitor:Cleanup()
	openJanitor:Cleanup()
	table.clear(baseTransparency)
	view = nil

	local root = guiAt(gui, ROOT_NAME)
	if not root then
		warn(`[DraftController] {GUI_NAME}/{ROOT_NAME} is missing`)
		return
	end
	root.Visible = false

	local container = root:FindFirstChild("Cards_container", true)
	local cards: { Card } = {}
	for index, name in CARD_NAMES do
		local item = guiAt(container, name)
		if not item then
			warn(`[DraftController] {ROOT_NAME}/Background/Cards_container/{name} is missing`)
			continue
		end
		table.insert(cards, {
			root = item,
			title = textAt(item, "name_text"),
			description = textAt(item, "description_text"),
		})
		makeClickable(item, function()
			pick(index)
		end)
	end

	local buttons = root:FindFirstChild("Buttons_Container")
	local rerollHolder = guiAt(buttons, "reroll_background")
	local allHolder = guiAt(buttons, "all_background")
	local rerollButton = guiAt(rerollHolder, "reroll_button")
	local allButton = guiAt(allHolder, "all_button")
	if rerollButton then
		makeClickable(rerollButton, reroll)
	end
	if allButton then
		makeClickable(allButton, takeAll)
	end
	local closeButton = root:FindFirstChild("close", true)
	if closeButton and closeButton:IsA("GuiButton") then
		guiJanitor:Add(closeButton.Activated:Connect(hide))
	end

	local pop, popBase = scaleOf(root)
	view = {
		root = root,
		pop = pop,
		popBase = popBase,
		title = textAt(root, "title_text"),
		cards = cards,
		reroll = rerollButton,
		rerollCost = textAt(rerollHolder, "cost_text"),
		all = allButton,
		allHolder = allHolder,
		allCost = textAt(allButton, "cost_text"),
	}
	if offer then
		show()
	end
end

local function parseOffer(data: { [string]: any }): Offer?
	if data.picked ~= nil or type(data.choices) ~= "table" or type(data.endsAt) ~= "number" then
		return nil
	end
	local choices: { string } = {}
	for _, id in data.choices do
		if type(id) == "string" and WeaponConfig.Weapons[id] then
			table.insert(choices, id)
		end
	end
	if #choices == 0 then
		return nil
	end
	return {
		choices = choices,
		rerollCost = if type(data.rerollCost) == "number" then data.rerollCost else DraftConfig.RerollCost,
		canReroll = data.canReroll == true,
		allCost = if type(data.allCost) == "number" then data.allCost else DraftConfig.AllCost,
		allOpen = data.allOpen == true,
		endsAt = data.endsAt,
	}
end

function DraftController:Init() end

function DraftController:Start()
	janitor:Add(DraftOffer.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		local incoming = parseOffer(data)
		if not incoming then
			hide()
			return
		end
		offer = incoming
		busy = false
		show()
	end), "Disconnect")

	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.phase ~= "Active" then
			hide()
		end
	end), "Disconnect")

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	janitor:Add(playerGui.ChildAdded:Connect(function(child)
		if child.Name == GUI_NAME then
			bind(child)
		end
	end))
	local existing = playerGui:FindFirstChild(GUI_NAME)
	if existing then
		bind(existing)
	end
end

return DraftController
