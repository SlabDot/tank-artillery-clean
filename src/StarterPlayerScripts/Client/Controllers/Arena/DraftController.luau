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
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local HudWeapons = require(script.Parent:WaitForChild("Hud"):WaitForChild("HudWeapons"))
local WeaponView = require(script.Parent.Parent:WaitForChild("Shop"):WaitForChild("WeaponView"))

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
local STAT_SECONDS = 0.45
local STAT_MIN = 0.04
local VIEW_DISTANCE = 2.4
local VIEW_YAW = math.rad(-20)

-- A hovered card lifts, grows and takes a white outline; the others sink into a darker shade of their rarity.
local CARD_SECONDS = 0.16
local CARD_HOVER = 1.06
local CARD_PRESS = 0.97
local CARD_PICKED = 1.1
local CARD_DROPPED = 0.9
local CARD_LIFT = UDim2.fromScale(0, -0.035)
local CARD_DIM = 0.35
local STROKE_HOVER = 4
local STROKE_HOVER_COLOR = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local BUTTON_HOVER = 1.06
local BUTTON_PRESS = 0.93

local WARN_SECONDS = 3
local WARN_POP = 1.15

type Stat = { fill: GuiObject, value: TextLabel? }

type Card = {
	root: GuiObject,
	home: UDim2,
	art: ImageLabel?,
	scale: UIScale,
	icon: GuiObject?,
	view: ViewportFrame?,
	viewScale: UIScale?,
	render: ImageLabel?,
	renderScale: UIScale?,
	stroke: UIStroke?,
	strokeRest: { thickness: number, color: Color3 },
	rays: GuiObject?,
	title: TextLabel?,
	rarity: TextLabel?,
	level: TextLabel?,
	description: TextLabel?,
	stats: { Stat },
	tint: Color3,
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

local function cardColor(card: Card, index: number): Color3
	local focus = pickedCard or hoveredCard
	return if focus == nil or focus == index then card.tint else card.tint:Lerp(BLACK, CARD_DIM)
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
		if card.art then
			tween(card.art, CARD_SECONDS, { ImageColor3 = cardColor(card, index) })
		end
		local rest = card.strokeRest
		if card.stroke then
			tween(card.stroke, CARD_SECONDS, {
				Thickness = if raised then STROKE_HOVER else rest.thickness,
				Color = if raised then STROKE_HOVER_COLOR else rest.color,
			})
		end
	end
end

local function setTint(card: Card, color: Color3)
	card.tint = color
	if card.art then
		card.art.ImageColor3 = color
	end
	if card.rarity then
		card.rarity.TextColor3 = color
	end
end

-- What the reel flicks through: a weapon's name and rarity on its rarity's colour.
local function showReel(card: Card, weapon: WeaponConfig.Weapon)
	local rarity = rarityOf(weapon)
	if card.title then
		card.title.Text = string.upper(weapon.name)
	end
	if card.rarity then
		card.rarity.Text = string.upper(rarity.name)
	end
	setTint(card, rarity.color)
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
			render.Image = image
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
	if card.level then
		card.level.Text = `LV {level}`
	end
	local stats = WeaponView.Stats(weapon, level)
	for index, stat in card.stats do
		local shown = stats[index]
		if shown then
			local width = math.clamp(shown.fraction, STAT_MIN, 1)
			tween(stat.fill, STAT_SECONDS, { Size = UDim2.fromScale(width, 1) }, Enum.EasingStyle.Back)
			if stat.value then
				stat.value.Text = shown.value
			end
		end
	end
	if card.description then
		local shots = weapon.ammo or 1
		card.description.Text = `{shots} shot{if shots == 1 then "" else "s"} · {weapon.blurb}`
	end
	showModel(card, weapon.id)
end

-- Before the reel spins the card shows its crate rattling, with empty bars and no model.
local function blankCard(card: Card)
	showModel(card, nil)
	for _, stat in card.stats do
		stat.fill.Size = UDim2.fromScale(0, 1)
		if stat.value then
			stat.value.Text = ""
		end
	end
	if card.level then
		card.level.Text = ""
	end
	if card.description then
		card.description.Text = ROLLING_TEXT
	end
end

local function landCard(card: Card, index: number)
	rolling[index] = nil
	local current = offer
	local weapon = current and WeaponConfig.Weapons[current.choices[index] or ""]
	if weapon then
		paintCard(card, weapon)
	end
	if card.art then
		card.art.ImageColor3 = cardColor(card, index)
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
		if weapon and not rolling[index] then
			paintCard(card, weapon)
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
		if card.stroke then
			card.stroke.Thickness = card.strokeRest.thickness
			card.stroke.Color = card.strokeRest.color
		end
		setTint(card, card.tint)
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
	openJanitor:Add(RunService.Heartbeat:Connect(function(dt: number)
		local turn = RAYS_SPEED * dt
		if v.rays then
			v.rays.Rotation = (v.rays.Rotation + turn) % 360
		end
		for _, card in v.cards do
			if card.rays then
				card.rays.Rotation = (card.rays.Rotation - turn) % 360
			end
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
		-- The weapon's picture (its tinted art, sunburst, model and level tab) sits in `art` on the card's dark panel.
		local art = item:FindFirstChild("art")
		local picture = if art and art:IsA("ImageLabel") then art else nil
		local weaponView = item:FindFirstChild("weapon_view", true)
		local renderFound = item:FindFirstChild("weapon_icon", true)
		local render = if renderFound and renderFound:IsA("ImageLabel") then renderFound else nil
		local modelView = if weaponView and weaponView:IsA("ViewportFrame") then weaponView else nil
		local found = item:FindFirstChild("hover_stroke")
		local stroke = if found and found:IsA("UIStroke") then found else nil
		local stats: { Stat } = {}
		for _, statName in { "damage_stat", "radius_stat" } do
			local row = item:FindFirstChild(statName, true)
			local fill = row and row:FindFirstChild("fill", true)
			if fill and fill:IsA("GuiObject") then
				table.insert(stats, { fill = fill, value = textAt(row, "value_text") })
			end
		end
		local card: Card = {
			root = item,
			home = item.Position,
			art = picture,
			scale = (scaleOf(item)),
			icon = guiAt(picture, "crate_icon"),
			view = modelView,
			viewScale = if modelView then (scaleOf(modelView)) else nil,
			render = render,
			renderScale = if render then (scaleOf(render)) else nil,
			stroke = stroke,
			strokeRest = {
				thickness = if stroke then stroke.Thickness else 0,
				color = if stroke then stroke.Color else BLACK,
			},
			rays = guiAt(picture, "rays"),
			title = textAt(item, "name_text"),
			rarity = textAt(item, "rarity_text"),
			level = textAt(item, "level_text"),
			description = textAt(item, "description_text"),
			stats = stats,
			tint = if picture then picture.ImageColor3 else Color3.new(1, 1, 1),
		}
		showModel(card, nil)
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
