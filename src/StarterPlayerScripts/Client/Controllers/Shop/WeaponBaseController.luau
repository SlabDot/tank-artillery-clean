--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local WeaponLevel = require(ReplicatedStorage.Shared.Util.WeaponLevel)
local CardKit = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("CardKit"))
local LobbyPanels = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaArsenal"))
local WeaponView = require(script.Parent:WaitForChild("WeaponView"))

local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")
local InventoryUpdate = Packet("InventoryUpdate")
local RequestInventory = Packet("RequestInventory")
local UpgradeWeapon = Packet("UpgradeWeapon")
local UpgradeResult = Packet("UpgradeResult")
local PromptProduct = Packet("PromptProduct")

local PANEL_NAME = "WeaponBase"
local GUI_NAME = "LobbyWeaponsAtBase"
local ROOT_NAME = "Weapons_at_Base"
local CARD_MARKER = "weapon_name"
local BAR_NAME = "ProgressBar/barbkg"
local DIM = 0.55
local NEXT_DIM = 0.25
local GAIN_COLOR = "#8CFF5A"
local BLACK = Color3.new(0, 0, 0)
local POP_SCALE = 1.06
local PIP_POP = 1.3
local CARD_POP = 1.08
local NAME_POP = 1.08
local FILL_SECONDS = 0.35
local CARD_DISTANCE = 2.3
local DISPLAY_DISTANCE = 2.6
local CARD_YAW = math.rad(-20)
-- A press that moves further than this is a scroll drag, not a click.
local CLICK_SLOP = 12
-- A dropped reply must not lock the upgrade button for the rest of the session.
local PENDING_TIMEOUT = 4
-- The bar mask's hard edge sits at 0.496, so an Offset of (fraction - 0.496) reveals exactly `fraction` of it.
local BAR_EDGE = 0.496
local BAR_MASK = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.494, 0),
	NumberSequenceKeypoint.new(0.498, 1),
	NumberSequenceKeypoint.new(1, 1),
})

type Info = { title: TextLabel?, number: TextLabel?, mask: UIGradient?, nextMask: UIGradient? }
type Pip = {
	item: GuiObject,
	isPip: boolean,
	colors: { [Instance]: Color3 },
	text: TextLabel?,
	lock: GuiObject?,
}

local WeaponBaseController = {}

local janitor = Janitor.new()
local stripJanitor = Janitor.new()
local spinJanitor = Janitor.new()
local root: GuiObject? = nil
local strip: WeaponView.Strip? = nil
local infoCard: GuiObject? = nil
local parts: { GuiObject } = {}
local cards: { [string]: GuiObject } = {}
local shownList = ""
local starText: TextLabel? = nil
local nameText: TextLabel? = nil
local levelText: TextLabel? = nil
local showcase: GuiObject? = nil
local displayView: ViewportFrame? = nil
local displayIcon: Instance? = nil
local blurbText: TextLabel? = nil
local xpRow: GuiObject? = nil
local xpText: TextLabel? = nil
local xpMask: UIGradient? = nil
local displayModel: string? = nil
local infos: { Info } = {}
local pips: { Pip } = {}
local upgradeButton: GuiButton? = nil
local upgradeText: TextLabel? = nil
local upgradeColor: Color3? = nil
local skipButton: GuiObject? = nil
local skipText: TextLabel? = nil
local selected: string? = nil
local inventoryMedals = 0
local pending = false
local pendingToken = 0

-- Searches the whole subtree, so the authored art can wrap the parts the code fills in.
local function find(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function label(parent: Instance?, name: string): TextLabel?
	local found = find(parent, name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function setText(target: TextLabel?, text: string)
	if target then
		target.Text = text
	end
end

local function colorOf(target: Instance): Color3
	if target:IsA("ImageLabel") or target:IsA("ImageButton") then
		return (target :: any).ImageColor3
	end
	return if target:IsA("GuiObject") then target.BackgroundColor3 else Color3.new(1, 1, 1)
end

local function tint(target: Instance, color: Color3)
	if target:IsA("ImageLabel") or target:IsA("ImageButton") then
		(target :: any).ImageColor3 = color
	elseif target:IsA("GuiObject") then
		target.BackgroundColor3 = color
	end
end

local function byOrder(a: GuiObject, b: GuiObject): boolean
	if a.LayoutOrder ~= b.LayoutOrder then
		return a.LayoutOrder < b.LayoutOrder
	end
	local pa, pb = a.Position, b.Position
	if pa.Y.Scale ~= pb.Y.Scale then
		return pa.Y.Scale < pb.Y.Scale
	end
	if pa.Y.Offset ~= pb.Y.Offset then
		return pa.Y.Offset < pb.Y.Offset
	end
	if pa.X.Scale ~= pb.X.Scale then
		return pa.X.Scale < pb.X.Scale
	end
	return pa.X.Offset < pb.X.Offset
end

local function sortedChildren(parent: Instance?, keep: (Instance) -> boolean): { GuiObject }
	local found: { GuiObject } = {}
	if not parent then
		return found
	end
	for _, child in parent:GetChildren() do
		if child:IsA("GuiObject") and keep(child) then
			table.insert(found, child)
		end
	end
	table.sort(found, byOrder)
	return found
end

local function named(name: string): (Instance) -> boolean
	return function(child: Instance): boolean
		return child.Name == name
	end
end

local function isUnlocked(id: string): boolean
	local weapon = WeaponConfig.Weapons[id]
	if weapon == nil then
		return false
	end
	return (not weapon.paid and weapon.unlockLevel <= ArenaArsenal.level) or ArenaArsenal.unlocked[id] == true
end

local function baseWeapons(): { string }
	local list = {}
	for _, id in ArenaArsenal.Ordered() do
		if isUnlocked(id) then
			table.insert(list, id)
		end
	end
	return list
end

local function levelOf(id: string): number
	return Loader.WeaponLevelsController:GetLevel(id)
end

local function xpOf(id: string): number
	return Loader.WeaponLevelsController:GetXp(id)
end

local function isReady(id: string, level: number): boolean
	local needed = WeaponLevel.XpForNext(level)
	return needed ~= nil and isUnlocked(id) and xpOf(id) >= needed
end

local function medals(): number
	local folder = Players.LocalPlayer:FindFirstChild("PlayerData")
	local value = folder and folder:FindFirstChild("Medals")
	if value and value:IsA("ValueBase") then
		return tonumber((value :: any).Value) or inventoryMedals
	end
	return inventoryMedals
end

local function notify(text: string, kind: string)
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(text, kind)
	end
end

-- Reached levels are lit, the next one is half lit (READY once it can be bought), and the ones after it stay locked.
local function paintPips(id: string, level: number)
	local ready = isReady(id, level)
	local seen = 0
	for _, pip in pips do
		if not pip.isPip then
			pip.item.Visible = seen >= 1 and seen < WeaponUpgradeConfig.MaxLevel
			continue
		end
		seen += 1
		pip.item.Visible = seen <= WeaponUpgradeConfig.MaxLevel
		local isNext = seen == level + 1
		local dim = if seen <= level then 0 elseif isNext and ready then 0 elseif isNext then NEXT_DIM else DIM
		for target, color in pip.colors do
			tint(target, color:Lerp(BLACK, dim))
		end
		if pip.lock then
			pip.lock.Visible = seen > level + 1
		end
		setText(pip.text, if isNext and ready then "READY!" else `LEVEL {seen}`)
	end
end

local function fill(mask: UIGradient?, fraction: number)
	if mask then
		UiMotion.Fill(mask, Vector2.new(math.clamp(fraction, 0, 1) - BAR_EDGE, 0), FILL_SECONDS)
	end
end

-- Until the upgrade is ready the row shows XP progress (and the Robux skip); then it becomes one UPGRADE button.
local function paintUpgrade(id: string, level: number)
	local needed = WeaponLevel.XpForNext(level)
	local ready = isReady(id, level)
	local xp = xpOf(id)
	local button = upgradeButton
	if button then
		button.Visible = ready or needed == nil
		if upgradeColor then
			tint(button, if ready then upgradeColor else upgradeColor:Lerp(BLACK, DIM))
		end
	end
	if not needed then
		setText(upgradeText, "MAX LEVEL")
	else
		setText(upgradeText, if pending then "UPGRADING..." else `UPGRADE TO LVL {level + 1}`)
	end
	if xpRow then
		xpRow.Visible = needed ~= nil and not ready
	end
	if needed then
		setText(xpText, `{Format.Comma(xp)}/{Format.Comma(needed)}`)
		fill(xpMask, xp / needed)
	end
	local step = WeaponUpgradeConfig.Levels[level + 1]
	if skipButton then
		skipButton.Visible = needed ~= nil and not ready and isUnlocked(id) and step ~= nil and step.robux ~= nil
	end
	if step and step.robux then
		setText(skipText, `SKIP {Format.Comma(step.robux)}`)
	end
end

-- While the lobby weapon range plays the selected weapon in the world, the info card drops its spinning model.
local function rangeLive(): boolean
	local range = Loader.WeaponRangeController
	local frame = root
	return frame ~= nil and frame.Visible and range ~= nil and range:Available()
end

local function showRange(id: string): boolean
	local range = Loader.WeaponRangeController
	if not rangeLive() or not range then
		return false
	end
	range:Show(PANEL_NAME, id)
	spinJanitor:Cleanup()
	if displayView and displayModel then
		WeaponView.Fill(displayView, nil, DISPLAY_DISTANCE, 0)
	end
	displayModel = nil
	if showcase then
		showcase.Visible = false
	end
	return true
end

local function showIcon(icon: Instance?, id: string, visible: boolean)
	if not icon or not icon:IsA("ImageLabel") then
		return
	end
	local image = ImagesConfig.Weapon(id)
	if image ~= "" then
		icon.Image = image
	end
	icon.Visible = visible
end

local function showModel(id: string)
	local view = displayView
	if showRange(id) or not view or displayModel == id then
		return
	end
	displayModel = id
	spinJanitor:Cleanup()
	local model = WeaponView.Fill(view, id, DISPLAY_DISTANCE, 0)
	view.Visible = model ~= nil
	showIcon(displayIcon, id, model == nil)
	if showcase then
		showcase.Visible = true
	end
	if model then
		spinJanitor:Add(WeaponView.Spin(model), "Disconnect")
	end
end

local function paintDisplay()
	local id = selected
	local weapon = id and WeaponConfig.Weapons[id]
	if infoCard then
		infoCard.Visible = weapon ~= nil
	end
	if not id or not weapon then
		return
	end
	local level = levelOf(id)
	setText(nameText, string.upper(weapon.name))
	setText(levelText, `LVL {level}/{WeaponUpgradeConfig.MaxLevel}`)
	setText(blurbText, weapon.blurb)
	local upcoming = if WeaponLevel.XpForNext(level) then WeaponView.Stats(weapon, level + 1) else nil
	for index, stat in WeaponView.Stats(weapon, level) do
		local info = infos[index]
		if not info then
			break
		end
		local after = if upcoming then upcoming[index] else nil
		local gain = if after then (tonumber(after.value) or 0) - (tonumber(stat.value) or 0) else 0
		setText(info.title, stat.label)
		setText(info.number, if gain > 0 then `{stat.value} <font color="{GAIN_COLOR}">+{gain}</font>` else stat.value)
		fill(info.mask, stat.fraction)
		fill(info.nextMask, if after then after.fraction else stat.fraction)
	end
	showModel(id)
	paintPips(id, level)
	paintUpgrade(id, level)
end

local function paintCard(card: GuiObject, id: string)
	local weapon = WeaponConfig.Weapons[id]
	local level = levelOf(id)
	setText(label(card, "weapon_name"), string.upper(weapon.name))
	setText(label(card, "weapon_lvl"), if isReady(id, level) then "READY!" else `LV {level}/{WeaponUpgradeConfig.MaxLevel}`)
	tint(card, ArenaArsenal.RarityColor(id))
	local stroke = card:FindFirstChild("select_stroke")
	if stroke and stroke:IsA("UIStroke") then
		stroke.Enabled = id == selected
	end
end

local function paintCards()
	for id, card in cards do
		paintCard(card, id)
	end
end

local function bindCard(card: GuiObject, id: string)
	local view = card:FindFirstChild("weapon_view", true)
	local hasModel = false
	if view and view:IsA("ViewportFrame") then
		-- A weapon with a render shows the picture; its 3D model is the fallback.
		hasModel = ImagesConfig.Weapon(id) == "" and WeaponView.Fill(view, id, CARD_DISTANCE, CARD_YAW) ~= nil
		view.Visible = hasModel
	end
	showIcon(card:FindFirstChild("weapon_icon", true), id, not hasModel)
	local pressedAt: Vector3? = nil
	stripJanitor:Add(card.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			pressedAt = input.Position
		end
	end), "Disconnect")
	stripJanitor:Add(card.InputEnded:Connect(function(input: InputObject)
		local start = pressedAt
		pressedAt = nil
		local kind = input.UserInputType
		local pointer = kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
		if pointer and start and (input.Position - start).Magnitude <= CLICK_SLOP then
			WeaponBaseController:Select(id)
		end
	end), "Disconnect")
end

-- Cards are only rebuilt when the list of weapons changes, so a data refresh while the panel is open (the replies
-- to the requests made on open) repaints them in place instead of flickering the whole strip.
local function fillStrip(list: { string }): boolean
	local layout = strip
	local key = table.concat(list, ",")
	if not layout or key == shownList then
		return false
	end
	stripJanitor:Cleanup()
	table.clear(cards)
	shownList = key
	for index, id in list do
		local card = CardKit.Clone(layout.card, layout.scroller, index, stripJanitor)
		bindCard(card, id)
		cards[id] = card
	end
	return true
end

local function scrollToSelected()
	local layout = strip
	if layout then
		WeaponView.ScrollSoon(layout.scroller, function()
			return if selected then cards[selected] else nil
		end)
	end
end

local function render()
	local frame = root
	if not frame or not frame.Visible then
		return
	end
	local list = baseWeapons()
	if not selected or not table.find(list, selected) then
		selected = list[1]
	end
	setText(starText, Format.Comma(medals()))
	if fillStrip(list) then
		scrollToSelected()
	end
	paintCards()
	paintDisplay()
end

function WeaponBaseController:Select(weaponId: string)
	if not WeaponConfig.Weapons[weaponId] or not isUnlocked(weaponId) or weaponId == selected then
		return
	end
	selected = weaponId
	render()
	local card = cards[weaponId]
	local layout = strip
	if card and layout then
		UiMotion.Pop(card, CARD_POP)
		WeaponView.ScrollTo(layout.scroller, card)
	end
	if nameText then
		UiMotion.Pop(nameText, NAME_POP)
	end
end

function WeaponBaseController:Show(weaponId: string?)
	if weaponId and WeaponConfig.Weapons[weaponId] then
		selected = weaponId
	end
	LobbyPanels.Open(PANEL_NAME)
end

local function cycle(step: number)
	local list = baseWeapons()
	if #list == 0 then
		return
	end
	local index = (selected and table.find(list, selected)) or 1
	WeaponBaseController:Select(list[(index - 1 + step) % #list + 1])
end

local function onUpgrade()
	local id = selected
	if not id or pending then
		return
	end
	local needed = WeaponLevel.XpForNext(levelOf(id))
	if not needed then
		return
	end
	local xp = xpOf(id)
	if xp < needed then
		notify(`Needs {Format.Comma(needed - xp)} more XP. Deal damage with it in matches.`, "error")
		if upgradeButton then
			UiMotion.Shake(upgradeButton)
		end
		return
	end
	pending = true
	pendingToken += 1
	local token = pendingToken
	task.delay(PENDING_TIMEOUT, function()
		if pendingToken == token then
			pending = false
			render()
		end
	end)
	UpgradeWeapon:Fire({ weaponId = id })
	render()
end

local function onSkip()
	local id = selected
	if id and WeaponLevel.XpForNext(levelOf(id)) then
		PromptProduct:Fire({ kind = "weaponUpgrade", weaponId = id })
	end
end

local function celebrate(weaponId: string, level: number)
	if infoCard then
		UiMotion.Pop(infoCard, POP_SCALE)
	end
	if weaponId ~= selected then
		return
	end
	local seen = 0
	for _, pip in pips do
		if pip.isPip then
			seen += 1
			if seen == level then
				UiMotion.Pop(pip.item, PIP_POP)
			end
		end
	end
	if levelText then
		UiMotion.Pop(levelText)
	end
	local card = cards[weaponId]
	if card then
		UiMotion.Pop(card, CARD_POP)
	end
end

local function onResult(data: any)
	if type(data) ~= "table" then
		return
	end
	pending = false
	pendingToken += 1
	render()
	if data.ok ~= true then
		notify(tostring(data.reason or "Upgrade failed"), "error")
		return
	end
	local weapon = if type(data.weaponId) == "string" then WeaponConfig.Weapons[data.weaponId] else nil
	if not weapon then
		return
	end
	local level = tonumber(data.level) or levelOf(weapon.id)
	notify(`{weapon.name} upgraded to LVL {level}`, "success")
	if root and root.Visible then
		celebrate(weapon.id, level)
	end
end

local function open()
	local frame = root
	if not frame then
		return
	end
	frame.Visible = true
	RequestArsenal:Fire({})
	RequestInventory:Fire({})
	render()
	scrollToSelected()
	local layout = strip
	if layout then
		UiMotion.StaggerChildren(layout.scroller)
	end
	UiMotion.Stagger(parts)
end

local function close()
	if root then
		root.Visible = false
	end
	spinJanitor:Cleanup()
	displayModel = nil
	local range = Loader.WeaponRangeController
	if range then
		range:Hide(PANEL_NAME)
	end
end

local function connectButton(button: Instance?, onClick: () -> ())
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

local function barMask(row: Instance, name: string): UIGradient?
	local bar = row:FindFirstChild(BAR_NAME, true)
	local target = bar and bar:FindFirstChild(name)
	if not target then
		return nil
	end
	local mask = target:FindFirstChildWhichIsA("UIGradient") or UiTheme.New("UIGradient", { Name = "Fill" }, target)
	if mask then
		mask.Transparency = BAR_MASK
		mask.Rotation = 0
		mask.Offset = Vector2.new(-BAR_EDGE, 0)
	end
	return mask
end

local function bindInfos(infoFrame: Instance?)
	for _, row in sortedChildren(infoFrame, named("info_image")) do
		table.insert(infos, {
			title = label(row, "info_text"),
			number = label(row, "info_number"),
			mask = barMask(row, "BarMoving"),
			nextMask = barMask(row, "BarNext"),
		})
	end
end

local function bindPips(buttonsFrame: Instance?)
	for _, item in sortedChildren(buttonsFrame, function(child: Instance): boolean
		return child.Name == "button_background" or child.Name == "next_text"
	end) do
		local colors: { [Instance]: Color3 } = {}
		local isPip = item.Name == "button_background"
		local button = item:FindFirstChild("level_button")
		if isPip then
			colors[item] = colorOf(item)
			if button then
				colors[button] = colorOf(button)
			end
		end
		local lock = button and button:FindFirstChild("lock_icon")
		table.insert(pips, {
			item = item,
			isPip = isPip,
			colors = colors,
			text = label(button, "button_text"),
			lock = if lock and lock:IsA("GuiObject") then lock else nil,
		})
	end
end

local function bindUpgrade(card: Instance)
	local blue = find(card, "upgrade_button_blue")
	if blue and blue:IsA("GuiButton") then
		upgradeButton = blue
		upgradeColor = colorOf(blue)
		upgradeText = label(blue, "button_text")
		connectButton(blue, onUpgrade)
	end
	local xp = find(card, "xp_row")
	if xp and xp:IsA("GuiObject") then
		xpRow = xp
		xpText = label(xp, "info_number")
		xpMask = barMask(xp, "BarMoving")
	end
	local red = find(card, "upgrade_button_red")
	if red and red:IsA("GuiObject") then
		red.Visible = false
		skipButton = red
		skipText = label(red, "button_text")
		connectButton(red, onSkip)
	end
end

local function bindDisplay(card: GuiObject)
	infoCard = card
	nameText = label(card, "name_text")
	levelText = label(card, "level_text")
	local frame = find(card, "showcase")
	showcase = if frame and frame:IsA("GuiObject") then frame else nil
	local view = find(card, "weapon_view")
	displayView = if view and view:IsA("ViewportFrame") then view else nil
	displayIcon = find(card, "weapon_icon")
	blurbText = label(card, "weapon_blurb")
	bindInfos(find(card, "info_frame"))
	bindPips(find(card, "buttons_frame"))
	bindUpgrade(card)
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local scroller = find(frame, "list")
	local card = find(frame, "info_card")
	if not frame or not frame:IsA("GuiObject") or not card or not card:IsA("GuiObject") then
		warn(`[WeaponBaseController] {GUI_NAME}/{ROOT_NAME} is missing its info_card`)
		return false
	end
	if not scroller or not scroller:IsA("ScrollingFrame") then
		warn(`[WeaponBaseController] {GUI_NAME}/{ROOT_NAME} has no list`)
		return false
	end
	local layout = WeaponView.CaptureStrip(scroller, CARD_MARKER)
	if not layout then
		warn(`[WeaponBaseController] {GUI_NAME}/{ROOT_NAME}/list has no card holding {CARD_MARKER}`)
		return false
	end
	janitor:Add(layout.card, "Destroy")
	strip = layout
	frame.Visible = false
	root = frame
	starText = label(find(frame, "stars_frame"), "star_text")
	bindDisplay(card)
	for _, name in { "info_card", "dock" } do
		local part = find(frame, name)
		if part and part:IsA("GuiObject") then
			table.insert(parts, part)
		end
	end
	for _, connection in WeaponView.FitSlices(frame) do
		janitor:Add(connection, "Disconnect")
	end
	local fit = WeaponView.FitCanvas(scroller)
	if fit then
		janitor:Add(fit, "Disconnect")
	end
	-- Bound before the first open, so cards cloned in get their press scale before the stagger adds its own.
	UiMotion.Buttons(frame)
	connectButton(find(frame, "left_button"), function()
		cycle(-1)
	end)
	connectButton(find(frame, "right_button"), function()
		cycle(1)
	end)
	connectButton(find(frame, "close"), function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	return true
end

function WeaponBaseController:Init() end

function WeaponBaseController:Start()
	if not bind() then
		return
	end
	janitor:Add(stripJanitor, "Destroy")
	janitor:Add(spinJanitor, "Destroy")
	janitor:Add(UpgradeResult.OnClientEvent:Connect(onResult), "Disconnect")
	janitor:Add(ArsenalSnapshot.OnClientEvent:Connect(function(data: any)
		ArenaArsenal.Apply(data)
		render()
	end), "Disconnect")
	janitor:Add(InventoryUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and type(data.medals) == "number" then
			inventoryMedals = data.medals
			render()
		end
	end), "Disconnect")
	janitor:Add(Loader.WeaponLevelsController.Changed:Connect(render) :: any, "Disconnect")

	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
		-- The weapon range plays in the world in the middle of the screen, so the world stays unblurred.
		sharp = true,
	})
end

return WeaponBaseController
