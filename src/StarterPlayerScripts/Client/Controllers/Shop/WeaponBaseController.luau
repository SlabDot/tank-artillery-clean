--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local WeaponLevel = require(ReplicatedStorage.Shared.Util.WeaponLevel)
local LobbyPanels = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("LobbyPanels"))
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaArsenal"))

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
local CARD_MARKER = "lvl_text"
local BAR_NAME = "ProgressBar/barbkg"
local INFO_TITLES = { "DAMAGE", "BLAST", "AMMO", "RARITY" }
local DIM = 0.55
local BLACK = Color3.new(0, 0, 0)
local POP_SCALE = 1.12
local POP_SECONDS = 0.3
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

type Grid = {
	scroller: ScrollingFrame,
	row: GuiObject,
	card: GuiObject,
	perRow: number,
	rowOrigin: UDim2,
	rowStep: UDim2,
	cardOrigin: UDim2,
	cardStep: UDim2,
}

type Info = { title: TextLabel?, number: TextLabel?, mask: UIGradient? }
type Pip = { item: GuiObject, isPip: boolean, colors: { [Instance]: Color3 } }
type Stat = { text: string, fraction: number }

local WeaponBaseController = {}

local janitor = Janitor.new()
local gridJanitor = Janitor.new()
local root: GuiObject? = nil
local grid: Grid? = nil
local starText: TextLabel? = nil
local nameText: TextLabel? = nil
local levelText: TextLabel? = nil
local popScale: UIScale? = nil
local popBase = 1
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

local maxDamage = 1
local maxRadius = 1
local maxAmmo = 1
for _, weapon in WeaponConfig.Weapons do
	local damageMul, blastMul = WeaponLevel.Multipliers(weapon.id, WeaponUpgradeConfig.MaxLevel)
	maxDamage = math.max(maxDamage, weapon.damage * damageMul)
	maxRadius = math.max(maxRadius, weapon.radius * blastMul)
	if weapon.ammo then
		maxAmmo = math.max(maxAmmo, weapon.ammo)
	end
end

local rarityRank: { [string]: number } = {}
for index, info in WeaponConfig.Rarities do
	rarityRank[info.id] = index
end

local function label(parent: Instance?, name: string): TextLabel?
	local found = parent and parent:FindFirstChild(name)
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

local function isRow(child: Instance): boolean
	return string.sub(child.Name, -4) == "_row"
end

local function isCard(child: Instance): boolean
	return child:FindFirstChild(CARD_MARKER) ~= nil
end

local function hasLayout(parent: Instance): boolean
	return parent:FindFirstChildWhichIsA("UIGridStyleLayout") ~= nil
end

local function stepBetween(a: GuiObject, b: GuiObject?, fallback: UDim2): UDim2
	if not b then
		return fallback
	end
	local pa, pb = a.Position, b.Position
	return UDim2.new(pb.X.Scale - pa.X.Scale, pb.X.Offset - pa.X.Offset, pb.Y.Scale - pa.Y.Scale, pb.Y.Offset - pa.Y.Offset)
end

local function offsetBy(origin: UDim2, step: UDim2, count: number): UDim2
	return UDim2.new(
		origin.X.Scale + step.X.Scale * count,
		origin.X.Offset + step.X.Offset * count,
		origin.Y.Scale + step.Y.Scale * count,
		origin.Y.Offset + step.Y.Offset * count
	)
end

local function captureGrid(scroller: ScrollingFrame): Grid?
	local rows = sortedChildren(scroller, isRow)
	local first = rows[1]
	if not first then
		return nil
	end
	local cards = sortedChildren(first, isCard)
	if not cards[1] then
		return nil
	end
	local rowTemplate = first:Clone()
	for _, child in rowTemplate:GetChildren() do
		if isCard(child) then
			child:Destroy()
		end
	end
	local captured: Grid = {
		scroller = scroller,
		row = rowTemplate,
		card = cards[1]:Clone(),
		perRow = #cards,
		rowOrigin = first.Position,
		rowStep = stepBetween(first, rows[2], UDim2.new(0, 0, first.Size.Y.Scale, first.Size.Y.Offset)),
		cardOrigin = cards[1].Position,
		cardStep = stepBetween(cards[1], cards[2], UDim2.new(cards[1].Size.X.Scale, cards[1].Size.X.Offset, 0, 0)),
	}
	for _, row in rows do
		row:Destroy()
	end
	if scroller.AutomaticCanvasSize == Enum.AutomaticSize.None then
		scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
	end
	return captured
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

local function firstTextLabel(parent: Instance?): TextLabel?
	if not parent then
		return nil
	end
	for _, descendant in parent:GetDescendants() do
		if descendant:IsA("TextLabel") then
			return descendant
		end
	end
	return nil
end

local function stats(weapon: WeaponConfig.Weapon, level: number): { Stat }
	local damageMul, blastMul = WeaponLevel.Multipliers(weapon.id, level)
	local damage = weapon.damage * damageMul
	local radius = weapon.radius * blastMul
	local rank = rarityRank[weapon.rarity] or 1
	return {
		{ text = tostring(math.round(damage)), fraction = damage / maxDamage },
		{ text = tostring(math.round(radius)), fraction = radius / maxRadius },
		{
			text = if weapon.ammo then tostring(weapon.ammo) else "∞",
			fraction = if weapon.ammo then weapon.ammo / maxAmmo else 1,
		},
		{ text = string.upper(weapon.rarity), fraction = rank / #WeaponConfig.Rarities },
	}
end

local function paintPips(level: number)
	local seen = 0
	for _, pip in pips do
		if pip.isPip then
			seen += 1
			pip.item.Visible = seen <= WeaponUpgradeConfig.MaxLevel
			for target, color in pip.colors do
				tint(target, if seen <= level then color else color:Lerp(BLACK, DIM))
			end
		else
			pip.item.Visible = seen >= 1 and seen < WeaponUpgradeConfig.MaxLevel
		end
	end
end

local function paintUpgrade(id: string, level: number)
	local button = upgradeButton
	if not button then
		return
	end
	local needed = WeaponLevel.XpForNext(level)
	local ready = false
	if not needed then
		setText(upgradeText, "MAX")
	else
		local xp = xpOf(id)
		ready = isUnlocked(id) and xp >= needed
		setText(upgradeText, if ready then "UPGRADE" else `{Format.Comma(xp)}/{Format.Comma(needed)} XP`)
	end
	button.AutoButtonColor = ready
	if upgradeColor then
		tint(button, if ready then upgradeColor else upgradeColor:Lerp(BLACK, DIM))
	end
	local step = WeaponUpgradeConfig.Levels[level + 1]
	if skipButton then
		skipButton.Visible = needed ~= nil and not ready and isUnlocked(id) and step ~= nil and step.robux ~= nil
	end
	if step and step.robux then
		setText(skipText, `SKIP R$ {Format.Comma(step.robux)}`)
	end
end

local function paintDisplay()
	local id = selected
	local weapon = id and WeaponConfig.Weapons[id]
	if not id or not weapon then
		return
	end
	local level = levelOf(id)
	setText(nameText, string.upper(weapon.name))
	setText(levelText, `LVL {level}/{WeaponUpgradeConfig.MaxLevel}`)
	for index, stat in stats(weapon, level) do
		local info = infos[index]
		if not info then
			break
		end
		setText(info.number, stat.text)
		if info.mask then
			info.mask.Offset = Vector2.new(math.clamp(stat.fraction, 0, 1) - BAR_EDGE, 0)
		end
	end
	paintPips(level)
	paintUpgrade(id, level)
end

local function paintCard(card: GuiObject, id: string)
	local weapon = WeaponConfig.Weapons[id]
	setText(firstTextLabel(card:FindFirstChild("name_background")), string.upper(weapon.name))
	setText(label(card, "lvl_text"), `LVL {levelOf(id)}/{WeaponUpgradeConfig.MaxLevel}`)
	local equip = card:FindFirstChild("equip_button")
	if not equip or not equip:IsA("GuiButton") then
		return
	end
	local isSelected = id == selected
	setText(firstTextLabel(equip), if isSelected then "SELECTED" else "SELECT")
	if isSelected then
		tint(equip, colorOf(equip):Lerp(BLACK, DIM))
	end
	equip.Activated:Connect(function()
		WeaponBaseController:Select(id)
	end)
end

local function fillGrid(list: { string })
	gridJanitor:Cleanup()
	local layout = grid
	if not layout then
		return
	end
	local rowsLaidOut = hasLayout(layout.scroller)
	local cardsLaidOut = hasLayout(layout.row)
	local row: GuiObject? = nil
	for index, id in list do
		local column = (index - 1) % layout.perRow
		local rowIndex = (index - 1) // layout.perRow
		if column == 0 then
			local newRow = layout.row:Clone()
			newRow.Name = `row_{rowIndex + 1}`
			newRow.LayoutOrder = rowIndex + 1
			if not rowsLaidOut then
				newRow.Position = offsetBy(layout.rowOrigin, layout.rowStep, rowIndex)
			end
			newRow.Parent = layout.scroller
			gridJanitor:Add(newRow, "Destroy")
			row = newRow
		end
		local card = layout.card:Clone()
		card.Name = id
		card.LayoutOrder = column + 1
		if not cardsLaidOut then
			card.Position = offsetBy(layout.cardOrigin, layout.cardStep, column)
		end
		paintCard(card, id)
		card.Parent = row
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
	fillGrid(list)
	paintDisplay()
end

function WeaponBaseController:Select(weaponId: string)
	if not WeaponConfig.Weapons[weaponId] or not isUnlocked(weaponId) then
		return
	end
	selected = weaponId
	render()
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
		return
	end
	pending = true
	pendingToken += 1
	local token = pendingToken
	task.delay(PENDING_TIMEOUT, function()
		if pendingToken == token then
			pending = false
		end
	end)
	UpgradeWeapon:Fire({ weaponId = id })
end

local function onSkip()
	local id = selected
	if id and WeaponLevel.XpForNext(levelOf(id)) then
		PromptProduct:Fire({ kind = "weaponUpgrade", weaponId = id })
	end
end

local function onResult(data: any)
	if type(data) ~= "table" then
		return
	end
	pending = false
	pendingToken += 1
	if data.ok ~= true then
		notify(tostring(data.reason or "Upgrade failed"), "error")
		return
	end
	local weapon = if type(data.weaponId) == "string" then WeaponConfig.Weapons[data.weaponId] else nil
	if weapon then
		notify(`{weapon.name} upgraded to LVL {tonumber(data.level) or levelOf(weapon.id)}`, "success")
	end
	local scale = popScale
	if scale and root and root.Visible then
		scale.Scale = popBase * POP_SCALE
		UiTheme.Tween(scale, POP_SECONDS, { Scale = popBase }, Enum.EasingStyle.Back)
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
end

local function close()
	if root then
		root.Visible = false
	end
	gridJanitor:Cleanup()
end

local function connectButton(button: Instance?, onClick: () -> ())
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

local function bindInfos(infoFrame: Instance?)
	for index, row in sortedChildren(infoFrame, named("info_image")) do
		local title = label(row, "info_text")
		setText(title, INFO_TITLES[index] or "")
		local bar = row:FindFirstChild(BAR_NAME, true)
		local fill: Instance? = nil
		if bar then
			for _, child in bar:GetChildren() do
				if child:IsA("ImageLabel") or child:IsA("Frame") then
					fill = child
					break
				end
			end
		end
		local target = fill or bar
		local mask: UIGradient? = nil
		if target then
			local existing = target:FindFirstChildWhichIsA("UIGradient")
			mask = existing or UiTheme.New("UIGradient", { Name = "Fill" }, target)
			if mask then
				mask.Transparency = BAR_MASK
				mask.Rotation = 0
			end
		end
		table.insert(infos, { title = title, number = label(row, "info_number"), mask = mask })
	end
end

local function bindPips(buttonsFrame: Instance?)
	for _, item in sortedChildren(buttonsFrame, function(child: Instance): boolean
		return child.Name == "button_background" or child.Name == "next_text"
	end) do
		local colors: { [Instance]: Color3 } = {}
		local isPip = item.Name == "button_background"
		if isPip then
			colors[item] = colorOf(item)
			local button = item:FindFirstChild("level_button")
			if button then
				colors[button] = colorOf(button)
			end
		end
		table.insert(pips, { item = item, isPip = isPip, colors = colors })
	end
end

local function bindUpgrade(background: Instance)
	local blue = background:FindFirstChild("upgrade_button_blue", true)
	if blue and blue:IsA("GuiButton") then
		upgradeButton = blue
		upgradeColor = colorOf(blue)
		upgradeText = label(blue, "button_text")
		connectButton(blue, onUpgrade)
	end
	local red = background:FindFirstChild("upgrade_button_red", true)
	if red and red:IsA("GuiObject") then
		red.Visible = false
		skipButton = red
		skipText = label(red, "button_text")
		connectButton(red, onSkip)
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	local scroller = background and background:FindFirstChild("weapons_scrolling")
	local display = background and background:FindFirstChild("weapon_display")
	if not frame or not frame:IsA("GuiObject") or not background or not display then
		warn(`[WeaponBaseController] {GUI_NAME}/{ROOT_NAME} is missing a part`)
		return false
	end
	if not scroller or not scroller:IsA("ScrollingFrame") then
		warn(`[WeaponBaseController] {GUI_NAME} has no weapons_scrolling`)
		return false
	end
	grid = captureGrid(scroller)
	if not grid then
		warn(`[WeaponBaseController] {GUI_NAME} has no first_row card to copy`)
		return false
	end
	frame.Visible = false
	root = frame

	starText = label(background:FindFirstChild("stars_frame"), "star_text")
	nameText = label(display:FindFirstChild("name_background"), "name_text")
	levelText = label(display:FindFirstChild("level_background"), "level_text")
	local scale: UIScale = display:FindFirstChildWhichIsA("UIScale") or UiTheme.New("UIScale", { Name = "Pop" }, display)
	popScale = scale
	popBase = scale.Scale
	bindInfos(display:FindFirstChild("info_frame"))
	bindPips(display:FindFirstChild("buttons_frame", true))
	bindUpgrade(background)
	connectButton(display:FindFirstChild("left_button"), function()
		cycle(-1)
	end)
	connectButton(display:FindFirstChild("right_button"), function()
		cycle(1)
	end)
	connectButton(background:FindFirstChild("close"), function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	return true
end

function WeaponBaseController:Init() end

function WeaponBaseController:Start()
	if not bind() then
		return
	end
	janitor:Add(gridJanitor, "Destroy")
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
	})
end

return WeaponBaseController
