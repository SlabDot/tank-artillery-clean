--!strict
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")
local UiMotion = require("../../Core/Ui/UiMotion")
local GuidePointer = require("../../Core/Guide/GuidePointer")
local WeaponsPanelEntries = require("./WeaponsPanelEntries")
local Kit = require("./WeaponsPanelKit")

local UpgradeWeapon = Packet("UpgradeWeapon")
local PromptProduct = Packet("PromptProduct")

-- Point: wait for the panel to open, then ring the target for this long.
local POINT = {
	Delay = 0.45,
	Seconds = 4,
	Pop = 1.08,
}
-- The authored `level_up` burst over the live preview: it pops in with a flash, its rays turn, then it shrinks away.
local BURST_NAME = "level_up"
local BURST = {
	PopSeconds = 0.4,
	HoldSeconds = 1.4,
	OutSeconds = 0.25,
	Flash = 0.3,
	FlashSeconds = 0.5,
	RaysDegrees = 90,
	Sound = "Reveal_Chime",
	TitleStyle = "Fire",
	LevelStyle = "ComicGold",
}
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
local PIP_POP = 1.3
-- A dropped reply must not lock the upgrade button for the rest of the session.
local PENDING_TIMEOUT = 4

type Entry = WeaponsPanelEntries.Entry
type Press = Kit.Press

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

type Burst = {
	root: GuiObject,
	pop: UIScale,
	flash: GuiObject?,
	rays: GuiObject?,
	level: { TextLabel },
	token: number,
}

export type Hooks = {
	janitor: Janitor.Janitor,
	selectedWeapon: () -> string?,
	weaponsOpen: () -> boolean,
	panelOpen: () -> boolean,
	popCard: (id: string) -> (),
	render: () -> (),
}

local WeaponsPanelUpgrade = {}

local hooks: Hooks? = nil
local upgrade: Upgrade? = nil
local burst: Burst? = nil
-- The gold ring that points at a weapon's XP bar or upgrade button when another panel sends the player here.
local pointer: GuidePointer.Pointer? = nil
local pointerToken = 0
local pending = false
local pendingToken = 0

local function xpOf(id: string): number
	return Loader.WeaponLevelsController:GetXp(id)
end

local function render()
	if hooks then
		hooks.render()
	end
end

local function notify(text: string, kind: string)
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(text, kind)
	end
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
		tint(pip.item, color:Lerp(Kit.BLACK, RIM_SHADE))
		Kit.Show(pip.lock, locked)
		local textColor = if locked then palette.lockedText else Kit.WHITE
		Kit.SetText(pip.text, if isNext and ready then "READY!" else `LV {seen}`, textColor)
	end
end

local function requestUpgrade(id: string)
	local needed = WeaponLevel.XpForNext(Kit.LevelOf(id))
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
			text = Kit.TextOf(button, "button_text"),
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

local function bindUpgrade(card: GuiObject, context: Hooks): Upgrade
	local janitor = context.janitor
	local row = Kit.GuiOf(card, "upgrade_buttons")
	local xpRow = Kit.GuiOf(row, "xp_row")
	local skip = Kit.GuiOf(row, "upgrade_button_red")
	if skip and skip:IsA("GuiButton") then
		janitor:Add(skip.Activated:Connect(function()
			local id = context.selectedWeapon()
			if context.weaponsOpen() and id and WeaponLevel.XpForNext(Kit.LevelOf(id)) then
				PromptProduct:Fire({ kind = "weaponUpgrade", weaponId = id })
			end
		end), "Disconnect")
	end
	local found = Kit.Child(row, "upgrade_button")
	local press = if found and found:IsA("GuiButton") then Kit.BindPress(found, janitor) else nil
	if press then
		janitor:Add(press.button.Activated:Connect(function()
			local id = context.selectedWeapon()
			if context.weaponsOpen() and id then
				requestUpgrade(id)
			end
		end), "Disconnect")
	end
	local track = Kit.GuiOf(card, "buttons_frame")
	return {
		panel = Kit.GuiOf(card, "level_panel"),
		track = track,
		pips = bindPips(track),
		palette = paletteOf(track),
		row = row,
		xpRow = xpRow,
		xpText = Kit.TextOf(xpRow, "info_number"),
		xpMask = if xpRow then Kit.BarMask(xpRow, "BarMoving") else nil,
		skip = skip,
		skipText = Kit.TextOf(skip, "button_text"),
		press = press,
		maxText = Kit.GuiOf(row, "max_text"),
	}
end

local function bindBurst(frame: Instance): Burst?
	local root = Kit.GuiOf(frame, BURST_NAME)
	if not root then
		return nil
	end
	root.Visible = false
	local pop = root:FindFirstChildOfClass("UIScale") or UiTheme.New("UIScale", { Name = "Pop" }, root)
	local level = {}
	for _, name in { "level_text", "level_shadow" } do
		local label = Kit.TextOf(root, name)
		if label then
			table.insert(level, label)
		end
	end
	local title = Kit.TextOf(root, "title")
	if title then
		TextStyle.Apply(title, BURST.TitleStyle)
	end
	local levelText = Kit.TextOf(root, "level_text")
	if levelText then
		TextStyle.Apply(levelText, BURST.LevelStyle)
	end
	return {
		root = root,
		pop = pop,
		flash = Kit.GuiOf(root, "flash"),
		rays = Kit.GuiOf(root, "rays"),
		level = level,
		token = 0,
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
	UiTheme.Tween(ui.pop, BURST.PopSeconds, { Scale = 1 }, Enum.EasingStyle.Back)
	if ui.flash and ui.flash:IsA("Frame") then
		ui.flash.BackgroundTransparency = BURST.Flash
		UiTheme.Tween(ui.flash, BURST.FlashSeconds, { BackgroundTransparency = 1 })
	end
	if ui.rays then
		ui.rays.Rotation = 0
		UiTheme.Tween(ui.rays, BURST.PopSeconds + BURST.HoldSeconds, { Rotation = BURST.RaysDegrees }, Enum.EasingStyle.Linear)
	end
	Sfx.Play(BURST.Sound)
	task.delay(BURST.PopSeconds + BURST.HoldSeconds, function()
		if ui.token ~= token then
			return
		end
		local out = TweenInfo.new(BURST.OutSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		TweenService:Create(ui.pop, out, { Scale = 0 }):Play()
		task.delay(BURST.OutSeconds, function()
			if ui.token == token then
				ui.root.Visible = false
			end
		end)
	end)
end

local function celebrate(weaponId: string, level: number)
	local ui, context = upgrade, hooks
	if not ui or not context or not context.weaponsOpen() or context.selectedWeapon() ~= weaponId then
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
	context.popCard(weaponId)
	playBurst(`LVL {level}`)
end

function WeaponsPanelUpgrade.BindPointer(gui: Instance)
	pointer = if gui:IsA("ScreenGui") then GuidePointer.Bind(gui) else nil
end

function WeaponsPanelUpgrade.Bind(frame: Instance, card: GuiObject, context: Hooks)
	hooks = context
	upgrade = bindUpgrade(card, context)
	burst = bindBurst(frame)
end

-- An unlocked weapon shows its level chip, track and XP row with the Robux SKIP, and the upgrade button in the XP
-- row's place once it has the XP; anything else hides them.
function WeaponsPanelUpgrade.Paint(entry: Entry, onWeapons: boolean)
	local ui = upgrade
	if not ui then
		return
	end
	local level = if onWeapons then entry.info.level else nil
	Kit.Show(ui.panel, level ~= nil)
	Kit.Show(ui.track, level ~= nil)
	Kit.Show(ui.row, level ~= nil)
	if not level then
		return
	end
	local id = entry.id
	local needed = WeaponLevel.XpForNext(level)
	local xp = xpOf(id)
	local ready = needed ~= nil and xp >= needed
	paintTrack(ui, level, ready)
	Kit.Show(ui.maxText, needed == nil)
	Kit.Show(ui.xpRow, needed ~= nil and not ready)
	if needed then
		Kit.SetText(ui.xpText, `{Format.Comma(xp)}/{Format.Comma(needed)}`)
		Kit.Fill(ui.xpMask, xp / needed)
	end
	local step = WeaponUpgradeConfig.Levels[level + 1]
	Kit.Show(ui.skip, not ready and step ~= nil and step.robux ~= nil)
	if step and step.robux then
		Kit.SetText(ui.skipText, `SKIP {Format.Comma(step.robux)}`)
	end
	local press = ui.press
	if press then
		press.button.Visible = ready
		Kit.PaintPress(press, not pending)
		Kit.SetPressText(press, if pending then "UPGRADING..." else `UPGRADE TO LV {level + 1}`)
	end
end

function WeaponsPanelUpgrade.OnResult(data: any)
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
	local level = tonumber(data.level) or Kit.LevelOf(weapon.id)
	notify(`{weapon.name} upgraded to LVL {level}`, "success")
	local context = hooks
	if context and context.panelOpen() then
		celebrate(weapon.id, level)
	end
end

function WeaponsPanelUpgrade.StopPointing()
	pointerToken += 1
	if pointer then
		GuidePointer.Show(pointer, nil)
	end
end

function WeaponsPanelUpgrade.Point()
	WeaponsPanelUpgrade.StopPointing()
	local token = pointerToken
	task.delay(POINT.Delay, function()
		local ui, ring, context = upgrade, pointer, hooks
		if token ~= pointerToken or not ui or not ring or not context or not context.panelOpen() then
			return
		end
		local press = ui.press
		local target = if press and press.button.Visible then press.button else ui.xpRow or ui.panel
		if not target then
			return
		end
		if ui.panel then
			UiMotion.Pop(ui.panel, POINT.Pop)
		end
		GuidePointer.Show(ring, target)
		task.delay(POINT.Seconds, function()
			if token == pointerToken then
				WeaponsPanelUpgrade.StopPointing()
			end
		end)
	end)
end

function WeaponsPanelUpgrade.Button(): GuiObject?
	local ui = upgrade
	local press = ui and ui.press
	return if press then press.button else nil
end

return WeaponsPanelUpgrade
