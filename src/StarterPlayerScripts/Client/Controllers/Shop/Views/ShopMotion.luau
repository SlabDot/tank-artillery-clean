--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)
local UiMotion = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("UiMotion"))
local OnScreen = require(script.Parent.Parent.Parent:WaitForChild("Core"):WaitForChild("Ui"):WaitForChild("OnScreen"))

local GLOW_DEGREES_PER_SECOND = 20
local CRATE_SWAY_DEGREES = 4
local CRATE_SWAY_SPEED = 2.2
local VIEW_CHECK_SECONDS = 0.25
local CARD_HOVER = 1.05
local CARD_PRESS = 0.97
local BUTTON_HOVER = 1.06
local BUTTON_PRESS = 0.93
-- The pointer right on the buy button pops it further and tilts it, so the button itself answers.
local BUTTON_AIM = 1.14
local BUTTON_AIM_TILT = -3
local SWAP_OUT_SECONDS = 0.14
local SWAP_IN_SECONDS = 0.3
local SWAP_TILT = 12
local LIFT_SECONDS = 0.14
local PRESS_SECONDS = 0.08
local RING_NAME = "HoverRing"
local RING_COLOR = Color3.fromRGB(255, 244, 200)
local RING_THICKNESS = 3
local RING_SHOWN = 0.1
local RING_CORNER = UDim.new(0.07, 0)
local GLOW_HOVER = 0.05
local GLOW_BASE_ATTRIBUTE = "HoverBase"
-- UiMotion.Buttons skips buttons carrying this, so a card's buttons only move with their card.
local BOUND_ATTRIBUTE = "UiMotion"
local HIT_BUTTON = "hit_button"
local DROPS_DELAY = 0.15
local DROPS_ROW_STEP = 0.08
local HIGHLIGHT_POP = 1.08
local HIGHLIGHT_FLASH_SECONDS = 0.25
local GLOWS = { card_glow = true, crate_glow = true }
local CARDS = { Weapon_image = true, explosion_card = true, offer_card = true }

local ShopMotion = {}

local rests: { [GuiObject]: () -> () } = setmetatable({} :: any, { __mode = "k" })

local function isCard(item: Instance): boolean
	return CARDS[item.Name] == true
		or string.match(item.Name, "^bundle_%d+$") ~= nil
		or string.match(item.Name, "^day_%d+$") ~= nil
end

local function tween(target: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle?)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(target, info, props):Play()
end

-- Clones of a bound card carry its modifiers, so they are reused rather than doubled.
local function scaleOf(item: GuiObject, name: string): UIScale
	local scale = item:FindFirstChildOfClass("UIScale")
	if not scale then
		local created = Instance.new("UIScale")
		created.Name = name
		created.Parent = item
		scale = created
	end
	local found = scale :: UIScale
	found.Scale = 1
	return found
end

local function ringOf(card: GuiObject): UIStroke
	local existing = card:FindFirstChild(RING_NAME)
	local ring = if existing and existing:IsA("UIStroke") then existing else Instance.new("UIStroke")
	ring.Name = RING_NAME
	ring.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ring.Color = RING_COLOR
	ring.Thickness = RING_THICKNESS
	ring.Transparency = 1
	ring.Parent = card
	if not card:FindFirstChildOfClass("UICorner") then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = RING_CORNER
		corner.Parent = card
	end
	return ring
end

local function glowOf(card: GuiObject): (ImageLabel?, number)
	local glow = card:FindFirstChild("card_glow")
	if not glow or not glow:IsA("ImageLabel") then
		return nil, 1
	end
	local base = glow:GetAttribute(GLOW_BASE_ATTRIBUTE)
	if type(base) ~= "number" then
		base = glow.ImageTransparency
		glow:SetAttribute(GLOW_BASE_ATTRIBUTE, base)
	end
	glow.ImageTransparency = base :: number
	return glow, base :: number
end

-- The card's hit area covers its buttons, so whether the pointer is on a button is worked out from its position.
local function pointerOn(target: GuiObject): boolean
	local screen = target:FindFirstAncestorOfClass("ScreenGui")
	local mouse = UserInputService:GetMouseLocation()
	if not (screen and screen.IgnoreGuiInset) then
		mouse -= GuiService:GetGuiInset()
	end
	local from, size = target.AbsolutePosition, target.AbsoluteSize
	return mouse.X >= from.X and mouse.X <= from.X + size.X and mouse.Y >= from.Y and mouse.Y <= from.Y + size.Y
end

local function isPress(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- The card and its buttons react as one: it lifts and rings, its buy button grows, and a press squashes both.
-- The card sits in a UIGridLayout cell, so its scale never pushes its neighbours.
local function bindCard(card: GuiObject)
	if rests[card] then
		return
	end
	local scale = scaleOf(card, "Motion")
	local ring = ringOf(card)
	local glow, glowBase = glowOf(card)
	local sources: { GuiObject } = { card }
	local buttons: { UIScale } = {}
	local buttonOf: { [UIScale]: GuiButton } = {}
	for _, item in card:GetChildren() do
		if item:IsA("GuiButton") then
			item:SetAttribute(BOUND_ATTRIBUTE, true)
			item.AutoButtonColor = false
			table.insert(sources, item)
			if item.Name ~= HIT_BUTTON then
				local press = scaleOf(item, "Press")
				table.insert(buttons, press)
				buttonOf[press] = item
			end
		end
	end
	-- A card whose buttons are all switched off (owned, claimed) stays still.
	local function live(): boolean
		for _, source in sources do
			if source:IsA("GuiButton") and source.Interactable then
				return true
			end
		end
		return false
	end
	local pointers: { [Instance]: boolean } = {}
	local selections: { [Instance]: boolean } = {}
	local hovered, pressed = false, false
	local aimed: GuiButton? = nil
	local function settle()
		local seconds = if pressed then PRESS_SECONDS else LIFT_SECONDS
		local style = if pressed then Enum.EasingStyle.Quad else Enum.EasingStyle.Back
		tween(scale, seconds, { Scale = if pressed then CARD_PRESS elseif hovered then CARD_HOVER else 1 }, style)
		for _, button in buttons do
			local onIt = hovered and buttonOf[button] == aimed
			local target = if pressed then BUTTON_PRESS elseif onIt then BUTTON_AIM elseif hovered then BUTTON_HOVER else 1
			tween(button, seconds, { Scale = target }, style)
			tween(buttonOf[button], LIFT_SECONDS, { Rotation = if onIt and not pressed then BUTTON_AIM_TILT else 0 }, style)
		end
		tween(ring, LIFT_SECONDS, { Transparency = if hovered then RING_SHOWN else 1 })
		if glow then
			tween(glow, LIFT_SECONDS, { ImageTransparency = if hovered then GLOW_HOVER else glowBase })
		end
	end
	local function refresh()
		local now = (next(pointers) ~= nil or next(selections) ~= nil) and live()
		if now == hovered then
			return
		end
		hovered = now
		pressed = pressed and now
		if not now then
			aimed = nil
		end
		if now then
			Sfx.Play("UI_Hover")
		end
		settle()
	end
	-- Leaving one part of the card often comes just before entering another; waiting a beat keeps that one hover.
	local function leave(set: { [Instance]: boolean }, source: Instance)
		set[source] = nil
		task.defer(refresh)
	end
	local function aim()
		local found: GuiButton? = nil
		if hovered then
			for _, button in buttons do
				local target = buttonOf[button]
				if target.Visible and pointerOn(target) then
					found = target
				end
			end
		end
		if found ~= aimed then
			aimed = found
			settle()
		end
	end
	local function press(down: boolean)
		if pressed == down or (down and not live()) then
			return
		end
		pressed = down
		settle()
	end
	for _, source in sources do
		if source:IsA("GuiButton") then
			source:GetPropertyChangedSignal("Interactable"):Connect(refresh)
		end
		source.MouseEnter:Connect(function()
			pointers[source] = true
			refresh()
			aim()
		end)
		source.MouseMoved:Connect(aim)
		source.MouseLeave:Connect(function()
			leave(pointers, source)
		end)
		source.SelectionGained:Connect(function()
			selections[source] = true
			refresh()
		end)
		source.SelectionLost:Connect(function()
			leave(selections, source)
		end)
		source.InputBegan:Connect(function(input)
			if isPress(input) then
				press(true)
			end
		end)
		source.InputEnded:Connect(function(input)
			if isPress(input) then
				press(false)
			end
		end)
	end
	local function rest()
		table.clear(pointers)
		table.clear(selections)
		hovered, pressed, aimed = false, false, nil
		scale.Scale = 1
		for _, button in buttons do
			button.Scale = 1
			buttonOf[button].Rotation = 0
		end
		ring.Transparency = 1
		if glow then
			glow.ImageTransparency = glowBase
		end
	end
	rests[card] = rest
	card:GetPropertyChangedSignal("Visible"):Connect(function()
		if not card.Visible then
			rest()
		end
	end)
	card.Destroying:Connect(function()
		rests[card] = nil
	end)
end

-- Cards cloned in later (skins) are bound too. Crate drop cards are not clickable, so they never lift.
function ShopMotion.Cards(list: Instance)
	local function bind(item: Instance)
		if isCard(item) and item:IsA("GuiObject") then
			bindCard(item)
		end
	end
	for _, item in list:GetDescendants() do
		bind(item)
	end
	list.DescendantAdded:Connect(bind)
end

-- A closing shop gets no MouseLeave, so its cards are put back at rest.
function ShopMotion.Rest()
	for _, rest in rests do
		rest()
	end
end

-- A crate's drop card flips to another drop: it tips away and shrinks, `paint` swaps its contents unseen,
-- then it springs back the other way.
function ShopMotion.SwapDrop(card: GuiObject, paint: () -> ())
	local scale = card:FindFirstChildOfClass("UIScale") or scaleOf(card, "Swap")
	local out = TweenInfo.new(SWAP_OUT_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	local shrink = TweenService:Create(scale, out, { Scale = 0 })
	TweenService:Create(card, out, { Rotation = SWAP_TILT }):Play()
	shrink.Completed:Once(function()
		paint()
		card.Rotation = -SWAP_TILT
		local back = TweenInfo.new(SWAP_IN_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		TweenService:Create(scale, back, { Scale = 1 }):Play()
		TweenService:Create(card, back, { Rotation = 0 }):Play()
	end)
	shrink:Play()
end

-- Draws the eye to a card or row the shop just scrolled to: it pops, and a card's hover ring flashes twice.
function ShopMotion.Highlight(target: GuiObject, delay: number?)
	task.delay(delay or 0, function()
		UiMotion.Pop(target, HIGHLIGHT_POP)
		local ring = target:FindFirstChild(RING_NAME)
		if ring and ring:IsA("UIStroke") then
			ring.Transparency = 1
			local info = TweenInfo.new(HIGHLIGHT_FLASH_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, 1, true)
			TweenService:Create(ring, info, { Transparency = 0 }):Play()
		end
	end)
end

-- Glows turn and crates sway while the shop is open. Returns the stop function.
function ShopMotion.Idle(list: Instance): () -> ()
	local glows, crates = {}, {}
	for _, item in list:GetDescendants() do
		if GLOWS[item.Name] and item:IsA("GuiObject") then
			table.insert(glows, item)
		elseif item.Name == "crate_icon" and item:IsA("GuiObject") then
			table.insert(crates, item)
		end
	end
	-- Only the ones in view move: a long shop holds dozens scrolled out of sight.
	local shownGlows, shownCrates = {}, {}
	local stopGlows = OnScreen.Track(glows, shownGlows, VIEW_CHECK_SECONDS)
	local stopCrates = OnScreen.Track(crates, shownCrates, VIEW_CHECK_SECONDS)
	local connection = RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local spin = (now * GLOW_DEGREES_PER_SECOND) % 360
		for _, glow in shownGlows do
			glow.Rotation = spin
		end
		for index, crate in shownCrates do
			crate.Rotation = math.sin(now * CRATE_SWAY_SPEED + index) * CRATE_SWAY_DEGREES
		end
	end)
	return function()
		connection:Disconnect()
		stopGlows()
		stopCrates()
	end
end

-- The tabs drop in one after another as the shop opens.
function ShopMotion.Tabs(tabs: { GuiObject })
	local ordered = table.clone(tabs)
	table.sort(ordered, function(a, b)
		return a.AbsolutePosition.X < b.AbsolutePosition.X
	end)
	UiMotion.Stagger(ordered)
end

-- The crates' drop cards deal in left to right, a row after the sections cascade in.
function ShopMotion.Drops(list: Instance)
	local rows = {}
	for _, row in list:GetChildren() do
		local drops = row:FindFirstChild("drops")
		if row:IsA("GuiObject") and row.Visible and drops then
			table.insert(rows, { row = row, drops = drops })
		end
	end
	table.sort(rows, function(a, b)
		return a.row.LayoutOrder < b.row.LayoutOrder
	end)
	for index, entry in rows do
		local cards = {}
		for _, card in entry.drops:GetChildren() do
			if card.Name == "drop_card" and card:IsA("GuiObject") and card.Visible then
				table.insert(cards, card)
			end
		end
		table.sort(cards, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		task.delay(DROPS_DELAY + (index - 1) * DROPS_ROW_STEP, UiMotion.Stagger, cards)
	end
end

return ShopMotion
