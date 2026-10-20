--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local DraftConfig = require("@game/ReplicatedStorage/Shared/Config/Match/DraftConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local UiFocus = require("../../Core/Ui/UiFocus")
local UiMotion = require("../../Core/Ui/UiMotion")
local HudWeapons = require("../Hud/HudWeapons")
local ArenaContext = require("../View/ArenaContext")
local WeaponView = require("../../Shop/Weapons/WeaponView")

local DraftOffer = Packet("DraftOffer")
local DraftPick = Packet("DraftPick")
local DraftReroll = Packet("DraftReroll")
local PromptProduct = Packet("PromptProduct")
local RoundState = Packet("RoundState")

local GUI_NAME = "MatchWeaponRoll"
local ROOT_NAME = "Weapon_Rolling"
local FOCUS_KEY = "Draft"
local CARD_NAMES = { "card_1", "card_2", "card_3" }
local TITLE_TEXT = "PICK A WEAPON"
local UNLIMITED_TEXT = "∞"
-- The cost badges are authored with both icons, the way the shop's buttons are.
local MEDAL_ICON, ROBUX_ICON = "MedalIcon", "RobuxIcon"
local DIM_FRACTION = 0.55

local OPEN_FROM = 0.88
local OPEN_RISE = UDim2.fromScale(0, 0.06)
local OPEN_SECONDS = 0.4
local FADE_IN_SECONDS = 0.25
local CLOSE_TO = 0.96
local CLOSE_DROP = UDim2.fromScale(0, 0.03)
local CLOSE_SECONDS = 0.2
local TITLE_DROP = UDim2.fromScale(0, -0.04)
local TITLE_DELAY = 0.12
local BUTTONS_RISE = UDim2.fromScale(0, 0.3)
local BUTTONS_DELAY = 0.35
local PART_SECONDS = 0.5
local RAYS_SPEED = 14

local DEAL_DELAY = 0.12
local DEAL_STEP = 0.1
local DEAL_TILT = 16
local DEAL_SECONDS = 0.45

-- Each card spins through random weapon names like a slot reel, then lands on its real pick, left to right.
local ROLL_SECONDS = 0.6
local ROLL_STEP = 0.25
local ROLL_FAST = 0.045
local ROLL_SLOW = 0.17
local ROLL_RATTLE = 7
local ROLLING_TEXT = "..."
local LAND_SECONDS = 0.35
local LAND_POP = 1.14
local LAND_MODEL_POP = 0.4
local VIEW_DISTANCE = 2.4
local VIEW_YAW = math.rad(-20)

-- Each card's body is tinted its weapon's rarity. The hovered card lifts, grows, takes a white outline, brightens its
-- rays and shows TAP TO PICK; the others shrink a little and darken.
local CARD_SECONDS = 0.16
local CARD_HOVER = 1.08
local CARD_PRESS = 1.02
local CARD_OTHER = 0.94
local CARD_PICKED = 1.12
local CARD_DROPPED = 0.88
local CARD_LIFT = UDim2.fromScale(0, -0.035)
local CARD_DIM = 0.45
local TINT_TOP = 0.15
local TINT_BOTTOM = 0.55
local OUTLINE_HOVER = 0.035
local RAYS_REST = 0.75
local RAYS_HOVER = 0.3
-- Landed cards sway gently out of phase so the row feels alive; the hovered or picked one holds still and its rays
-- spin faster.
local SWAY_DEGREES = 1.4
local SWAY_SPEED = 1.7
local RAYS_FOCUS_SPEED = 3
-- The pick: the card punches past its picked size and its outline flares before settling.
local PICK_PUNCH = 1.24
local PICK_PUNCH_SECONDS = 0.12
local PICK_FLARE = 0.08
local PICK_FLARE_SECONDS = 0.35
-- "TAP A WEAPON TO PICK" breathes while the roll waits for a pick.
local PROMPT_PULSE = 0.05
local PROMPT_SPEED = 4
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local BUTTON_HOVER = 1.06
local BUTTON_PRESS = 0.93

local WARN_SECONDS = 3
local WARN_POP = 1.15

type Card = {
	root: GuiObject,
	home: UDim2,
	scale: UIScale,
	icon: GuiObject?,
	view: ViewportFrame?,
	viewScale: UIScale?,
	render: ImageLabel?,
	renderScale: UIScale?,
	rays: ImageLabel?,
	tint: UIGradient?,
	outline: UIStroke?,
	outlineRest: { thickness: number, color: Color3 },
	tap: TextLabel?,
	title: TextLabel?,
	rarity: TextLabel?,
	-- Damage, blast radius and shots, each a gold number over its label.
	numbers: { TextLabel? },
	spin: RBXScriptConnection?,
}

type Faded = { object: Instance, key: string, base: number, group: GuiObject? }

type View = {
	root: GuiObject,
	rootHome: UDim2,
	-- The authored full-screen dim behind the panel, and how see-through it rests.
	shade: GuiObject?,
	shadeRest: number,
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
	rays: GuiObject?,
	reroll: GuiObject?,
	rerollHolder: GuiObject?,
	rerollCost: TextLabel?,
	-- The same reroll for Robux, offered beside the Medal one.
	rerollRobux: GuiObject?,
	rerollRobuxHolder: GuiObject?,
	rerollRobuxCost: TextLabel?,
	all: GuiObject?,
	allHolder: GuiObject?,
	allCost: TextLabel?,
	prompt: TextLabel?,
	promptPulse: UIScale?,
}

type Offer = {
	choices: { string },
	rerollCost: number,
	-- Tank Club free rerolls left today; while any are, the reroll is free.
	freeRerolls: number,
	canReroll: boolean,
	allOpen: boolean,
	endsAt: number,
	-- The new player's first match: no rerolls offered at all.
	intro: boolean,
}

local DraftController = {}

local log = Log.new("DraftController")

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
local dealToken = 0
local waitingForSplash = false
local dimmed: { [GuiObject]: boolean } = {}
local rolling: { [number]: boolean } = {}
local reel: { WeaponConfig.Weapon } = {}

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

local function rarityOf(weapon: WeaponConfig.Weapon): WeaponConfig.RarityInfo
	for _, info in WeaponConfig.Rarities do
		if info.id == weapon.rarity then
			return info
		end
	end
	return WeaponConfig.Rarities[1]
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

-- Writes a label and its `<name>_shadow` drop copy (docs/UI_STYLE.md) together.
local function setText(label: TextLabel?, text: string)
	if not label then
		return
	end
	label.Text = text
	local shadow = label.Parent and label.Parent:FindFirstChild(`{label.Name}_shadow`)
	if shadow and shadow:IsA("TextLabel") then
		shadow.Text = text
	end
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

-- The Medal reroll can't be paid: no Tank Club free reroll left and too few Medals (the Robux one still can).
local function shortOfMedals(current: Offer): boolean
	return current.freeRerolls <= 0 and medals() < current.rerollCost
end

-- Writes a button's price: the amount and the matching currency icon beside it (the button holds both icons). A free
-- price reads FREE (n left) with no icon.
local function paintPrice(button: GuiObject?, label: TextLabel?, amount: number, robux: boolean, free: number?)
	if label then
		setText(label, if free and free > 0 then `FREE ({free})` else tostring(amount))
	end
	local icon = button and button:FindFirstChild("currency_icon", true)
	if icon and icon:IsA("GuiObject") then
		icon.Visible = not (free and free > 0)
	end
	local image = button and button:GetAttribute(if robux then ROBUX_ICON else MEDAL_ICON)
	if icon and icon:IsA("ImageLabel") and type(image) == "string" and icon.Image ~= image then
		icon.Image = image
	end
end

local function paintCosts(current: Offer, v: View)
	paintPrice(v.reroll, v.rerollCost, current.rerollCost, false, current.freeRerolls)
	paintPrice(v.rerollRobux, v.rerollRobuxCost, DraftConfig.RerollRobux, true)
	paintPrice(v.all, v.allCost, DraftConfig.AllRobux, true)
end

local function setPrompt(v: View, visible: boolean)
	local prompt = v.prompt
	if not prompt then
		return
	end
	prompt.Visible = visible
	local shadow = prompt.Parent and prompt.Parent:FindFirstChild(`{prompt.Name}_shadow`)
	if shadow and shadow:IsA("GuiObject") then
		shadow.Visible = visible
	end
end

local function cardTarget(index: number): number
	if pickedCard then
		return if pickedCard == index then CARD_PICKED else CARD_DROPPED
	end
	if hoveredCard == index then
		return if pressedCard == index then CARD_PRESS else CARD_HOVER
	end
	return if hoveredCard then CARD_OTHER else 1
end

local function setTap(card: Card, visible: boolean)
	local tap = card.tap
	if not tap then
		return
	end
	tap.Visible = visible
	local shadow = tap.Parent and tap.Parent:FindFirstChild(`{tap.Name}_shadow`)
	if shadow and shadow:IsA("GuiObject") then
		shadow.Visible = visible
	end
end

local function focused(index: number): boolean
	local focus = pickedCard or hoveredCard
	return focus == nil or focus == index
end

local function settleCards()
	local v = view
	if not v then
		return
	end
	for index, card in v.cards do
		local style = if pickedCard == index then Enum.EasingStyle.Back else Enum.EasingStyle.Quad
		local raised = pickedCard == index or (hoveredCard == index and not pickedCard)
		tween(card.scale, CARD_SECONDS, { Scale = cardTarget(index) }, style)
		tween(card.root, CARD_SECONDS, { Position = if raised then card.home + CARD_LIFT else card.home }, style)
		local shade = if focused(index) then WHITE else WHITE:Lerp(BLACK, CARD_DIM)
		tween(card.root, CARD_SECONDS, { BackgroundColor3 = shade })
		if card.view then
			tween(card.view, CARD_SECONDS, { ImageColor3 = shade })
		end
		if card.render then
			tween(card.render, CARD_SECONDS, { ImageColor3 = shade })
		end
		if card.rays then
			tween(card.rays, CARD_SECONDS, { ImageTransparency = if raised then RAYS_HOVER else RAYS_REST })
		end
		local rest = card.outlineRest
		if card.outline then
			tween(card.outline, CARD_SECONDS, {
				Thickness = if raised then OUTLINE_HOVER else rest.thickness,
				Color = if raised then WHITE else rest.color,
			})
		end
		setTap(card, raised and not pickedCard)
	end
end

-- What the reel flicks through: a weapon's name, and its rarity in that rarity's text style.
local function showReel(card: Card, weapon: WeaponConfig.Weapon)
	local rarity = rarityOf(weapon)
	setText(card.title, string.upper(weapon.name))
	if card.rarity then
		card.rarity.Text = string.upper(rarity.name)
		TextStyle.Apply(card.rarity, weapon.rarity)
	end
	if card.tint then
		card.tint.Color = ColorSequence.new(rarity.color:Lerp(WHITE, TINT_TOP), rarity.color:Lerp(BLACK, TINT_BOTTOM))
	end
end

-- A weapon with a render shows the picture; its spinning 3D model is the fallback.
local function showModel(card: Card, weaponId: string?)
	if card.spin then
		card.spin:Disconnect()
		card.spin = nil
	end
	local image = if weaponId then ImagesConfig.Weapon(weaponId) else ""
	local render = card.render
	local pictured = render ~= nil and image ~= ""
	if render then
		render.Visible = pictured
		if pictured then
			IconArt.Apply(render, image)
		end
	end
	local view = card.view
	local levels = Loader.WeaponLevelsController
	local level = if weaponId and levels then levels:GetLevel(weaponId) else nil
	local shown = if pictured then nil else weaponId
	local model = if view then WeaponView.Fill(view, shown, VIEW_DISTANCE, VIEW_YAW, level) else nil
	if view then
		view.Visible = model ~= nil
	end
	if card.icon then
		card.icon.Visible = model == nil and not pictured
	end
	if model then
		card.spin = WeaponView.Spin(model)
	end
end

local function paintCard(card: Card, weapon: WeaponConfig.Weapon)
	showReel(card, weapon)
	local levels = Loader.WeaponLevelsController
	local level = if levels then levels:GetLevel(weapon.id) else 1
	local stats = WeaponView.Stats(weapon, level)
	for index, label in card.numbers do
		local shown = stats[index]
		local value = if shown then shown.value else ""
		setText(label, if weapon.ammo == nil and index == 3 then UNLIMITED_TEXT else value)
	end
	showModel(card, weapon.id)
end

-- Before the reel spins the card shows its crate rattling, with no numbers and no model.
local function blankCard(card: Card)
	showModel(card, nil)
	for _, label in card.numbers do
		setText(label, ROLLING_TEXT)
	end
end

local function landCard(card: Card, index: number)
	rolling[index] = nil
	local current = offer
	local weapon = current and WeaponConfig.Weapons[current.choices[index] or ""]
	if weapon then
		paintCard(card, weapon)
	end
	card.scale.Scale = LAND_POP
	tween(card.scale, LAND_SECONDS, { Scale = cardTarget(index) }, Enum.EasingStyle.Back)
	if card.icon then
		card.icon.Rotation = 0
	end
	local pops: { UIScale? } = { card.viewScale, card.renderScale }
	for _, pop in pops do
		if pop then
			pop.Scale = LAND_MODEL_POP
			tween(pop, LAND_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end
	end
	Sfx.Play("UI_Pop")
end

-- The last card to land ticks for the whole reel, so the sound runs until every card has stopped.
local function rollCard(card: Card, index: number, token: number, landAt: number, ticks: boolean)
	local started = os.clock()
	local last = 0
	local rattle = 1
	blankCard(card)
	while token == dealToken do
		local now = os.clock()
		if now >= landAt then
			landCard(card, index)
			return
		end
		local pick = math.random(#reel)
		if pick == last then
			pick = pick % #reel + 1
		end
		last = pick
		showReel(card, reel[pick])
		rattle = -rattle
		if card.icon then
			card.icon.Rotation = rattle * ROLL_RATTLE
		end
		if ticks then
			Sfx.Play("UI_Hover")
		end
		local progress = (now - started) / math.max(0.001, landAt - started)
		task.wait(ROLL_FAST + (ROLL_SLOW - ROLL_FAST) * progress * progress)
	end
end

local function dealCards(v: View)
	dealToken += 1
	local token = dealToken
	local lastCard = 0
	for index, card in v.cards do
		if card.root.Visible then
			lastCard = index
		end
	end
	if #reel == 0 then
		return
	end
	for index, card in v.cards do
		if not card.root.Visible then
			continue
		end
		local dealAt = DEAL_DELAY + (index - 1) * DEAL_STEP
		card.scale.Scale = 0
		card.root.Position = card.home
		card.root.Rotation = if index % 2 == 0 then DEAL_TILT else -DEAL_TILT
		rolling[index] = true
		task.delay(dealAt, function()
			if dealToken ~= token then
				return
			end
			tween(card.scale, DEAL_SECONDS, { Scale = cardTarget(index) }, Enum.EasingStyle.Back)
			tween(card.root, DEAL_SECONDS, { Rotation = 0 }, Enum.EasingStyle.Back)
		end)
		local landAt = os.clock() + dealAt + ROLL_SECONDS + (index - 1) * ROLL_STEP
		task.spawn(rollCard, card, index, token, landAt, index == lastCard)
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
		setText(label, if v.timer then tostring(seconds) else `{TITLE_TEXT}  {seconds}`)
		if ticking then
			UiMotion.Pop(label, WARN_POP)
			Sfx.Play("Timer_Tick")
		end
	end
	if v.reroll then
		setDimmed(v.reroll, not current.canReroll or shortOfMedals(current))
	end
	if v.rerollRobux then
		setDimmed(v.rerollRobux, not current.canReroll)
	end
	if v.all then
		setDimmed(v.all, not current.allOpen)
	end
	paintCosts(current, v)
end

local function paint()
	local current, v = offer, view
	if not current or not v then
		return
	end
	for index, card in v.cards do
		local weapon = WeaponConfig.Weapons[current.choices[index] or ""]
		card.root.Visible = weapon ~= nil
		if weapon and not rolling[index] then
			paintCard(card, weapon)
		end
	end
	paintCosts(current, v)
	if v.allHolder then
		v.allHolder.Visible = current.allOpen
	end
	if v.rerollHolder then
		v.rerollHolder.Visible = not current.intro
	end
	if v.rerollRobuxHolder then
		v.rerollRobuxHolder.Visible = not current.intro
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
		card.root.Position = card.home
		card.root.Rotation = 0
		if card.icon then
			card.icon.Rotation = 0
		end
		local pops: { UIScale? } = { card.viewScale, card.renderScale }
		for _, pop in pops do
			if pop then
				pop.Scale = 1
			end
		end
		card.root.BackgroundColor3 = WHITE
		if card.view then
			card.view.ImageColor3 = WHITE
		end
		if card.render then
			card.render.ImageColor3 = WHITE
		end
		if card.rays then
			card.rays.ImageTransparency = RAYS_REST
		end
		if card.outline then
			card.outline.Thickness = card.outlineRest.thickness
			card.outline.Color = card.outlineRest.color
		end
		setTap(card, false)
	end
end

local function stopModels(v: View)
	for _, card in v.cards do
		if card.spin then
			card.spin:Disconnect()
			card.spin = nil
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
	dealToken += 1
	table.clear(rolling)
	local token = motionToken
	Sfx.Play("UI_Close")
	local style, direction = Enum.EasingStyle.Quad, Enum.EasingDirection.In
	tween(v.pop, CLOSE_SECONDS, { Scale = v.popBase * CLOSE_TO }, style, direction)
	tween(v.root, CLOSE_SECONDS, { Position = v.rootHome + CLOSE_DROP }, style, direction)
	tween(v.fade, CLOSE_SECONDS, { Value = 0 }, style, direction)
	if v.shade then
		tween(v.shade, CLOSE_SECONDS, { BackgroundTransparency = 1 }, style, direction)
	end
	task.delay(CLOSE_SECONDS, function()
		if motionToken ~= token then
			return
		end
		v.root.Visible = false
		if v.shade then
			v.shade.Visible = false
		end
		pickedCard = nil
		stopModels(v)
		resetPose(v)
	end)
end

local function slideIn(target: GuiObject?, home: UDim2, from: UDim2, delay: number, token: number)
	if not target then
		return
	end
	target.Position = home + from
	task.delay(delay, function()
		if motionToken == token then
			tween(target, PART_SECONDS, { Position = home }, Enum.EasingStyle.Back)
		end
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
	if v.shade then
		v.shade.BackgroundTransparency = 1
		v.shade.Visible = true
		tween(v.shade, FADE_IN_SECONDS, { BackgroundTransparency = v.shadeRest })
	end
	tween(v.fade, FADE_IN_SECONDS, { Value = 1 })
	tween(v.pop, OPEN_SECONDS, { Scale = v.popBase }, Enum.EasingStyle.Quint)
	tween(v.root, OPEN_SECONDS, { Position = v.rootHome }, Enum.EasingStyle.Quint)
	slideIn(v.header, v.headerHome, TITLE_DROP, TITLE_DELAY, motionToken)
	slideIn(v.buttons, v.buttonsHome, BUTTONS_RISE, BUTTONS_DELAY, motionToken)
	dealCards(v)
	openJanitor:Add(RunService.Heartbeat:Connect(paintTimer))
	setPrompt(v, true)
	openJanitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		local turn = RAYS_SPEED * dt
		local now = os.clock()
		if v.rays then
			v.rays.Rotation = (v.rays.Rotation + turn) % 360
		end
		local focus = pickedCard or hoveredCard
		for index, card in v.cards do
			local held = focus == index
			if card.rays then
				card.rays.Rotation = (card.rays.Rotation - turn * (if held then RAYS_FOCUS_SPEED else 1)) % 360
			end
			if not rolling[index] then
				card.root.Rotation = if held then 0 else math.sin(now * SWAY_SPEED + index * 2) * SWAY_DEGREES
			end
		end
		if v.promptPulse then
			v.promptPulse.Scale = 1 + PROMPT_PULSE * math.sin(now * PROMPT_SPEED)
		end
	end))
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
	if busy or not weaponId or rolling[index] then
		return
	end
	busy = true
	pickedCard = index
	settleCards()
	local v = view
	local card = v and v.cards[index]
	if v and card then
		setPrompt(v, false)
		card.root.Rotation = 0
		card.scale.Scale = PICK_PUNCH
		tween(card.scale, PICK_PUNCH_SECONDS + CARD_SECONDS, { Scale = CARD_PICKED }, Enum.EasingStyle.Back)
		local outline = card.outline
		if outline then
			outline.Thickness = PICK_FLARE
			tween(outline, PICK_FLARE_SECONDS, { Thickness = OUTLINE_HOVER })
		end
	end
	Sfx.Play("Weapon_ConfirmedSelected")
	DraftPick:Fire({ weaponId = weaponId })
	-- The picked card is the weapon the player fires next, so it is selected at once.
	ArenaContext.weaponId = weaponId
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
	if not current.canReroll then
		if v.reroll then
			refuse(v.reroll)
		end
		return
	end
	if shortOfMedals(current) then
		if v.reroll then
			refuse(v.reroll)
		end
		return
	end
	busy = true
	DraftReroll:Fire({})
end

-- A Robux buy: the server delivers it on the receipt, so the roll stays usable while the prompt is up.
local function rerollWithRobux()
	local current, v = offer, view
	if busy or not current or not v then
		return
	end
	if not current.canReroll then
		if v.rerollRobux then
			refuse(v.rerollRobux)
		end
		return
	end
	PromptProduct:Fire({ kind = "draft", action = "reroll" })
end

local function takeAll()
	local current, v = offer, view
	if busy or not current or not v then
		return
	end
	if not current.allOpen then
		if v.all then
			refuse(v.all)
		end
		return
	end
	-- A Robux buy: the server delivers it on the receipt, so the roll stays usable while the prompt is up.
	PromptProduct:Fire({ kind = "draft", action = "all" })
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
		log:WarnOnce(`{GUI_NAME}/{ROOT_NAME}`, "%s/%s is missing; the weapon draft is not shown", GUI_NAME, ROOT_NAME)
		return
	end
	root.Visible = false

	local container = root:FindFirstChild("Cards_container", true)
	local cards: { Card } = {}
	for _, name in CARD_NAMES do
		local item = guiAt(container, name)
		if not item then
			log:WarnOnce(
				`Cards_container/{name}`,
				"%s/%s/Background/Cards_container/%s is missing; the draft offers one card fewer",
				GUI_NAME,
				ROOT_NAME,
				name
			)
			continue
		end
		-- The weapon's picture (rays, model or render, crate) sits in `art`; the card itself is only a hit area.
		local art = item:FindFirstChild("art")
		local picture = if art and art:IsA("GuiObject") then art else nil
		local weaponView = item:FindFirstChild("weapon_view", true)
		local renderFound = item:FindFirstChild("weapon_icon", true)
		local render = if renderFound and renderFound:IsA("ImageLabel") then renderFound else nil
		local modelView = if weaponView and weaponView:IsA("ViewportFrame") then weaponView else nil
		local rays = picture and picture:FindFirstChild("rays")
		local tint = item:FindFirstChild("rarity_tint")
		local outline = item:FindFirstChild("card_stroke")
		local outlineStroke = if outline and outline:IsA("UIStroke") then outline else nil
		local card: Card = {
			root = item,
			home = item.Position,
			scale = (scaleOf(item)),
			icon = guiAt(picture, "crate_icon"),
			view = modelView,
			viewScale = if modelView then (scaleOf(modelView)) else nil,
			render = render,
			renderScale = if render then (scaleOf(render)) else nil,
			rays = if rays and rays:IsA("ImageLabel") then rays else nil,
			tint = if tint and tint:IsA("UIGradient") then tint else nil,
			outline = outlineStroke,
			outlineRest = {
				thickness = if outlineStroke then outlineStroke.Thickness else 0,
				color = if outlineStroke then outlineStroke.Color else BLACK,
			},
			tap = textAt(item, "tap_text"),
			title = textAt(item, "name_text"),
			rarity = textAt(item, "rarity_text"),
			numbers = { textAt(item, "damage_value"), textAt(item, "radius_value"), textAt(item, "ammo_value") },
		}
		setTap(card, false)
		showModel(card, nil)
		table.insert(cards, card)
		bindCard(card, #cards)
	end

	local buttons = guiAt(root, "Buttons_Container")
	local rerollHolder = guiAt(buttons, "reroll_background")
	local rerollRobuxHolder = guiAt(buttons, "reroll_robux_background")
	local allHolder = guiAt(buttons, "all_background")
	local rerollButton = guiAt(rerollHolder, "reroll_button")
	local rerollRobuxButton = guiAt(rerollRobuxHolder, "reroll_robux_button")
	local allButton = guiAt(allHolder, "all_button")
	if rerollButton then
		bindButton(rerollButton, reroll)
	end
	if rerollRobuxButton then
		bindButton(rerollRobuxButton, rerollWithRobux)
	end
	if allButton then
		bindButton(allButton, takeAll)
	end

	local title = textAt(root, "title_text")
	local timer = textAt(root, "timer_text")
	-- The title sits on its own plate with the countdown beside it; the plate moves as one piece.
	local header: GuiObject? = guiAt(root, "title_plate") or title
	if title and timer then
		setText(title, TITLE_TEXT)
	end
	local prompt = textAt(root, "pick_prompt")
	local pop, popBase = scaleOf(root)
	local fade = guiJanitor:Add(Instance.new("NumberValue"))
	fade.Value = 1
	guiJanitor:Add(fade.Changed:Connect(paintFade))
	local groups = {}
	for _, group in { rerollButton, rerollRobuxButton, allButton } do
		if group then
			table.insert(groups, group)
		end
	end
	local shade = gui:FindFirstChild("shade")
	local shadeObject = if shade and shade:IsA("GuiObject") then shade else nil
	if shadeObject then
		shadeObject.Visible = false
	end
	view = {
		root = root,
		rootHome = root.Position,
		shade = shadeObject,
		shadeRest = if shadeObject then shadeObject.BackgroundTransparency else 1,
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
		rays = guiAt(root:FindFirstChild("Background"), "Bk_icon"),
		reroll = rerollButton,
		rerollHolder = rerollHolder,
		rerollCost = textAt(rerollHolder, "cost_text"),
		rerollRobux = rerollRobuxButton,
		rerollRobuxHolder = rerollRobuxHolder,
		rerollRobuxCost = textAt(rerollRobuxHolder, "cost_text"),
		all = allButton,
		allHolder = allHolder,
		allCost = textAt(allHolder, "cost_text"),
		prompt = prompt,
		promptPulse = if prompt then prompt:FindFirstChildOfClass("UIScale") else nil,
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
		freeRerolls = if type(data.freeRerolls) == "number" then data.freeRerolls else 0,
		canReroll = data.canReroll == true,
		allOpen = data.allOpen == true,
		endsAt = data.endsAt,
		intro = data.intro == true,
	}
end

local function sameChoices(a: Offer?, b: Offer): boolean
	return a ~= nil and table.concat(a.choices, ",") == table.concat(b.choices, ",")
end

function DraftController:Init()
	for _, weapon in WeaponConfig.Weapons do
		table.insert(reel, weapon)
	end
end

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
