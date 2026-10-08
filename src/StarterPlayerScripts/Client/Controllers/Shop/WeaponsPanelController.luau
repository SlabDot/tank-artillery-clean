--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local StickerConfig = require(ReplicatedStorage.Shared.Config.StickerConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local WeaponLevel = require(ReplicatedStorage.Shared.Util.WeaponLevel)
local LobbyPanels = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaArsenal"))

local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local EquipLoadout = Packet("EquipLoadout")

local PANEL_NAME = "Weapons"
local GUI_NAME = "LobbyWeapons"
local ROOT_NAME = "Weapons"
local ASSETS = "Assets"
local WEAPON_MODELS = "WeaponModels"
local CARD_MARKER = "weapon_name"
local DEFAULT_CARD_ASPECT = 1.02
-- A press that moves further than this is a scroll drag, not a click.
local CLICK_SLOP = 12
local LOCKED_DIM = 0.55
local LOCKED_ICON_TRANSPARENCY = 0.5
local LOCKED_MODEL_COLOR = Color3.fromRGB(55, 55, 66)
local DISABLED_BUTTON_COLOR = Color3.fromRGB(140, 140, 150)
local GLOW_TRANSPARENCY = 0.8
local TAB_DIM = 0.45
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local VIEW_FOV = 30
local CARD_DISTANCE = 2.3
local SHOWCASE_DISTANCE = 2.9
local CARD_YAW = math.rad(-20)
local SPIN_SPEED = 0.9
local BOB_HEIGHT = 0.06
local BOB_SPEED = 2
-- The bar mask's hard edge sits at 0.496, so an Offset of (fraction - 0.496) reveals exactly `fraction` of it.
local BAR_EDGE = 0.496
local STAT_MAX = { damage = 120, radius = 24, ammo = 5 }
local STAT_NAMES = { "stat_damage", "stat_radius", "stat_ammo" }
local TABS = {
	{ button = "first_button", id = "Weapons" },
	{ button = "second_button", id = "Explosions" },
	{ button = "third_button", id = "Emotes" },
}

type Stat = { label: string, value: string, fraction: number }

type Showcase = {
	subtitle: string,
	blurb: string,
	stats: { Stat }?,
	action: string,
	onAction: (() -> ())?,
}

type Entry = {
	id: string,
	name: string,
	status: string,
	color: Color3,
	dimmed: boolean,
	image: string?,
	model: string?,
	showcase: Showcase,
}

type Grid = { scroller: ScrollingFrame, layout: UIGridLayout, card: GuiObject, aspect: number }

type StatUi = { root: GuiObject, title: TextLabel?, number: TextLabel?, mask: UIGradient? }

type ShowcaseUi = {
	glow: GuiObject?,
	glowStroke: UIStroke?,
	view: ViewportFrame?,
	icon: ImageLabel?,
	name: TextLabel?,
	subtitle: TextLabel?,
	blurb: TextLabel?,
	statsFrame: GuiObject?,
	stats: { StatUi },
	button: GuiButton?,
	buttonText: TextLabel?,
}

type Tab = { id: string, button: GuiObject, color: Color3 }

local WeaponsPanelController = {}

local janitor = Janitor.new()
local gridJanitor = Janitor.new()
local spinJanitor = Janitor.new()
local root: GuiObject? = nil
local countLabel: TextLabel? = nil
local grid: Grid? = nil
local showcase: ShowcaseUi = { stats = {} }
local tabs: { Tab } = {}
local currentTab = "Weapons"
local cosmetics: { [string]: any } = {}
local entries: { Entry } = {}
local cards: { [string]: GuiObject } = {}
local selected: { [string]: string } = {}

local function child(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name) else nil
end

local function textOf(parent: Instance?, name: string): TextLabel?
	local found = child(parent, name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function setText(parent: Instance, name: string, text: string)
	local found = textOf(parent, name)
	if found then
		found.Text = text
	end
end

local function colorOf(target: Instance): Color3
	if target:IsA("ImageLabel") or target:IsA("ImageButton") then
		return (target :: any).ImageColor3
	end
	return if target:IsA("GuiObject") then target.BackgroundColor3 else WHITE
end

local function tint(target: Instance, color: Color3)
	if target:IsA("ImageLabel") or target:IsA("ImageButton") then
		(target :: any).ImageColor3 = color
	elseif target:IsA("GuiObject") then
		target.BackgroundColor3 = color
	end
end

local function isCard(item: Instance): boolean
	return item:IsA("GuiObject") and item:FindFirstChild(CARD_MARKER) ~= nil
end

-- The grid's cell width is a share of the list; the height follows the card's aspect, so rows never leave gaps.
local function sizeCells(layout: Grid)
	local width = layout.scroller.AbsoluteWindowSize.X * layout.layout.CellSize.X.Scale
	if width > 0 then
		layout.layout.CellSize = UDim2.new(layout.layout.CellSize.X.Scale, 0, 0, width / layout.aspect)
	end
end

local function captureGrid(scroller: ScrollingFrame): Grid?
	local layout = scroller:FindFirstChildOfClass("UIGridLayout")
	local template: GuiObject? = nil
	for _, item in scroller:GetChildren() do
		if isCard(item) then
			template = template or item :: GuiObject
		end
	end
	if not layout or not template then
		return nil
	end
	local card = template:Clone()
	for _, item in scroller:GetChildren() do
		if isCard(item) then
			item:Destroy()
		end
	end
	local ratio = card:FindFirstChildOfClass("UIAspectRatioConstraint")
	return {
		scroller = scroller,
		layout = layout,
		card = card,
		aspect = if ratio then ratio.AspectRatio else DEFAULT_CARD_ASPECT,
	}
end

-- Puts the weapon's authored model in a ViewportFrame, framed by its size; nil clears the frame.
local function fillView(view: ViewportFrame, weaponId: string?, distance: number, yaw: number): Model?
	for _, item in view:GetChildren() do
		if item:IsA("Model") or item:IsA("Camera") then
			item:Destroy()
		end
	end
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local models = assets and assets:FindFirstChild(WEAPON_MODELS)
	local source = if weaponId and models then models:FindFirstChild(weaponId) else nil
	if not source or not source:IsA("Model") then
		return nil
	end
	local model = source:Clone()
	model:PivotTo(CFrame.Angles(0, yaw, 0))
	model.Parent = view
	local camera = Instance.new("Camera")
	camera.FieldOfView = VIEW_FOV
	local extents = model:GetExtentsSize()
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 0, math.max(extents.X, extents.Y, extents.Z) * distance), Vector3.zero)
	camera.Parent = view
	view.CurrentCamera = camera
	return model
end

local function paintButton(text: string, enabled: boolean)
	local button = showcase.button
	if button then
		tint(button, if enabled then WHITE else DISABLED_BUTTON_COLOR)
		button.AutoButtonColor = enabled
	end
	if showcase.buttonText then
		showcase.buttonText.Text = text
	end
end

local function paintStats(stats: { Stat }?)
	if showcase.statsFrame then
		showcase.statsFrame.Visible = stats ~= nil
	end
	for index, ui in showcase.stats do
		local stat = if stats then stats[index] else nil
		ui.root.Visible = stat ~= nil
		if not stat then
			continue
		end
		if ui.title then
			ui.title.Text = stat.label
		end
		if ui.number then
			ui.number.Text = stat.value
		end
		if ui.mask then
			ui.mask.Offset = Vector2.new(math.clamp(stat.fraction, 0, 1) - BAR_EDGE, 0)
		end
	end
end

local function paintShowcase(entry: Entry?)
	spinJanitor:Cleanup()
	local view, icon = showcase.view, showcase.icon
	if not entry then
		if view then
			fillView(view, nil, SHOWCASE_DISTANCE, 0)
		end
		return
	end
	local info = entry.showcase
	if showcase.name then
		showcase.name.Text = string.upper(entry.name)
	end
	if showcase.subtitle then
		showcase.subtitle.Text = info.subtitle
		showcase.subtitle.TextColor3 = entry.color
	end
	if showcase.blurb then
		showcase.blurb.Text = info.blurb
	end
	if showcase.glow then
		showcase.glow.BackgroundColor3 = entry.color
		showcase.glow.BackgroundTransparency = GLOW_TRANSPARENCY
	end
	if showcase.glowStroke then
		showcase.glowStroke.Color = entry.color
	end
	paintStats(info.stats)
	paintButton(info.action, info.onAction ~= nil)

	local model = if view then fillView(view, entry.model, SHOWCASE_DISTANCE, 0) else nil
	if view then
		view.ImageColor3 = if entry.dimmed then LOCKED_MODEL_COLOR else WHITE
	end
	if icon then
		icon.Image = entry.image or ""
		icon.Visible = model == nil and entry.image ~= nil
		icon.ImageTransparency = if entry.dimmed then LOCKED_ICON_TRANSPARENCY else 0
	end
	if model then
		local started = os.clock()
		local bob = BOB_HEIGHT * model:GetExtentsSize().Y
		spinJanitor:Add(RunService.RenderStepped:Connect(function()
			local t = os.clock() - started
			model:PivotTo(CFrame.new(0, math.sin(t * BOB_SPEED) * bob, 0) * CFrame.Angles(0, t * SPIN_SPEED, 0))
		end), "Disconnect")
	end
end

local function entryById(id: string?): Entry?
	for _, entry in entries do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

local function markSelected()
	local current = selected[currentTab]
	for id, card in cards do
		local stroke = card:FindFirstChild("select_stroke")
		if stroke and stroke:IsA("UIStroke") then
			stroke.Enabled = id == current
		end
	end
end

local function selectEntry(id: string)
	selected[currentTab] = id
	markSelected()
	paintShowcase(entryById(id))
end

local function onCardClicked(entry: Entry, card: GuiObject)
	if selected[currentTab] == entry.id then
		local action = entry.showcase.onAction
		if action then
			action()
		end
		return
	end
	UiMotion.Pop(card, 1.08)
	selectEntry(entry.id)
end

local function paintCard(card: GuiObject, entry: Entry)
	setText(card, "weapon_name", string.upper(entry.name))
	setText(card, "weapon_lvl", entry.status)
	tint(card, if entry.dimmed then entry.color:Lerp(BLACK, LOCKED_DIM) else entry.color)
	local view = child(card, "weapon_view")
	local model = if view and view:IsA("ViewportFrame") then fillView(view, entry.model, CARD_DISTANCE, CARD_YAW) else nil
	if view and view:IsA("ViewportFrame") then
		view.Visible = model ~= nil
		view.ImageColor3 = if entry.dimmed then LOCKED_MODEL_COLOR else WHITE
	end
	local icon = child(card, "weapon_icon")
	if icon and icon:IsA("ImageLabel") then
		if entry.image then
			icon.Image = entry.image
		end
		icon.Visible = model == nil
		icon.ImageTransparency = if entry.dimmed then LOCKED_ICON_TRANSPARENCY else 0
	end
	local lock = child(card, "lock_icon")
	if lock and lock:IsA("GuiObject") then
		lock.Visible = entry.dimmed
	end
	local pressedAt: Vector3? = nil
	card.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			pressedAt = input.Position
		end
	end)
	card.InputEnded:Connect(function(input: InputObject)
		local start = pressedAt
		pressedAt = nil
		local kind = input.UserInputType
		local pointer = kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
		if pointer and start and (input.Position - start).Magnitude <= CLICK_SLOP then
			onCardClicked(entry, card)
		end
	end)
end

local function fillGrid()
	gridJanitor:Cleanup()
	table.clear(cards)
	local layout = grid
	if not layout then
		return
	end
	for index, entry in entries do
		local card = layout.card:Clone()
		card.Name = `card_{index}`
		card.LayoutOrder = index
		paintCard(card, entry)
		card.Parent = layout.scroller
		gridJanitor:Add(card, "Destroy")
		cards[entry.id] = card
	end
end

local function isUnlocked(id: string): boolean
	local weapon = WeaponConfig.Weapons[id]
	if weapon == nil then
		return false
	end
	return (not weapon.paid and weapon.unlockLevel <= ArenaArsenal.level) or ArenaArsenal.unlocked[id] == true
end

local function rarityName(id: string): string
	local weapon = WeaponConfig.Weapons[id]
	return string.upper(if weapon then weapon.rarity else "")
end

local function weaponStats(weapon: WeaponConfig.Weapon, level: number): { Stat }
	local damageMul, blastMul = WeaponLevel.Multipliers(weapon.id, level)
	local damage = math.floor(weapon.maxDamage * damageMul + 0.5)
	local radius = math.floor(weapon.radius * blastMul + 0.5)
	local ammo = weapon.ammo
	return {
		{ label = "DAMAGE", value = tostring(damage), fraction = damage / STAT_MAX.damage },
		{ label = "RADIUS", value = tostring(radius), fraction = radius / STAT_MAX.radius },
		{
			label = "AMMO",
			value = if ammo then tostring(ammo) else "INF",
			fraction = if ammo then ammo / STAT_MAX.ammo else 1,
		},
	}
end

local function weaponEntries(): ({ Entry }, string)
	local list: { Entry } = {}
	local unlockedCount = 0
	for _, id in ArenaArsenal.Ordered() do
		local weapon = WeaponConfig.Weapons[id]
		local unlocked = isUnlocked(id)
		local level = Loader.WeaponLevelsController:GetLevel(id)
		local icon = ImagesConfig.Weapon(id)
		if unlocked then
			unlockedCount += 1
		end
		local lockedText = if weapon.paid then "WAR CRATE" else `UNLOCK LV {weapon.unlockLevel}`
		table.insert(list, {
			id = id,
			name = weapon.name,
			status = if unlocked then `LV {level}/{WeaponUpgradeConfig.MaxLevel}` else lockedText,
			color = ArenaArsenal.RarityColor(id),
			dimmed = not unlocked,
			image = if icon ~= "" then icon else nil,
			model = id,
			showcase = {
				subtitle = if unlocked then `{rarityName(id)}  |  LV {level}` else rarityName(id),
				blurb = weapon.blurb,
				stats = weaponStats(weapon, level),
				action = if unlocked then "UPGRADE" else lockedText,
				onAction = if unlocked
					then function()
						Loader.WeaponBaseController:Show(id)
					end
					else nil,
			},
		})
	end
	local order: { [string]: number } = {}
	for index, entry in list do
		order[entry.id] = index
	end
	table.sort(list, function(a, b)
		if a.dimmed ~= b.dimmed then
			return not a.dimmed
		end
		return order[a.id] < order[b.id]
	end)
	return list, `{unlockedCount}/{#list} WEAPONS`
end

local function explosionState(id: string, free: boolean): (boolean, boolean)
	local rows = cosmetics.explosions
	if type(rows) == "table" then
		for _, row in rows do
			if type(row) == "table" and row.id == id then
				return row.owned == true, row.equipped == true
			end
		end
	end
	local equipped = cosmetics.equippedExplosion or ExplosionConfig.Default
	return free, id == equipped
end

local function explosionEntries(): ({ Entry }, string)
	local list: { Entry } = {}
	local ownedCount = 0
	for _, explosion in ExplosionConfig.Explosions do
		local id = explosion.id
		local owned, equipped = explosionState(id, explosion.free)
		if owned then
			ownedCount += 1
		end
		table.insert(list, {
			id = id,
			name = explosion.name,
			status = if equipped then "EQUIPPED" elseif owned then "OWNED" else "LOCKED",
			color = SkinConfig.TierColors[explosion.tier] or WHITE,
			dimmed = not owned,
			showcase = {
				subtitle = string.upper(explosion.tier),
				blurb = explosion.description,
				action = if equipped then "EQUIPPED" elseif owned then "EQUIP" else "LOCKED",
				onAction = if owned and not equipped
					then function()
						EquipLoadout:Fire({ kind = "Explosion", id = id })
					end
					else nil,
			},
		})
	end
	return list, `{ownedCount}/{#list} EXPLOSIONS`
end

local function emoteEntries(): ({ Entry }, string)
	local list: { Entry } = {}
	for index, sticker in StickerConfig.List do
		table.insert(list, {
			id = sticker.id,
			name = `Sticker {index}`,
			status = "OWNED",
			color = WeaponConfig.Rarities[1].color,
			dimmed = false,
			image = sticker.image,
			showcase = {
				subtitle = "EMOTE",
				blurb = "Send it from the sticker button during a match.",
				action = "OWNED",
			},
		})
	end
	return list, `{#list} EMOTES`
end

local function render()
	local frame = root
	if not frame or not frame.Visible then
		return
	end
	local count: string
	if currentTab == "Explosions" then
		entries, count = explosionEntries()
	elseif currentTab == "Emotes" then
		entries, count = emoteEntries()
	else
		entries, count = weaponEntries()
	end
	if countLabel then
		countLabel.Text = count
	end
	fillGrid()
	local current = selected[currentTab]
	if not entryById(current) then
		local first = entries[1]
		current = if first then first.id else nil
		for _, entry in entries do
			if not entry.dimmed then
				current = entry.id
				break
			end
		end
	end
	if current then
		selectEntry(current)
	else
		paintShowcase(nil)
	end
end

local function selectTab(id: string)
	currentTab = id
	for _, tab in tabs do
		tint(tab.button, if tab.id == id then tab.color else tab.color:Lerp(BLACK, TAB_DIM))
	end
	render()
	local layout = grid
	if layout then
		layout.scroller.CanvasPosition = Vector2.zero
		UiMotion.StaggerChildren(layout.scroller)
	end
end

local function open()
	local frame = root
	if not frame then
		return
	end
	frame.Visible = true
	RequestArsenal:Fire({})
	RequestCosmetics:Fire({})
	selectTab(currentTab)
end

local function close()
	if root then
		root.Visible = false
	end
	spinJanitor:Cleanup()
	gridJanitor:Cleanup()
	table.clear(cards)
end

local function bindTabs(buttonFrame: Instance?)
	if not buttonFrame then
		return
	end
	for _, spec in TABS do
		local button = buttonFrame:FindFirstChild(spec.button)
		if button and button:IsA("GuiButton") then
			table.insert(tabs, { id = spec.id, button = button :: GuiObject, color = colorOf(button) })
			janitor:Add(button.Activated:Connect(function()
				selectTab(spec.id)
			end), "Disconnect")
		end
	end
end

local function bindShowcase(preview: Instance?)
	local glow = child(preview, "preview_glow")
	local view = child(preview, "preview_view")
	local icon = child(preview, "preview_icon")
	local statsFrame = child(preview, "preview_stats")
	local button = child(preview, "preview_button")
	showcase.glow = if glow and glow:IsA("GuiObject") then glow else nil
	local glowStroke = glow and glow:FindFirstChildOfClass("UIStroke")
	showcase.glowStroke = glowStroke
	showcase.view = if view and view:IsA("ViewportFrame") then view else nil
	showcase.icon = if icon and icon:IsA("ImageLabel") then icon else nil
	showcase.name = textOf(preview, "preview_name")
	showcase.subtitle = textOf(preview, "preview_rarity")
	showcase.blurb = textOf(preview, "preview_blurb")
	showcase.statsFrame = if statsFrame and statsFrame:IsA("GuiObject") then statsFrame else nil
	for _, name in STAT_NAMES do
		local row = child(statsFrame, name)
		if not row or not row:IsA("GuiObject") then
			continue
		end
		local bar = child(child(row, "ProgressBar/barbkg"), "BarMoving")
		local mask = bar and bar:FindFirstChildWhichIsA("UIGradient")
		table.insert(showcase.stats, {
			root = row,
			title = textOf(row, "info_text"),
			number = textOf(row, "info_number"),
			mask = mask,
		})
	end
	if button and button:IsA("GuiButton") then
		showcase.button = button
		showcase.buttonText = textOf(button, "button_text")
		janitor:Add(button.Activated:Connect(function()
			local entry = entryById(selected[currentTab])
			local action = if entry then entry.showcase.onAction else nil
			if action then
				action()
			end
		end), "Disconnect")
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	local scroller = background and background:FindFirstChild("weapons_scrolling")
	if not frame or not frame:IsA("GuiObject") or not background or not scroller or not scroller:IsA("ScrollingFrame") then
		warn(`[WeaponsPanelController] {GUI_NAME}/{ROOT_NAME} is missing a part`)
		return false
	end
	local layout = captureGrid(scroller)
	if not layout then
		warn(`[WeaponsPanelController] {GUI_NAME} weapons_scrolling needs a UIGridLayout and a weapon card`)
		return false
	end
	grid = layout
	sizeCells(layout)
	janitor:Add(scroller:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(function()
		sizeCells(layout)
	end), "Disconnect")
	frame.Visible = false
	root = frame
	local count = background:FindFirstChild("weapons_text")
	countLabel = if count and count:IsA("TextLabel") then count else nil
	bindTabs(background:FindFirstChild("button_frame"))
	bindShowcase(background:FindFirstChild("dark_preview"))

	local closeButton = background:FindFirstChild("close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function WeaponsPanelController:Init() end

function WeaponsPanelController:Start()
	if not bind() then
		return
	end
	janitor:Add(gridJanitor, "Destroy")
	janitor:Add(spinJanitor, "Destroy")
	janitor:Add(ArsenalSnapshot.OnClientEvent:Connect(function(data: any)
		ArenaArsenal.Apply(data)
		render()
	end), "Disconnect")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			cosmetics = data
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

return WeaponsPanelController
