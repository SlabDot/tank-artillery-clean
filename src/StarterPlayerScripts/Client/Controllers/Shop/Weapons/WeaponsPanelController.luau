--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local MasteryConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/MasteryConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")
local CardKit = require("../../Lobby/CardKit")
local LobbyPanels = require("../../Lobby/LobbyPanels")
local Badge = require("../../Core/Ui/Badge")
local InputMode = require("../../Core/System/InputMode")
local UiMotion = require("../../Core/Ui/UiMotion")
local GuidePointer = require("../../Core/Guide/GuidePointer")
local ArenaArsenal = require("../../Arena/View/ArenaArsenal")
local WeaponView = require("./WeaponView")
local WeaponsPanelEntries = require("./WeaponsPanelEntries")
local ShopText = require("../Views/ShopText")

local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")
local FunnelStep = Packet("FunnelStep")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local UpgradeWeapon = Packet("UpgradeWeapon")
local UpgradeResult = Packet("UpgradeResult")
local PromptProduct = Packet("PromptProduct")

local PANEL_NAME = "Weapons"
-- PointUpgrade: wait for the panel to open, then ring the target for this long.
local POINT_DELAY = 0.45
local POINT_SECONDS = 4
local POINT_POP = 1.08
local GUI_NAME = "LobbyWeapons"
local ROOT_NAME = "Weapons"
local CARD_MARKER = "weapon_name"
-- A press that moves further than this is a scroll drag, not a click.
local CLICK_SLOP = 12
local LOCKED_DIM = 0.55
local LOCKED_ICON_TRANSPARENCY = 0.5
local LOCKED_MODEL_COLOR = Color3.fromRGB(55, 55, 66)
local INACTIVE_COLOR_ATTRIBUTE = "InactiveColor"
local DEFAULT_INACTIVE_COLOR = Color3.fromRGB(140, 140, 150)
-- Set on the tabs frame in Studio: the art the open tab and the other tabs swap to.
local ACTIVE_IMAGE_ATTRIBUTE = "ActiveImage"
local INACTIVE_IMAGE_ATTRIBUTE = "InactiveImage"
local ACTIVE_OUTLINE_NAME = "ActiveOutline"
local INACTIVE_TAB_DARKEN = 0.35
local INACTIVE_TAB_SCALE = 0.92
local TAB_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Quad)
local NAME_POP = 1.08
local CARD_POP = 1.08
-- Cards sit in a clipped strip, so hover lightens and outlines them instead of growing them.
local CARD_HOVER_LIGHTEN = 0.2
local CARD_HOVER_STROKE = 0.55
local CARD_PRESS = 0.95
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local STAR_UNLIT = Color3.fromRGB(70, 74, 90)
local CARD_DISTANCE = 2.3
local SHOWCASE_DISTANCE = 2.6
local CARD_YAW = math.rad(-20)
-- The bar mask's hard edge sits at 0.496, so an Offset of (fraction - 0.496) reveals exactly `fraction` of it.
local BAR_EDGE = 0.496
-- Each part of the screen slides in from (and back out to) this offset from its edge.
local SLIDES: { [string]: UDim2 } = {
	info_slot = UDim2.fromScale(-0.45, 0),
	dock = UDim2.fromScale(0, 0.35),
	action_button = UDim2.fromScale(0.35, 0),
	crate_button = UDim2.fromScale(0.35, 0),
	close = UDim2.fromScale(0, -0.2),
}
local SLIDE_STEP = 0.05
local TAG_POP = 0.6
-- A Robux buy shows the action button's authored Robux `button_icon` and moves its label right of it, to the X and
-- width set as attributes on the button.
local ICON_TEXT_X_ATTRIBUTE = "IconTextX"
local ICON_TEXT_WIDTH_ATTRIBUTE = "IconTextWidth"
-- The authored `level_up` burst over the live preview: it pops in with a flash, its rays turn, then it shrinks away.
local BURST_NAME = "level_up"
local MASK_NAMES = { "mask_top", "mask_bottom", "mask_left", "mask_right" }
-- Set on range_view in Studio: the pixel size of the masks' backdrop picture.
local ART_SIZE_ATTRIBUTE = "ArtSize"
local BURST_POP_SECONDS = 0.4
local BURST_HOLD_SECONDS = 1.4
local BURST_OUT_SECONDS = 0.25
local BURST_FLASH = 0.3
local BURST_FLASH_SECONDS = 0.5
local BURST_RAYS_DEGREES = 90
local BURST_SOUND = "Reveal_Chime"
local BURST_TITLE_STYLE = "Fire"
local BURST_LEVEL_STYLE = "ComicGold"
local STAT_NAMES = { "stat_damage", "stat_radius", "stat_ammo" }
-- Upgrading happens right here on the Weapons tab: the stat rows show the next level's gain, the level track lights
-- the levels reached, and the big button upgrades once the weapon has the XP (or the Robux SKIP buys the level).
-- Level steps are coloured by state; `buttons_frame` can override each colour with an attribute of the same name.
local TRACK_COLORS = {
	ReachedColor = Color3.fromRGB(95, 200, 75),
	NextColor = Color3.fromRGB(55, 140, 235),
	ReadyColor = Color3.fromRGB(255, 185, 35),
	LockedColor = Color3.fromRGB(52, 58, 76),
	LockedTextColor = Color3.fromRGB(150, 158, 178),
}
-- A step's rim is its fill this much darker.
local RIM_SHADE = 0.45
local GAIN_COLOR = "#8CFF5A"
local FILL_SECONDS = 0.35
local PIP_POP = 1.3
-- A dropped reply must not lock the upgrade button for the rest of the session.
local PENDING_TIMEOUT = 4
local BAR_MASK = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.494, 0),
	NumberSequenceKeypoint.new(0.498, 1),
	NumberSequenceKeypoint.new(1, 1),
})
local TABS = {
	{ button = "tab_tanks", id = "Tanks" },
	{ button = "tab_weapons", id = "Weapons" },
	{ button = "tab_explosions", id = "Explosions" },
	{ button = "tab_emotes", id = "Emotes" },
}

local ACTION_TINTS: { [WeaponsPanelEntries.ActionKind]: Color3 } = {
	Equip = Color3.fromRGB(29, 255, 93),
	Shop = Color3.fromRGB(29, 255, 93),
	Robux = Color3.fromRGB(255, 17, 1),
	Medals = Color3.fromRGB(29, 255, 93),
	Level = Color3.fromRGB(90, 96, 112),
}
-- The currency art a priced button shows, set as attributes on the action and crate buttons.
local CURRENCY_ICONS: { [string]: string } = { Robux = "RobuxIcon", Medals = "MedalIcon" }
local POLICY_ATTRIBUTE = "PaidRandomAllowed"
-- The SeenController kind each tab's items are.
local SEEN_KINDS: { [string]: string } = { Weapons = "Weapon", Tanks = "Skin", Explosions = "Explosion" }

type Entry = WeaponsPanelEntries.Entry

type StatUi = { root: GuiObject, title: TextLabel?, number: TextLabel?, mask: UIGradient?, nextMask: UIGradient? }
type Pip = { item: GuiObject, isPip: boolean, fill: GuiObject?, text: TextLabel?, lock: GuiObject? }
type Palette = { reached: Color3, next: Color3, ready: Color3, locked: Color3, lockedText: Color3 }
type Upgrade = {
	panel: GuiObject?,
	track: GuiObject?,
	pips: { Pip },
	palette: Palette,
	row: GuiObject?,
	xpRow: GuiObject?,
	xpText: TextLabel?,
	xpMask: UIGradient?,
	skip: GuiObject?,
	skipText: TextLabel?,
	press: Press?,
	maxText: GuiObject?,
}

type Details = {
	card: GuiObject,
	name: TextLabel?,
	tier: TextLabel?,
	heroIcon: ImageLabel?,
	heroGlyph: TextLabel?,
	glow: ImageLabel?,
	blurb: TextLabel?,
	statusStrip: GuiObject?,
	status: TextLabel?,
	lockIcon: GuiObject?,
	ownedIcon: GuiObject?,
	showcase: GuiObject?,
	view: ViewportFrame?,
	icon: ImageLabel?,
	glyph: TextLabel?,
	statsFrame: GuiObject?,
	stats: { StatUi },
	stars: GuiObject?,
}

type Press = {
	button: GuiButton,
	text: TextLabel?,
	shadow: TextLabel?,
	pulse: GuiObject?,
	color: Color3,
	inactive: Color3,
}

type Burst = {
	root: GuiObject,
	pop: UIScale,
	flash: GuiObject?,
	rays: GuiObject?,
	level: { TextLabel },
	token: number,
}

type Tab = { id: string, button: GuiButton, color: Color3, scale: UIScale }

local WeaponsPanelController = {}

local log = Log.new("WeaponsPanelController")

local janitor = Janitor.new()
local stripJanitor = Janitor.new()
local spinJanitor = Janitor.new()
local root: GuiObject? = nil
local countLabel: TextLabel? = nil
local masteryButton: GuiButton? = nil
local collectionButton: GuiButton? = nil
local strip: WeaponView.Strip? = nil
local details: Details? = nil
-- While the range plays it shows through `range_window`, the rest of the screen covered by `range_view`'s backdrop.
local rangeView: GuiObject? = nil
local rangeWindow: GuiObject? = nil
local actionUi: Press? = nil
local actionIcon: GuiObject? = nil
local crateArt: string? = nil
local crateHome: UDim2? = nil
local actionHome: UDim2? = nil
local actionTextHome: { [TextLabel]: { position: UDim2, size: UDim2 } } = {}
local burst: Burst? = nil
local crateUi: Press? = nil
local rangeShown = false
local tabs: { Tab } = {}
local actionBreath: Tween? = nil
local activeImage: string? = nil
local inactiveImage: string? = nil
local currentTab = "Weapons"
local cosmetics: { [string]: any } = {}
local entries: { Entry } = {}
local cards: { [string]: GuiObject } = {}
local selected: { [string]: string } = {}
local shownCards = ""
local showcaseModel: string? = nil
local upgrade: Upgrade? = nil
-- The gold ring that points at a weapon's XP bar or upgrade button when another panel sends the player here.
local pointer: GuidePointer.Pointer? = nil
local pointerToken = 0
local pending = false
local pendingToken = 0
local hoveredId: string? = nil
-- Set by Show: the panel opens on what was asked for, not on what needs attention.
local openTarget = false
local openId: string? = nil

-- Searches the whole subtree, so the authored art can wrap the parts the code fills in.
local function child(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function textOf(parent: Instance?, name: string): TextLabel?
	local found = child(parent, name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function guiOf(parent: Instance?, name: string): GuiObject?
	local found = child(parent, name)
	return if found and found:IsA("GuiObject") then found else nil
end

local function setText(label: TextLabel?, text: string, color: Color3?)
	if not label then
		return
	end
	label.Text = text
	if color then
		label.TextColor3 = color
	end
end

local function show(item: GuiObject?, visible: boolean)
	if item then
		item.Visible = visible
	end
end

local function paintGlyph(label: TextLabel?, entry: Entry, visible: boolean)
	if not label then
		return
	end
	label.Visible = visible and entry.glyph ~= nil
	label.Text = entry.glyph or ""
	if entry.glyphColor then
		label.TextColor3 = entry.glyphColor
	end
	label.TextTransparency = if entry.dimmed then LOCKED_ICON_TRANSPARENCY else 0
end

local function paintPress(ui: Press, enabled: boolean)
	ui.button.Active = enabled
	if ui.button:IsA("ImageButton") then
		ui.button.ImageColor3 = if enabled then ui.color else ui.inactive
	end
end

local function setPressText(ui: Press, text: string)
	setText(ui.text, text)
	setText(ui.shadow, text)
end

local function placeActionIcon(ui: Press, shown: boolean)
	show(actionIcon, shown)
	local x, width = ui.button:GetAttribute(ICON_TEXT_X_ATTRIBUTE), ui.button:GetAttribute(ICON_TEXT_WIDTH_ATTRIBUTE)
	for label, home in actionTextHome do
		if shown and type(x) == "number" and type(width) == "number" then
			label.Position = UDim2.new(x, 0, home.position.Y.Scale, home.position.Y.Offset)
			label.Size = UDim2.new(width, 0, home.size.Y.Scale, home.size.Y.Offset)
		else
			label.Position = home.position
			label.Size = home.size
		end
	end
end

-- The action label pulses while it can be pressed, so EQUIP reads as the thing to do; a level lock only says when.
local function paintAction(entry: Entry?)
	local ui = actionUi
	if not ui then
		return
	end
	local info = entry and entry.info
	local action = if info and info.onAction then info.action else nil
	ui.button.Visible = action ~= nil
	if action and info then
		local tint = if info.actionKind then ACTION_TINTS[info.actionKind] else nil
		if tint then
			ui.color = tint
		end
		paintPress(ui, true)
		setPressText(ui, action)
	end
	local currency = if action and info and info.actionKind then CURRENCY_ICONS[info.actionKind] else nil
	local image = if currency then ui.button:GetAttribute(currency) else nil
	if actionIcon and actionIcon:IsA("ImageLabel") and type(image) == "string" then
		actionIcon.Image = image
	end
	placeActionIcon(ui, type(image) == "string")
	local pulsing = action ~= nil and info ~= nil and info.actionKind ~= "Level"
	if pulsing and not actionBreath and ui.pulse then
		actionBreath = UiMotion.Breathe(ui.pulse)
	elseif not pulsing and actionBreath then
		actionBreath:Cancel()
		local scale = actionBreath.Instance :: UIScale
		scale.Scale = 1
		actionBreath = nil
	end
end

-- The second button offers a crate that can drop the item: its name, price and currency (red Robux, green Medals).
local function paintCrate(entry: Entry?)
	local ui = crateUi
	if not ui then
		return
	end
	local offer = entry and entry.info.crate
	ui.button.Visible = offer ~= nil
	-- The crate button sits where the owned count reads, so the count steps aside while it shows.
	show(countLabel, offer == nil)
	if not offer then
		return
	end
	-- With no big button beside it (a crate-only item), the crate button takes the big button's place.
	local action = actionUi
	local alone = action ~= nil and not action.button.Visible
	local place = if alone then actionHome else crateHome
	if place then
		UiMotion.Rehome(ui.button, place)
	end
	local kind: WeaponsPanelEntries.ActionKind = if offer.robux then "Robux" else "Shop"
	ui.color = ACTION_TINTS[kind]
	paintPress(ui, true)
	setPressText(ui, offer.name)
	local price = offer.price
	setText(textOf(ui.button, "price_text"), price)
	setText(textOf(ui.button, "price_shadow"), price)
	local icon = child(ui.button, "price_icon")
	local image = ui.button:GetAttribute(if offer.robux then "RobuxIcon" else "MedalIcon")
	if icon and icon:IsA("ImageLabel") and type(image) == "string" then
		icon.Image = image
	end
	-- A price with no crate behind it (the crate-free shop) shows its currency in the crate's place.
	local currencyArt = offer.icon == "Currency"
	show(guiOf(ui.button, "price_icon"), not currencyArt)
	local art = child(ui.button, "crate_icon")
	if art and art:IsA("ImageLabel") then
		local shown = if currencyArt and type(image) == "string" then image else crateArt
		if shown then
			art.Image = shown
		end
	end
end

local function fill(mask: UIGradient?, fraction: number)
	if mask then
		UiMotion.Fill(mask, Vector2.new(math.clamp(fraction, 0, 1) - BAR_EDGE, 0), FILL_SECONDS)
	end
end

local function paintStats(ui: Details, stats: { WeaponView.Stat }?, nextStats: { WeaponView.Stat }?)
	show(ui.statsFrame, stats ~= nil)
	for index, row in ui.stats do
		local stat = if stats then stats[index] else nil
		row.root.Visible = stat ~= nil
		if not stat then
			continue
		end
		local after = if nextStats then nextStats[index] else nil
		local gain = if after then (tonumber(after.value) or 0) - (tonumber(stat.value) or 0) else 0
		setText(row.title, stat.label)
		setText(row.number, if gain > 0 then `{stat.value} <font color="{GAIN_COLOR}">+{gain}</font>` else stat.value)
		fill(row.mask, stat.fraction)
		fill(row.nextMask, if after then after.fraction else stat.fraction)
	end
end

local function levelOf(id: string): number
	return Loader.WeaponLevelsController:GetLevel(id)
end

local function xpOf(id: string): number
	return Loader.WeaponLevelsController:GetXp(id)
end

local function tint(target: Instance, color: Color3)
	if target:IsA("ImageLabel") or target:IsA("ImageButton") then
		(target :: any).ImageColor3 = color
	elseif target:IsA("GuiObject") then
		target.BackgroundColor3 = color
	end
end

-- Reached levels are green, the next one blue (gold READY! once it can be bought), and the ones after it locked;
-- a link between two reached levels is lit.
local function paintTrack(ui: Upgrade, level: number, ready: boolean)
	local palette = ui.palette
	local seen = 0
	for _, pip in ui.pips do
		if not pip.isPip then
			pip.item.Visible = seen >= 1 and seen < WeaponUpgradeConfig.MaxLevel
			tint(pip.item, if seen < level then palette.reached else palette.locked)
			continue
		end
		seen += 1
		pip.item.Visible = seen <= WeaponUpgradeConfig.MaxLevel
		local isNext = seen == level + 1
		local locked = seen > level + 1
		local color = if seen <= level
			then palette.reached
			elseif isNext and ready then palette.ready
			elseif isNext then palette.next
			else palette.locked
		if pip.fill then
			tint(pip.fill, color)
		end
		tint(pip.item, color:Lerp(BLACK, RIM_SHADE))
		show(pip.lock, locked)
		setText(pip.text, if isNext and ready then "READY!" else `LV {seen}`, if locked then palette.lockedText else WHITE)
	end
end

-- A row of authored star_1..star_3 images: earned stars lit, the rest dark.
local function paintStars(row: GuiObject?, stars: number, visible: boolean)
	if not row then
		return
	end
	row.Visible = visible
	for index = 1, #MasteryConfig.Stars do
		local star = row:FindFirstChild(`star_{index}`)
		if star and star:IsA("ImageLabel") then
			star.ImageColor3 = if index <= stars then WHITE else STAR_UNLIT
		end
	end
end

local function paintProgressButtons(entry: Entry?)
	local mastery = masteryButton
	local weaponId = if entry and currentTab == "Weapons" and entry.info.level then entry.id else nil
	if mastery then
		mastery.Visible = weaponId ~= nil
		local stars = if weaponId then Loader.MasteryController:Stars(weaponId) else 0
		setText(textOf(mastery, "button_text"), `MASTERY ★{stars}/{#MasteryConfig.Stars}`)
		Badge.Set(guiOf(mastery, "badge"), if weaponId then Loader.MasteryController:Claimable(weaponId) else 0)
	end
	local collection = collectionButton
	if collection then
		setText(textOf(collection, "button_text"), `COLLECTION LV {Loader.CollectionController:Level()}`)
		Badge.Set(guiOf(collection, "badge"), Loader.CollectionController:Claimable())
	end
end

-- An unlocked weapon shows its level chip, track and XP row with the Robux SKIP, and the upgrade button in the XP
-- row's place once it has the XP; anything else hides them.
local function paintUpgrade(entry: Entry)
	local ui = upgrade
	if not ui then
		return
	end
	local level = if currentTab == "Weapons" then entry.info.level else nil
	show(ui.panel, level ~= nil)
	show(ui.track, level ~= nil)
	show(ui.row, level ~= nil)
	if not level then
		return
	end
	local id = entry.id
	local needed = WeaponLevel.XpForNext(level)
	local xp = xpOf(id)
	local ready = needed ~= nil and xp >= needed
	paintTrack(ui, level, ready)
	show(ui.maxText, needed == nil)
	show(ui.xpRow, needed ~= nil and not ready)
	if needed then
		setText(ui.xpText, `{Format.Comma(xp)}/{Format.Comma(needed)}`)
		fill(ui.xpMask, xp / needed)
	end
	local step = WeaponUpgradeConfig.Levels[level + 1]
	show(ui.skip, not ready and step ~= nil and step.robux ~= nil)
	if step and step.robux then
		setText(ui.skipText, `SKIP {Format.Comma(step.robux)}`)
	end
	local press = ui.press
	if press then
		press.button.Visible = ready
		paintPress(press, not pending)
		setPressText(press, if pending then "UPGRADING..." else `UPGRADE TO LV {level + 1}`)
	end
end

-- The model is only swapped when the shown weapon changes, so a refresh does not restart its spin.
local function showcaseView(modelId: string?): boolean
	local view = details and details.view
	if not view then
		return false
	end
	local level = if modelId then levelOf(modelId) else nil
	local key = if modelId then `{modelId}:{level}` else nil
	if key ~= nil and key == showcaseModel then
		return view:FindFirstChildOfClass("Model") ~= nil
	end
	showcaseModel = key
	spinJanitor:Cleanup()
	local model = WeaponView.Fill(view, modelId, SHOWCASE_DISTANCE, 0, level)
	if model then
		spinJanitor:Add(WeaponView.Spin(model), "Disconnect")
	end
	return model ~= nil
end

-- While the lobby range plays the selection (a weapon's shot, an explosion's blast or an emote's pop), the info card
-- drops its showcase.
local function rangeLive(): boolean
	local range = Loader.WeaponRangeController
	local frame = root
	return frame ~= nil and frame.Visible and range ~= nil and range:Available()
end

local function showRangeView(on: boolean)
	local view = rangeView
	if not view or rangeShown == on then
		return
	end
	rangeShown = on
	-- Shown at once, so nothing behind it flashes while the camera cuts to the range; it fades on the way out.
	UiMotion.Reveal(view, on, if on then 0 else nil)
	local tag = if on and rangeWindow then rangeWindow:FindFirstChild("live_tag") else nil
	if tag and tag:IsA("GuiObject") then
		UiMotion.Pop(tag, TAG_POP)
	end
end

local function syncRange(entry: Entry?)
	local range = Loader.WeaponRangeController
	if not range then
		return
	end
	local live = entry ~= nil and rangeLive()
	-- A tank fills the open middle of the screen, so the window and its backdrop step aside for it.
	showRangeView(live and currentTab ~= "Tanks")
	if not entry or not live then
		range:Hide(PANEL_NAME)
	elseif currentTab == "Explosions" then
		range:ShowExplosion(PANEL_NAME, entry.id, rangeWindow)
	elseif currentTab == "Emotes" then
		range:ShowEmote(PANEL_NAME, entry.id, rangeWindow)
	elseif currentTab == "Tanks" then
		range:ShowTank(PANEL_NAME, entry.id, nil)
	else
		range:Show(PANEL_NAME, entry.id, rangeWindow)
	end
end

local function paintShowcase(ui: Details, entry: Entry)
	-- A weapon already shows its render in the header and plays in the range, so its showcase stays empty.
	local live = rangeLive() or (currentTab == "Weapons" and entry.image ~= nil)
	local hasModel = showcaseView(if live then nil else entry.model)
	if ui.view then
		ui.view.Visible = hasModel
		ui.view.ImageColor3 = if entry.dimmed then LOCKED_MODEL_COLOR else WHITE
	end
	local hasIcon = not live and not hasModel and entry.image ~= nil
	local icon = ui.icon
	if icon then
		icon.Image = entry.image or ""
		icon.Visible = hasIcon
		icon.ImageTransparency = if entry.dimmed then LOCKED_ICON_TRANSPARENCY else 0
	end
	local hasGlyph = not live and not hasModel and entry.glyph ~= nil
	paintGlyph(ui.glyph, entry, hasGlyph)
	show(ui.showcase, hasModel or hasIcon or hasGlyph)
end

local function paintDetails(entry: Entry?)
	local ui = details
	paintAction(entry)
	paintCrate(entry)
	if not ui then
		return
	end
	ui.card.Visible = entry ~= nil
	if not entry then
		showcaseView(nil)
		syncRange(nil)
		return
	end
	local info = entry.info
	setText(ui.name, string.upper(entry.name))
	local tier = ui.tier
	if tier then
		setText(tier, info.subtitle, WHITE)
		TextStyle.Apply(tier, TextStyle.ForName(info.subtitle) or TextStyle.Nearest(entry.color))
	end
	if ui.glow then
		ui.glow.ImageColor3 = entry.color
	end
	local heroIcon = ui.heroIcon
	if heroIcon then
		heroIcon.Image = entry.image or ""
		heroIcon.Visible = entry.image ~= nil
		heroIcon.ImageColor3 = if entry.dimmed then LOCKED_MODEL_COLOR else WHITE
	end
	paintGlyph(ui.heroGlyph, entry, entry.image == nil)
	setText(ui.blurb, info.blurb)
	-- A weapon's level reads from its chip and level panel, so the status strip is only for everything else.
	show(ui.statusStrip, info.level == nil)
	setText(ui.status, info.detail)
	show(ui.lockIcon, entry.dimmed)
	show(ui.ownedIcon, not entry.dimmed)
	paintStats(ui, info.stats, info.nextStats)
	-- Every weapon the player has shows its three mastery stars, empty until earned.
	local owned = currentTab == "Weapons" and info.level ~= nil
	paintStars(ui.stars, if owned then Loader.MasteryController:Stars(entry.id) else 0, owned)
	paintProgressButtons(entry)
	paintUpgrade(entry)
	paintShowcase(ui, entry)
	syncRange(entry)
end

local function entryById(id: string?): Entry?
	for _, entry in entries do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

-- The selected card has a solid outline; a hovered one lightens and shows it faintly.
local function paintFrame(card: GuiObject, entry: Entry)
	local hovered = hoveredId == entry.id
	local chosen = selected[currentTab] == entry.id
	local base = if entry.dimmed then entry.color:Lerp(BLACK, LOCKED_DIM) else entry.color
	if card:IsA("ImageButton") or card:IsA("ImageLabel") then
		(card :: any).ImageColor3 = if hovered then base:Lerp(WHITE, CARD_HOVER_LIGHTEN) else base
	end
	local stroke = card:FindFirstChild("select_stroke")
	if stroke and stroke:IsA("UIStroke") then
		stroke.Enabled = chosen or hovered
		stroke.Transparency = if chosen then 0 else CARD_HOVER_STROKE
	end
end

local function markSelected()
	for id, card in cards do
		local entry = entryById(id)
		if entry then
			paintFrame(card, entry)
		end
	end
end

-- Touch never sends MouseLeave, so the last hovered card is repainted when another takes over.
local function setHovered(id: string?)
	local previous = hoveredId
	hoveredId = id
	for _, key in { previous, id } do
		local card = if key then cards[key] else nil
		local entry = entryById(key)
		if card and entry then
			paintFrame(card, entry)
		end
	end
end

local function selectEntry(id: string)
	selected[currentTab] = id
	local kind = SEEN_KINDS[currentTab]
	if kind then
		Loader.SeenController:Mark(kind, id)
	end
	markSelected()
	paintDetails(entryById(id))
end

local function pick(id: string)
	if selected[currentTab] == id then
		return
	end
	selectEntry(id)
	if currentTab == "Weapons" then
		FunnelStep:Fire({ funnel = "Upgrade", step = "WeaponPicked" })
	end
	local layout, card = strip, cards[id]
	if layout and card then
		UiMotion.Pop(card, CARD_POP)
		WeaponView.ScrollTo(layout.scroller, card)
	end
	local name = details and details.name
	if name then
		UiMotion.Pop(name, NAME_POP)
	end
end

local function step(delta: number)
	local count = #entries
	if count == 0 then
		return
	end
	local index = 1
	for i, entry in entries do
		if entry.id == selected[currentTab] then
			index = i
		end
	end
	pick(entries[(index - 1 + delta) % count + 1].id)
end

local function onCardClicked(entry: Entry)
	if selected[currentTab] == entry.id then
		local action = entry.info.onAction
		if action then
			action()
		end
		return
	end
	pick(entry.id)
end

-- Cards and tabs carry a badge for what needs attention: a weapon whose XP has filled to its next upgrade, and anything
-- owned but never opened (SeenController's NEW).
local function upgradeReady(id: string): boolean
	return Loader.WeaponLevelsController:IsReady(id)
end

local function isNew(tab: string, id: string): boolean
	local kind = SEEN_KINDS[tab]
	return kind ~= nil and Loader.SeenController:IsNew(kind, id)
end

local function needsLook(tab: string, id: string): boolean
	return (tab == "Weapons" and upgradeReady(id)) or isNew(tab, id)
end

local function badgeOf(holder: Instance): GuiObject?
	local badge = holder:FindFirstChild("badge")
	if badge and badge:IsA("GuiObject") then
		return badge
	end
	log:WarnOnce(holder.Name, "%s has no `badge` frame: its upgrade/NEW count never shows", holder:GetFullName())
	return nil
end

local function paintTabBadges()
	for _, tab in tabs do
		local kind = SEEN_KINDS[tab.id]
		local count = if kind then Loader.SeenController:Count(kind) else 0
		if tab.id == "Weapons" then
			count += Loader.WeaponLevelsController:ReadyCount()
		end
		Badge.Set(badgeOf(tab.button), count)
	end
end

local function paintCard(card: GuiObject, entry: Entry)
	Badge.Set(badgeOf(card), if needsLook(currentTab, entry.id) then 1 else 0)
	setText(textOf(card, "weapon_name"), string.upper(entry.name))
	setText(textOf(card, "weapon_lvl"), entry.status)
	local owned = currentTab == "Weapons" and entry.info.level ~= nil
	paintStars(guiOf(card, "stars"), if owned then Loader.MasteryController:Stars(entry.id) else 0, owned)
	paintFrame(card, entry)
	local view = child(card, "weapon_view")
	local hasModel = false
	if view and view:IsA("ViewportFrame") then
		hasModel = view.Visible
		view.ImageColor3 = if entry.dimmed then LOCKED_MODEL_COLOR else WHITE
	end
	local icon = child(card, "weapon_icon")
	if icon and icon:IsA("ImageLabel") then
		if entry.image then
			icon.Image = entry.image
		end
		icon.Visible = not hasModel and entry.glyph == nil
		icon.ImageTransparency = if entry.dimmed then LOCKED_ICON_TRANSPARENCY else 0
	end
	paintGlyph(textOf(card, "glyph_text"), entry, true)
	show(guiOf(card, "lock_icon"), entry.dimmed)
end

local function bindCard(card: GuiObject, entry: Entry)
	local view = child(card, "weapon_view")
	if view and view:IsA("ViewportFrame") then
		-- A weapon with a render shows the picture; its 3D model is the fallback.
		local level = if entry.model then levelOf(entry.model) else nil
		view.Visible = entry.image == nil and WeaponView.Fill(view, entry.model, CARD_DISTANCE, CARD_YAW, level) ~= nil
	end
	local id = entry.id
	UiMotion.Hoverable(card, 1, CARD_PRESS)
	stripJanitor:Add(card.MouseEnter:Connect(function()
		setHovered(id)
	end), "Disconnect")
	stripJanitor:Add(card.MouseLeave:Connect(function()
		if hoveredId == id then
			setHovered(nil)
		end
	end), "Disconnect")
	-- A gamepad picks a card with A on its selection; mouse and touch go through the press below, which tells a tap
	-- from a drag along the strip.
	if card:IsA("GuiButton") then
		stripJanitor:Add(card.Activated:Connect(function()
			local current = entryById(id)
			if current and InputMode.IsGamepad() then
				onCardClicked(current)
			end
		end), "Disconnect")
		stripJanitor:Add(card.SelectionGained:Connect(function()
			setHovered(id)
		end), "Disconnect")
	end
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
		local current = entryById(id)
		if pointer and start and current and (input.Position - start).Magnitude <= CLICK_SLOP then
			onCardClicked(current)
		end
	end), "Disconnect")
end

-- Cards are only rebuilt when the tab's list changes, so the replies to the requests made on open repaint them
-- in place instead of flickering the strip and cutting its stagger short.
local function fillStrip()
	local layout = strip
	if not layout then
		return
	end
	local ids = {}
	for _, entry in entries do
		table.insert(ids, entry.id)
	end
	local key = `{currentTab}:{table.concat(ids, ",")}`
	if key ~= shownCards then
		shownCards = key
		stripJanitor:Cleanup()
		table.clear(cards)
		for index, entry in entries do
			local card = CardKit.Clone(layout.card, layout.scroller, index, stripJanitor)
			bindCard(card, entry)
			cards[entry.id] = card
		end
	end
	for _, entry in entries do
		local card = cards[entry.id]
		if card then
			paintCard(card, entry)
		end
	end
end

local render: () -> ()

local function notify(text: string, kind: string)
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(text, kind)
	end
end

local function requestUpgrade(id: string)
	local needed = WeaponLevel.XpForNext(levelOf(id))
	if pending or not needed or xpOf(id) < needed then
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

function render()
	local frame = root
	if not frame or not frame.Visible then
		return
	end
	local count: string
	if currentTab == "Explosions" then
		entries, count = WeaponsPanelEntries.Explosions(cosmetics)
	elseif currentTab == "Emotes" then
		entries, count = WeaponsPanelEntries.Emotes()
	elseif currentTab == "Tanks" then
		entries, count = WeaponsPanelEntries.Tanks(cosmetics)
	else
		entries, count = WeaponsPanelEntries.Weapons()
	end
	setText(countLabel, count)
	fillStrip()
	paintTabBadges()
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
		paintDetails(nil)
	end
end

local function paintTabs()
	for _, tab in tabs do
		local active = tab.id == currentTab
		local outline = tab.button:FindFirstChild(ACTIVE_OUTLINE_NAME)
		if outline and outline:IsA("UIStroke") then
			outline.Enabled = active
		end
		if tab.button:IsA("ImageButton") then
			local image = if active then activeImage else inactiveImage
			if image then
				tab.button.Image = image
			else
				local color = if active then tab.color else tab.color:Lerp(BLACK, INACTIVE_TAB_DARKEN)
				TweenService:Create(tab.button, TAB_TWEEN, { ImageColor3 = color }):Play()
			end
		end
		TweenService:Create(tab.scale, TAB_TWEEN, { Scale = if active then 1 else INACTIVE_TAB_SCALE }):Play()
	end
end

local function selectTab(id: string)
	currentTab = id
	paintTabs()
	local layout = strip
	if layout then
		layout.scroller.CanvasPosition = Vector2.zero
	end
	render()
	if layout then
		UiMotion.StaggerChildren(layout.scroller)
		WeaponView.ScrollSoon(layout.scroller, function()
			return cards[selected[currentTab]]
		end)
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
	FunnelStep:Fire({ funnel = "Upgrade", step = "PanelOpened" })
	-- Opened from the HUD it goes straight to the first weapon waiting to be upgraded, else the first new one; opened
	-- on a tab, to that tab's first new item.
	local function focusFirst(tab: string, list: { Entry }, test: (string) -> boolean): boolean
		for _, entry in list do
			if test(entry.id) then
				currentTab = tab
				selected[tab] = entry.id
				return true
			end
		end
		return false
	end
	if not openTarget then
		local weapons = WeaponsPanelEntries.Weapons()
		if not focusFirst("Weapons", weapons, upgradeReady) then
			focusFirst("Weapons", weapons, function(id)
				return isNew("Weapons", id)
			end)
		end
	elseif not openId and SEEN_KINDS[currentTab] then
		local tab = currentTab
		local list = if tab == "Tanks" then WeaponsPanelEntries.Tanks(cosmetics)
			elseif tab == "Explosions" then WeaponsPanelEntries.Explosions(cosmetics)
			else WeaponsPanelEntries.Weapons()
		focusFirst(tab, list, function(id)
			return isNew(tab, id)
		end)
	end
	openTarget, openId = false, nil
	selectTab(currentTab)
end

local function slides(): { UiMotion.Slide }
	local list: { UiMotion.Slide } = {}
	local frame = root
	for name, from in SLIDES do
		local part = guiOf(frame, name)
		if part then
			table.insert(list, { target = part, from = from, delay = #list * SLIDE_STEP })
		end
	end
	return list
end

local function stopPointing()
	pointerToken += 1
	if pointer then
		GuidePointer.Show(pointer, nil)
	end
end

local function close()
	stopPointing()
	if root then
		root.Visible = false
	end
	spinJanitor:Cleanup()
	stripJanitor:Cleanup()
	table.clear(cards)
	shownCards = ""
	showcaseModel = nil
	syncRange(nil)
end

local function bindTabs(tabsFrame: Instance?)
	if not tabsFrame then
		return
	end
	local active, inactive = tabsFrame:GetAttribute(ACTIVE_IMAGE_ATTRIBUTE), tabsFrame:GetAttribute(INACTIVE_IMAGE_ATTRIBUTE)
	activeImage = if type(active) == "string" and active ~= "" then active else nil
	inactiveImage = if type(inactive) == "string" and inactive ~= "" then inactive else nil
	for _, spec in TABS do
		local button = tabsFrame:FindFirstChild(spec.button)
		if not button or not button:IsA("GuiButton") then
			continue
		end
		-- Its own UIScale also keeps UiMotion's hover grow off the tab, as on the garage tabs.
		local scale = button:FindFirstChildOfClass("UIScale")
		if not scale then
			local created = Instance.new("UIScale")
			created.Name = "Tab"
			created.Parent = button
			scale = created
		end
		table.insert(tabs, {
			id = spec.id,
			button = button,
			color = if button:IsA("ImageButton") then button.ImageColor3 else WHITE,
			scale = scale :: UIScale,
		})
		janitor:Add(button.Activated:Connect(function()
			selectTab(spec.id)
		end), "Disconnect")
	end
end

local function barMask(row: Instance, name: string): UIGradient?
	local bar = child(row, "ProgressBar/barbkg")
	local target = bar and bar:FindFirstChild(name)
	if not target then
		return nil
	end
	local mask = target:FindFirstChildWhichIsA("UIGradient") or UiTheme.New("UIGradient", { Name = "Fill" }, target)
	mask.Transparency = BAR_MASK
	mask.Rotation = 0
	mask.Offset = Vector2.new(-BAR_EDGE, 0)
	return mask
end

-- The level track's pips and the arrows between them, in their authored order.
local function bindPips(track: Instance?): { Pip }
	local items: { GuiObject } = {}
	local children: { Instance } = if track then track:GetChildren() else {}
	for _, item in children do
		if item:IsA("GuiObject") and (item.Name == "button_background" or item.Name == "next_text") then
			table.insert(items, item)
		end
	end
	table.sort(items, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	local pips: { Pip } = {}
	for _, item in items do
		local button = item:FindFirstChild("level_button")
		local lock = button and button:FindFirstChild("lock_icon")
		table.insert(pips, {
			item = item,
			isPip = item.Name == "button_background",
			fill = if button and button:IsA("GuiObject") then button else nil,
			text = textOf(button, "button_text"),
			lock = if lock and lock:IsA("GuiObject") then lock else nil,
		})
	end
	return pips
end

local function paletteOf(track: Instance?): Palette
	local function color(name: string): Color3
		local value = if track then track:GetAttribute(name) else nil
		return if typeof(value) == "Color3" then value else TRACK_COLORS[name]
	end
	return {
		reached = color("ReachedColor"),
		next = color("NextColor"),
		ready = color("ReadyColor"),
		locked = color("LockedColor"),
		lockedText = color("LockedTextColor"),
	}
end

-- The usual hover grow and press squash, bound before UiMotion.Buttons(frame) so it is not bound twice.
local function bindPress(button: GuiButton): Press
	local inactive = button:GetAttribute(INACTIVE_COLOR_ATTRIBUTE)
	button.AutoButtonColor = false
	UiMotion.Hoverable(button)
	local scale = button:FindFirstChildOfClass("UIScale")
	-- A button hidden under the mouse never gets MouseLeave, so it would come back grown.
	janitor:Add(button:GetPropertyChangedSignal("Visible"):Connect(function()
		if scale and not button.Visible then
			scale.Scale = 1
		end
	end), "Disconnect")
	local text = textOf(button, "button_text")
	-- The label and its shadow sit in one `label` frame, so they pulse together.
	local holder = guiOf(button, "label")
	return {
		button = button,
		text = text,
		shadow = textOf(button, "button_text_shadow"),
		pulse = holder or text,
		color = if button:IsA("ImageButton") then button.ImageColor3 else WHITE,
		inactive = if typeof(inactive) == "Color3" then inactive else DEFAULT_INACTIVE_COLOR,
	}
end

local function bindUpgrade(card: GuiObject): Upgrade
	local row = guiOf(card, "upgrade_buttons")
	local xpRow = guiOf(row, "xp_row")
	local skip = guiOf(row, "upgrade_button_red")
	if skip and skip:IsA("GuiButton") then
		janitor:Add(skip.Activated:Connect(function()
			local id = selected.Weapons
			if currentTab == "Weapons" and id and WeaponLevel.XpForNext(levelOf(id)) then
				PromptProduct:Fire({ kind = "weaponUpgrade", weaponId = id })
			end
		end), "Disconnect")
	end
	local found = child(row, "upgrade_button")
	local press = if found and found:IsA("GuiButton") then bindPress(found) else nil
	if press then
		janitor:Add(press.button.Activated:Connect(function()
			local id = selected.Weapons
			if currentTab == "Weapons" and id then
				requestUpgrade(id)
			end
		end), "Disconnect")
	end
	local track = guiOf(card, "buttons_frame")
	return {
		panel = guiOf(card, "level_panel"),
		track = track,
		pips = bindPips(track),
		palette = paletteOf(track),
		row = row,
		xpRow = xpRow,
		xpText = textOf(xpRow, "info_number"),
		xpMask = if xpRow then barMask(xpRow, "BarMoving") else nil,
		skip = skip,
		skipText = textOf(skip, "button_text"),
		press = press,
		maxText = guiOf(row, "max_text"),
	}
end

local function playBurst(text: string)
	local ui = burst
	if not ui then
		return
	end
	ui.token += 1
	local token = ui.token
	for _, label in ui.level do
		label.Text = text
	end
	ui.root.Visible = true
	ui.pop.Scale = 0.3
	UiTheme.Tween(ui.pop, BURST_POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	if ui.flash and ui.flash:IsA("Frame") then
		ui.flash.BackgroundTransparency = BURST_FLASH
		UiTheme.Tween(ui.flash, BURST_FLASH_SECONDS, { BackgroundTransparency = 1 })
	end
	if ui.rays then
		ui.rays.Rotation = 0
		UiTheme.Tween(ui.rays, BURST_POP_SECONDS + BURST_HOLD_SECONDS, { Rotation = BURST_RAYS_DEGREES }, Enum.EasingStyle.Linear)
	end
	Sfx.Play(BURST_SOUND)
	task.delay(BURST_POP_SECONDS + BURST_HOLD_SECONDS, function()
		if ui.token ~= token then
			return
		end
		local out = TweenInfo.new(BURST_OUT_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		TweenService:Create(ui.pop, out, { Scale = 0 }):Play()
		task.delay(BURST_OUT_SECONDS, function()
			if ui.token == token then
				ui.root.Visible = false
			end
		end)
	end)
end

local function celebrate(weaponId: string, level: number)
	local ui = upgrade
	if not ui or currentTab ~= "Weapons" or selected.Weapons ~= weaponId then
		return
	end
	local seen = 0
	for _, pip in ui.pips do
		if pip.isPip then
			seen += 1
			if seen == level then
				UiMotion.Pop(pip.item, PIP_POP)
			end
		end
	end
	local card = cards[weaponId]
	if card then
		UiMotion.Pop(card, CARD_POP)
	end
	playBurst(`LVL {level}`)
end

local function onUpgradeResult(data: any)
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

local function bindDetails(card: GuiObject): Details
	local view = child(card, "preview_view")
	-- The sample model left in the showcase for editing in Studio must never show in game.
	if view and view:IsA("ViewportFrame") then
		WeaponView.Fill(view, nil, SHOWCASE_DISTANCE, 0)
	end
	local icon = child(card, "preview_icon")
	local heroIcon = child(card, "hero_icon")
	local glow = child(card, "glow")
	local statsFrame = guiOf(card, "stats")
	local stats: { StatUi } = {}
	for _, name in STAT_NAMES do
		local row = guiOf(statsFrame, name)
		if not row then
			continue
		end
		local bar = child(child(row, "ProgressBar/barbkg"), "BarMoving")
		local number = textOf(row, "info_number")
		if number then
			number.RichText = true
		end
		table.insert(stats, {
			root = row,
			title = textOf(row, "info_text"),
			number = number,
			mask = bar and bar:FindFirstChildWhichIsA("UIGradient"),
			nextMask = barMask(row, "BarNext"),
		})
	end
	local statusStrip = guiOf(card, "status_strip")
	local tier = textOf(card, "tier_text")
	return {
		card = card,
		name = textOf(card, "name_text"),
		tier = tier,
		heroIcon = if heroIcon and heroIcon:IsA("ImageLabel") then heroIcon else nil,
		heroGlyph = textOf(card, "hero_glyph"),
		glow = if glow and glow:IsA("ImageLabel") then glow else nil,
		blurb = textOf(card, "blurb_text"),
		statusStrip = statusStrip,
		status = textOf(statusStrip, "status_text"),
		lockIcon = guiOf(statusStrip, "lock_icon"),
		ownedIcon = guiOf(statusStrip, "owned_icon"),
		showcase = guiOf(card, "showcase"),
		view = if view and view:IsA("ViewportFrame") then view else nil,
		icon = if icon and icon:IsA("ImageLabel") then icon else nil,
		glyph = textOf(card, "preview_glyph"),
		statsFrame = statsFrame,
		stats = stats,
		stars = guiOf(card, "stars"),
	}
end

local function bindAction(button: Instance?)
	if not button or not button:IsA("GuiButton") then
		return
	end
	actionUi = bindPress(button)
	actionHome = button.Position
	actionIcon = guiOf(button, "button_icon")
	table.clear(actionTextHome)
	for _, name in { "button_text", "button_text_shadow" } do
		local label = textOf(button, name)
		if label then
			actionTextHome[label] = { position = label.Position, size = label.Size }
		end
	end
	janitor:Add(button.Activated:Connect(function()
		local entry = entryById(selected[currentTab])
		local action = if entry then entry.info.onAction else nil
		if action then
			action()
		end
	end), "Disconnect")
end

-- The masks around the live preview each show their own slice of one backdrop picture spread over all of them
-- (cropped to cover, like a background), so its grid runs on unbroken across their seams.
local function fitMasks(view: GuiObject)
	local art = view:GetAttribute(ART_SIZE_ATTRIBUTE)
	if typeof(art) ~= "Vector2" then
		return
	end
	local masks: { ImageLabel } = {}
	for _, name in MASK_NAMES do
		local mask = view:FindFirstChild(name)
		if mask and mask:IsA("ImageLabel") then
			table.insert(masks, mask)
		end
	end
	local function fit()
		local low, high = Vector2.new(math.huge, math.huge), Vector2.new(-math.huge, -math.huge)
		for _, mask in masks do
			low = low:Min(mask.AbsolutePosition)
			high = high:Max(mask.AbsolutePosition + mask.AbsoluteSize)
		end
		local span = high - low
		if span.X <= 0 or span.Y <= 0 then
			return
		end
		local scale = math.max(span.X / art.X, span.Y / art.Y)
		local origin = (art - span / scale) / 2
		for _, mask in masks do
			mask.ImageRectOffset = origin + (mask.AbsolutePosition - low) / scale
			mask.ImageRectSize = mask.AbsoluteSize / scale
		end
	end
	for _, mask in masks do
		janitor:Add(mask:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit), "Disconnect")
	end
	janitor:Add(view:GetPropertyChangedSignal("Visible"):Connect(fit), "Disconnect")
	fit()
end

local function bindBurst(frame: Instance)
	local root = guiOf(frame, BURST_NAME)
	if not root then
		burst = nil
		return
	end
	root.Visible = false
	local pop = root:FindFirstChildOfClass("UIScale") or UiTheme.New("UIScale", { Name = "Pop" }, root)
	local level = {}
	for _, name in { "level_text", "level_shadow" } do
		local label = textOf(root, name)
		if label then
			table.insert(level, label)
		end
	end
	local title = textOf(root, "title")
	if title then
		TextStyle.Apply(title, BURST_TITLE_STYLE)
	end
	local levelText = textOf(root, "level_text")
	if levelText then
		TextStyle.Apply(levelText, BURST_LEVEL_STYLE)
	end
	burst = {
		root = root,
		pop = pop,
		flash = guiOf(root, "flash"),
		rays = guiOf(root, "rays"),
		level = level,
		token = 0,
	}
end

local function bindCrate(button: Instance?)
	if not button or not button:IsA("GuiButton") then
		return
	end
	crateUi = bindPress(button)
	crateHome = button.Position
	local art = child(button, "crate_icon")
	crateArt = if art and art:IsA("ImageLabel") then art.Image else nil
	button.Visible = false
	janitor:Add(button.Activated:Connect(function()
		local entry = entryById(selected[currentTab])
		local offer = if entry then entry.info.crate else nil
		if offer then
			offer.run()
		end
	end), "Disconnect")
end

local function connectButton(frame: Instance, name: string, onClick: () -> ())
	local button = child(frame, name)
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	pointer = if gui:IsA("ScreenGui") then GuidePointer.Bind(gui) else nil
	local frame = gui:FindFirstChild(ROOT_NAME)
	local scroller = child(frame, "list")
	local card = guiOf(frame, "info_card")
	if not frame or not frame:IsA("GuiObject") or not scroller or not scroller:IsA("ScrollingFrame") or not card then
		warn(`[WeaponsPanelController] {GUI_NAME}/{ROOT_NAME} is missing its list or info_card`)
		return false
	end
	local layout = WeaponView.CaptureStrip(scroller, CARD_MARKER)
	if not layout then
		warn(`[WeaponsPanelController] {GUI_NAME}/{ROOT_NAME}/list has no card holding {CARD_MARKER}`)
		return false
	end
	janitor:Add(layout.card, "Destroy")
	-- A card's own UIScale keeps UiMotion.Buttons' hover grow off it; bindCard gives it the strip's hover instead.
	UiTheme.New("UIScale", { Name = "Motion" }, layout.card)
	strip = layout
	frame.Visible = false
	root = frame
	rangeView = guiOf(frame, "range_view")
	rangeWindow = guiOf(frame, "range_window")
	if rangeView then
		rangeView.Visible = false
		fitMasks(rangeView)
	end
	countLabel = textOf(frame, "summary_text")
	local mastery = child(frame, "mastery_button")
	masteryButton = if mastery and mastery:IsA("GuiButton") then mastery else nil
	if masteryButton then
		janitor:Add(masteryButton.Activated:Connect(function()
			local id = selected.Weapons
			if currentTab == "Weapons" and id then
				Loader.MasteryController:Open(id)
			end
		end), "Disconnect")
	end
	local collection = child(frame, "collection_button")
	collectionButton = if collection and collection:IsA("GuiButton") then collection else nil
	if collectionButton then
		janitor:Add(collectionButton.Activated:Connect(function()
			Loader.CollectionController:Open()
		end), "Disconnect")
	end
	details = bindDetails(card)
	upgrade = bindUpgrade(card)
	bindAction(child(frame, "action_button"))
	bindCrate(child(frame, "crate_button"))
	bindBurst(frame)
	bindTabs(child(frame, "tabs"))
	for _, connection in WeaponView.FitSlices(frame) do
		janitor:Add(connection, "Disconnect")
	end
	local fit = WeaponView.FitCanvas(scroller)
	if fit then
		janitor:Add(fit, "Disconnect")
	end
	UiMotion.Buttons(frame)
	connectButton(frame, "left_button", function()
		step(-1)
	end)
	connectButton(frame, "right_button", function()
		step(1)
	end)
	connectButton(frame, "close", function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	return true
end

-- Opens the panel on a tab (Tanks, Weapons, Explosions or Emotes), with `id` picked if given.
function WeaponsPanelController:Show(tab: string, id: string?)
	if id then
		selected[tab] = id
	end
	if LobbyPanels.Current() == PANEL_NAME then
		selectTab(tab)
		return
	end
	openTarget, openId = true, id
	currentTab = tab
	local lobby = Loader.LobbyController
	if lobby then
		lobby:OpenDesigned(PANEL_NAME)
	end
end

function WeaponsPanelController:ShowWeapon(weaponId: string)
	self:Show("Weapons", weaponId)
end

function WeaponsPanelController:ShowSkin(skinId: string)
	self:Show("Tanks", skinId)
end

function WeaponsPanelController:ShowExplosion(explosionId: string)
	self:Show("Explosions", explosionId)
end

-- The button under the picked card (EQUIP, UPGRADE, BUY...), for the lobby guide to point at.
function WeaponsPanelController:ActionButton(): GuiObject?
	local ui = actionUi
	return if ui then ui.button else nil
end

-- Opens `weaponId` and points at how to level it: its UPGRADE button when the XP is in, else its XP bar, for
-- POINT_SECONDS (or until the panel closes).
function WeaponsPanelController:PointUpgrade(weaponId: string)
	self:Show("Weapons", weaponId)
	stopPointing()
	local token = pointerToken
	task.delay(POINT_DELAY, function()
		local ui, ring = upgrade, pointer
		if token ~= pointerToken or not ui or not ring or not root or not root.Visible then
			return
		end
		local press = ui.press
		local target = if press and press.button.Visible then press.button else ui.xpRow or ui.panel
		if not target then
			return
		end
		if ui.panel then
			UiMotion.Pop(ui.panel, POINT_POP)
		end
		GuidePointer.Show(ring, target)
		task.delay(POINT_SECONDS, function()
			if token == pointerToken then
				stopPointing()
			end
		end)
	end)
end

function WeaponsPanelController:UpgradeButton(): GuiObject?
	local ui = upgrade
	local press = ui and ui.press
	return if press then press.button else nil
end

function WeaponsPanelController:Init() end

function WeaponsPanelController:Start()
	if not bind() then
		return
	end
	janitor:Add(stripJanitor, "Destroy")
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
	-- Stars show on every card and beside the name, so a mastery change repaints the lot.
	janitor:Add(Loader.MasteryController.Changed:Connect(render) :: any, "Disconnect")
	janitor:Add(Loader.CollectionController.Changed:Connect(function()
		paintProgressButtons(entryById(selected[currentTab]))
	end) :: any, "Disconnect")
	-- Deferred: opening a card marks it seen, which fires this from inside the selection.
	janitor:Add(Loader.SeenController.Changed:Connect(function()
		task.defer(function()
			paintTabBadges()
			for id, card in cards do
				Badge.Set(badgeOf(card), if needsLook(currentTab, id) then 1 else 0)
			end
		end)
	end) :: any, "Disconnect")
	janitor:Add(UpgradeResult.OnClientEvent:Connect(onUpgradeResult), "Disconnect")
	janitor:Add(Players.LocalPlayer:GetAttributeChangedSignal(POLICY_ATTRIBUTE):Connect(render), "Disconnect")
	ShopText.OnPricesChanged(render)

	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
		slides = slides,
		-- The weapon range plays in the world in the middle of the screen, so the world stays unblurred.
		sharp = true,
		tabs = function(step: number)
			local ids, shown = {}, {}
			for _, tab in tabs do
				table.insert(ids, tab.id)
				shown[tab.id] = tab.button.Visible
			end
			local nextTab = LobbyPanels.Step(ids, currentTab, step, function(id)
				return shown[id]
			end)
			if nextTab ~= currentTab then
				selectTab(nextTab)
			end
		end,
	})
end

return WeaponsPanelController
