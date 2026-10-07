--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local DraftConfig = require(ReplicatedStorage.Shared.Config.DraftConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local HudWeapons = require(script.Parent:WaitForChild("Hud"):WaitForChild("HudWeapons"))

local DraftOffer = Packet("DraftOffer")
local DraftPick = Packet("DraftPick")
local DraftReroll = Packet("DraftReroll")
local DraftTakeAll = Packet("DraftTakeAll")
local RoundState = Packet("RoundState")

local GUI_NAME = "MatchWeaponRoll"
local ROOT_NAME = "Weapon_Rolling"
local FOCUS_KEY = "Draft"
local CARD_NAMES = { "card_1", "card_2", "card_3" }
local TITLE_TEXT = "WEAPON ROLLING"
local FREE_TEXT = "FREE"
local DIM_FRACTION = 0.55

local OPEN_FROM = 0.94
local OPEN_RISE = UDim2.fromScale(0, 0.04)
local OPEN_SECONDS = 0.4
local FADE_IN_SECONDS = 0.25
local CLOSE_TO = 0.96
local CLOSE_DROP = UDim2.fromScale(0, 0.03)
local CLOSE_SECONDS = 0.2
local TITLE_DROP = UDim2.fromScale(0, -0.05)
local BUTTONS_RISE = UDim2.fromScale(0, 0.08)
local PART_SECONDS = 0.4
local PART_DELAY = 0.1

local DEAL_DELAY = 0.08
local DEAL_STEP = 0.07
local DEAL_FROM = 0.85
local DEAL_TILT = 4
local DEAL_SECONDS = 0.35

local CARD_SECONDS = 0.14
local CARD_HOVER = 1.03
local CARD_PRESS = 0.97
local CARD_PICKED = 1.08
local CARD_DROPPED = 0.9
local ICON_HOVER = 1.05
-- While one card is hovered the others dim a little, so the focus reads by colour rather than by motion.
local CARD_LIT = Color3.new(1, 1, 1)
local CARD_DIM = Color3.fromRGB(200, 200, 200)

local BUTTON_HOVER = 1.06
local BUTTON_PRESS = 0.93

local WARN_SECONDS = 3
local WARN_POP = 1.15

type Card = {
	root: GuiObject,
	scale: UIScale,
	icon: GuiObject?,
	iconScale: UIScale?,
	title: TextLabel?,
	description: TextLabel?,
}

type Faded = { object: Instance, key: string, base: number, group: GuiObject? }

type View = {
	root: GuiObject,
	rootHome: UDim2,
	fade: NumberValue,
	faded: { Faded },
	pop: UIScale,
	popBase: number,
	title: TextLabel?,
	timer: TextLabel?,
	header: GuiObject?,
	headerHome: UDim2,
	buttons: GuiObject?,
	buttonsHome: UDim2,
	cards: { Card },
	reroll: GuiObject?,
	rerollCost: TextLabel?,
	all: GuiObject?,
	allHolder: GuiObject?,
	allCost: TextLabel?,
	allMedal: GuiObject?,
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
local hoveredCard: number? = nil
local pressedCard: number? = nil
local pickedCard: number? = nil
local motionToken = 0
local waitingForSplash = false
local dimmed: { [GuiObject]: boolean } = {}

local function tween(
	target: Instance,
	seconds: number,
	props: { [string]: any },
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?
)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	TweenService:Create(target, info, props):Play()
end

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

local function scaleOf(target: GuiObject): (UIScale, number)
	local existing = target:FindFirstChildOfClass("UIScale")
	if existing then
		return existing, existing.Scale
	end
	return guiJanitor:Add(UiTheme.New("UIScale", { Name = "Motion" }, target)), 1
end

-- Each card has two "Bk_icon" images: the full-card backdrop and the smaller weapon art on top of it.
local function cardIcon(card: GuiObject): GuiObject?
	local best: GuiObject? = nil
	for _, child in card:GetChildren() do
		if child.Name == "Bk_icon" and child:IsA("GuiObject") then
			if not best or child.Size.X.Scale < best.Size.X.Scale then
				best = child
			end
		end
	end
	return best
end

local function transparencyKeys(object: Instance): { string }
	if object:IsA("UIStroke") then
		return { "Transparency" }
	end
	if not object:IsA("GuiObject") then
		return {}
	end
	local keys = {}
	if object.BackgroundTransparency < 1 then
		table.insert(keys, "BackgroundTransparency")
	end
	if object:IsA("ImageLabel") or object:IsA("ImageButton") then
		table.insert(keys, "ImageTransparency")
	elseif object:IsA("TextLabel") or object:IsA("TextButton") then
		table.insert(keys, "TextTransparency")
	end
	return keys
end

-- The window has no CanvasGroup, so fading it means moving every part's own transparency from its authored value.
local function collectFaded(root: GuiObject, groups: { GuiObject }): { Faded }
	local list: { Faded } = {}
	local function add(object: Instance)
		local group: GuiObject? = nil
		for _, candidate in groups do
			if object == candidate or object:IsDescendantOf(candidate) then
				group = candidate
			end
		end
		for _, key in transparencyKeys(object) do
			table.insert(list, { object = object, key = key, base = (object :: any)[key], group = group })
		end
	end
	add(root)
	for _, descendant in root:GetDescendants() do
		add(descendant)
	end
	return list
end

local function paintFade()
	local v = view
	if not v then
		return
	end
	local alpha = v.fade.Value
	for _, item in v.faded do
		local base = item.base
		if item.group and dimmed[item.group] then
			base += (1 - base) * DIM_FRACTION
		end
		(item.object :: any)[item.key] = 1 - (1 - base) * alpha
	end
end

local function setDimmed(target: GuiObject, on: boolean)
	if (dimmed[target] or false) == on then
		return
	end
	dimmed[target] = on
	paintFade()
end

local function canReroll(current: Offer): boolean
	return current.canReroll and medals() >= current.rerollCost
end

local function canTakeAll(current: Offer): boolean
	return current.allOpen and medals() >= current.allCost
end

local function cardTarget(index: number): number
	if pickedCard then
		return if pickedCard == index then CARD_PICKED else CARD_DROPPED
	end
	if hoveredCard == index then
		return if pressedCard == index then CARD_PRESS else CARD_HOVER
	end
	return 1
end

local function cardColor(index: number): Color3
	local focus = pickedCard or hoveredCard
	return if focus == nil or focus == index then CARD_LIT else CARD_DIM
end

local function settleCards()
	local v = view
	if not v then
		return
	end
	for index, card in v.cards do
		local style = if pickedCard == index then Enum.EasingStyle.Back else Enum.EasingStyle.Quad
		tween(card.scale, CARD_SECONDS, { Scale = cardTarget(index) }, style)
		if card.root:IsA("ImageLabel") then
			tween(card.root, CARD_SECONDS, { ImageColor3 = cardColor(index) })
		end
		local lifted = hoveredCard == index and not pickedCard
		if card.iconScale then
			tween(card.iconScale, CARD_SECONDS, { Scale = if lifted then ICON_HOVER else 1 })
		end
	end
end

local function dealCards(v: View)
	for index, card in v.cards do
		if not card.root.Visible then
			continue
		end
		card.scale.Scale = DEAL_FROM
		card.root.Rotation = (index - (#v.cards + 1) / 2) * -DEAL_TILT
		task.delay(DEAL_DELAY + (index - 1) * DEAL_STEP, function()
			if view ~= v or not v.root.Visible then
				return
			end
			tween(card.scale, DEAL_SECONDS, { Scale = cardTarget(index) }, Enum.EasingStyle.Back)
			tween(card.root, DEAL_SECONDS, { Rotation = 0 }, Enum.EasingStyle.Back)
		end)
	end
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
	local ticking = shownSeconds ~= -1 and seconds > 0 and seconds <= WARN_SECONDS
	shownSeconds = seconds
	local label = v.timer or v.title
	if label then
		label.Text = if v.timer then tostring(seconds) else `{TITLE_TEXT}  {seconds}`
		if ticking then
			UiMotion.Pop(label, WARN_POP)
			Sfx.Play("Timer_Tick")
		end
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
			card.title.TextColor3 = rarityColor(weapon)
		end
		if card.description then
			card.description.Text = `{DraftConfig.UsesPerCard} shot · {weapon.blurb}`
		end
	end
	if v.rerollCost then
		v.rerollCost.Text = tostring(current.rerollCost)
	end
	if v.allCost then
		v.allCost.Text = if current.allCost > 0 then tostring(current.allCost) else FREE_TEXT
	end
	if v.allMedal then
		v.allMedal.Visible = current.allCost > 0
	end
	if v.allHolder then
		v.allHolder.Visible = current.allOpen
	end
	shownSeconds = -1
	paintTimer()
end

local function resetPose(v: View)
	v.pop.Scale = v.popBase
	v.root.Position = v.rootHome
	if v.header then
		v.header.Position = v.headerHome
	end
	if v.buttons then
		v.buttons.Position = v.buttonsHome
	end
	for _, card in v.cards do
		card.scale.Scale = 1
		card.root.Rotation = 0
		if card.iconScale then
			card.iconScale.Scale = 1
		end
		if card.root:IsA("ImageLabel") then
			card.root.ImageColor3 = CARD_LIT
		end
	end
end

local function hide()
	offer = nil
	busy = false
	hoveredCard, pressedCard = nil, nil
	openJanitor:Cleanup()
	local v = view
	if not v or not v.root.Visible then
		return
	end
	UiFocus.Unfocus(FOCUS_KEY)
	motionToken += 1
	local token = motionToken
	Sfx.Play("UI_Close")
	local style, direction = Enum.EasingStyle.Quad, Enum.EasingDirection.In
	tween(v.pop, CLOSE_SECONDS, { Scale = v.popBase * CLOSE_TO }, style, direction)
	tween(v.root, CLOSE_SECONDS, { Position = v.rootHome + CLOSE_DROP }, style, direction)
	tween(v.fade, CLOSE_SECONDS, { Value = 0 }, style, direction)
	task.delay(CLOSE_SECONDS, function()
		if motionToken ~= token then
			return
		end
		v.root.Visible = false
		pickedCard = nil
		resetPose(v)
	end)
end

local function show(rerolled: boolean)
	local v = view
	if not v then
		return
	end
	paint()
	if v.root.Visible and pickedCard == nil then
		if rerolled then
			dealCards(v)
		end
		return
	end
	motionToken += 1
	pickedCard = nil
	resetPose(v)
	HudWeapons.SetGridOpen(false)
	UiFocus.Focus(FOCUS_KEY, hide)
	Sfx.Play("UI_Open")
	v.fade.Value = 0
	v.pop.Scale = v.popBase * OPEN_FROM
	v.root.Position = v.rootHome + OPEN_RISE
	v.root.Visible = true
	tween(v.fade, FADE_IN_SECONDS, { Value = 1 })
	tween(v.pop, OPEN_SECONDS, { Scale = v.popBase }, Enum.EasingStyle.Quint)
	tween(v.root, OPEN_SECONDS, { Position = v.rootHome }, Enum.EasingStyle.Quint)
	local token = motionToken
	if v.header then
		v.header.Position = v.headerHome + TITLE_DROP
	end
	if v.buttons then
		v.buttons.Position = v.buttonsHome + BUTTONS_RISE
	end
	task.delay(PART_DELAY, function()
		if motionToken ~= token then
			return
		end
		if v.header then
			tween(v.header, PART_SECONDS, { Position = v.headerHome }, Enum.EasingStyle.Quint)
		end
		if v.buttons then
			tween(v.buttons, PART_SECONDS, { Position = v.buttonsHome }, Enum.EasingStyle.Quint)
		end
	end)
	dealCards(v)
	openJanitor:Add(RunService.Heartbeat:Connect(paintTimer))
end

-- The first hand of a round arrives while the match-start splash is still leaving; it opens right after.
local function present(rerolled: boolean)
	local v = view
	local versus = Loader.VersusController
	if (v and v.root.Visible) or not versus then
		show(rerolled)
		return
	end
	if waitingForSplash then
		return
	end
	waitingForSplash = true
	versus:WhenClear(function()
		waitingForSplash = false
		if offer then
			show(false)
		end
	end)
end

local function pick(index: number)
	local current = offer
	local weaponId = current and current.choices[index]
	if busy or not weaponId then
		return
	end
	busy = true
	pickedCard = index
	settleCards()
	Sfx.Play("Weapon_ConfirmedSelected")
	DraftPick:Fire({ weaponId = weaponId })
end

local function refuse(target: GuiObject)
	UiMotion.Shake(target)
	Sfx.Play("ErrorSound")
end

local function reroll()
	local current, v = offer, view
	if busy or not current or not v then
		return
	end
	if not canReroll(current) then
		if v.reroll then
			refuse(v.reroll)
		end
		return
	end
	busy = true
	DraftReroll:Fire({})
end

local function takeAll()
	local current, v = offer, view
	if busy or not current or not v then
		return
	end
	if not canTakeAll(current) then
		if v.all then
			refuse(v.all)
		end
		return
	end
	busy = true
	DraftTakeAll:Fire({})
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

local function hitArea(target: GuiObject): GuiButton
	if target:IsA("GuiButton") then
		return target
	end
	return guiJanitor:Add(UiTheme.New("TextButton", {
		Name = "Hit",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = topZIndex(target) + 1,
	}, target))
end

local function bindCard(card: Card, index: number)
	local button = hitArea(card.root)
	guiJanitor:Add(button.MouseEnter:Connect(function()
		if busy then
			return
		end
		hoveredCard = index
		Sfx.Play("UI_Hover")
		settleCards()
	end))
	guiJanitor:Add(button.MouseLeave:Connect(function()
		if hoveredCard == index then
			hoveredCard, pressedCard = nil, nil
			settleCards()
		end
	end))
	guiJanitor:Add(button.MouseButton1Down:Connect(function()
		pressedCard = index
		settleCards()
	end))
	guiJanitor:Add(button.MouseButton1Up:Connect(function()
		pressedCard = nil
		settleCards()
	end))
	guiJanitor:Add(button.Activated:Connect(function()
		pick(index)
	end))
end

local function bindButton(target: GuiObject, onClick: () -> ())
	local scale, base = scaleOf(target)
	local button = hitArea(target)
	local hovered, pressed = false, false
	local function settle()
		local factor = if pressed then BUTTON_PRESS elseif hovered then BUTTON_HOVER else 1
		local style = if pressed then Enum.EasingStyle.Quad else Enum.EasingStyle.Back
		tween(scale, CARD_SECONDS, { Scale = base * factor }, style)
	end
	guiJanitor:Add(button.MouseEnter:Connect(function()
		hovered = true
		Sfx.Play("UI_Hover")
		settle()
	end))
	guiJanitor:Add(button.MouseLeave:Connect(function()
		hovered, pressed = false, false
		settle()
	end))
	guiJanitor:Add(button.MouseButton1Down:Connect(function()
		pressed = true
		settle()
	end))
	guiJanitor:Add(button.MouseButton1Up:Connect(function()
		pressed = false
		settle()
	end))
	guiJanitor:Add(button.Activated:Connect(onClick))
end

local function bind(gui: Instance)
	guiJanitor:Cleanup()
	openJanitor:Cleanup()
	table.clear(dimmed)
	view = nil

	local root = guiAt(gui, ROOT_NAME)
	if not root then
		warn(`[DraftController] {GUI_NAME}/{ROOT_NAME} is missing`)
		return
	end
	root.Visible = false

	local container = root:FindFirstChild("Cards_container", true)
	local cards: { Card } = {}
	for _, name in CARD_NAMES do
		local item = guiAt(container, name)
		if not item then
			warn(`[DraftController] {ROOT_NAME}/Background/Cards_container/{name} is missing`)
			continue
		end
		local icon = cardIcon(item)
		local card: Card = {
			root = item,
			scale = (scaleOf(item)),
			icon = icon,
			iconScale = if icon then (scaleOf(icon)) else nil,
			title = textAt(item, "name_text"),
			description = textAt(item, "description_text"),
		}
		table.insert(cards, card)
		bindCard(card, #cards)
	end

	local buttons = guiAt(root, "Buttons_Container")
	local rerollHolder = guiAt(buttons, "reroll_background")
	local allHolder = guiAt(buttons, "all_background")
	local rerollButton = guiAt(rerollHolder, "reroll_button")
	local allButton = guiAt(allHolder, "all_button")
	if rerollButton then
		bindButton(rerollButton, reroll)
	end
	if allButton then
		bindButton(allButton, takeAll)
	end
	local closeButton = root:FindFirstChild("close", true)
	if closeButton and closeButton:IsA("GuiButton") then
		UiMotion.Button(closeButton)
		guiJanitor:Add(closeButton.Activated:Connect(hide))
	end

	local title = textAt(root, "title_text")
	local timer = textAt(root, "timer_text")
	-- The title sits on its own plate with the countdown beside it; the plate moves as one piece.
	local header: GuiObject? = guiAt(root, "title_plate") or title
	if title and timer then
		title.Text = TITLE_TEXT
	end
	local allBadge = guiAt(allHolder, "cost_badge")
	local pop, popBase = scaleOf(root)
	local fade = guiJanitor:Add(Instance.new("NumberValue"))
	fade.Value = 1
	guiJanitor:Add(fade.Changed:Connect(paintFade))
	local groups = {}
	for _, group in { rerollButton, allButton } do
		if group then
			table.insert(groups, group)
		end
	end
	view = {
		root = root,
		rootHome = root.Position,
		fade = fade,
		faded = collectFaded(root, groups),
		pop = pop,
		popBase = popBase,
		title = title,
		timer = timer,
		header = header,
		headerHome = if header then header.Position else UDim2.new(),
		buttons = buttons,
		buttonsHome = if buttons then buttons.Position else UDim2.new(),
		cards = cards,
		reroll = rerollButton,
		rerollCost = textAt(rerollHolder, "cost_text"),
		all = allButton,
		allHolder = allHolder,
		allCost = textAt(allHolder, "cost_text"),
		allMedal = guiAt(allBadge, "medal_icon"),
	}
	if offer then
		show(false)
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

local function sameChoices(a: Offer?, b: Offer): boolean
	return a ~= nil and table.concat(a.choices, ",") == table.concat(b.choices, ",")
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
		local rerolled = offer ~= nil and not sameChoices(offer, incoming)
		offer = incoming
		busy = false
		present(rerolled)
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
