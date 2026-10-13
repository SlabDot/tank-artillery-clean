--!strict
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local MasteryConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/MasteryConfig")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local Badge = require("../../Core/Ui/Badge")
local UiMotion = require("../../Core/Ui/UiMotion")
local WeaponsPanelEntries = require("./WeaponsPanelEntries")

local STAR_UNLIT = Color3.fromRGB(70, 74, 90)
local INACTIVE_COLOR_ATTRIBUTE = "InactiveColor"
local DEFAULT_INACTIVE_COLOR = Color3.fromRGB(140, 140, 150)
-- The bar mask's hard edge sits at 0.496, so an Offset of (fraction - 0.496) reveals exactly `fraction` of it.
local BAR_EDGE = 0.496
local FILL_SECONDS = 0.35
local BAR_MASK = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.494, 0),
	NumberSequenceKeypoint.new(0.498, 1),
	NumberSequenceKeypoint.new(1, 1),
})

type Entry = WeaponsPanelEntries.Entry

export type Press = {
	button: GuiButton,
	text: TextLabel?,
	shadow: TextLabel?,
	pulse: GuiObject?,
	color: Color3,
	inactive: Color3,
}

local WeaponsPanelKit = {}

WeaponsPanelKit.BLACK = Color3.new(0, 0, 0)
WeaponsPanelKit.WHITE = Color3.new(1, 1, 1)
WeaponsPanelKit.LOCKED_ICON_TRANSPARENCY = 0.5
WeaponsPanelKit.LOCKED_MODEL_COLOR = Color3.fromRGB(55, 55, 66)
-- The SeenController kind each tab's items are.
WeaponsPanelKit.SEEN_KINDS = { Weapons = "Weapon", Tanks = "Skin", Explosions = "Explosion" } :: { [string]: string }

local log = Log.new("WeaponsPanelController")

-- Searches the whole subtree, so the authored art can wrap the parts the code fills in.
function WeaponsPanelKit.Child(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name, true) else nil
end

function WeaponsPanelKit.TextOf(parent: Instance?, name: string): TextLabel?
	local found = WeaponsPanelKit.Child(parent, name)
	return if found and found:IsA("TextLabel") then found else nil
end

function WeaponsPanelKit.GuiOf(parent: Instance?, name: string): GuiObject?
	local found = WeaponsPanelKit.Child(parent, name)
	return if found and found:IsA("GuiObject") then found else nil
end

function WeaponsPanelKit.SetText(label: TextLabel?, text: string, color: Color3?)
	if not label then
		return
	end
	label.Text = text
	if color then
		label.TextColor3 = color
	end
end

function WeaponsPanelKit.Show(item: GuiObject?, visible: boolean)
	if item then
		item.Visible = visible
	end
end

function WeaponsPanelKit.Fill(mask: UIGradient?, fraction: number)
	if mask then
		UiMotion.Fill(mask, Vector2.new(math.clamp(fraction, 0, 1) - BAR_EDGE, 0), FILL_SECONDS)
	end
end

function WeaponsPanelKit.BarMask(row: Instance, name: string): UIGradient?
	local bar = WeaponsPanelKit.Child(row, "ProgressBar/barbkg")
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

function WeaponsPanelKit.PaintPress(ui: Press, enabled: boolean)
	ui.button.Active = enabled
	if ui.button:IsA("ImageButton") then
		ui.button.ImageColor3 = if enabled then ui.color else ui.inactive
	end
end

function WeaponsPanelKit.SetPressText(ui: Press, text: string)
	WeaponsPanelKit.SetText(ui.text, text)
	WeaponsPanelKit.SetText(ui.shadow, text)
end

-- The usual hover grow and press squash, bound before UiMotion.Buttons(frame) so it is not bound twice.
function WeaponsPanelKit.BindPress(button: GuiButton, janitor: Janitor.Janitor): Press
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
	local text = WeaponsPanelKit.TextOf(button, "button_text")
	-- The label and its shadow sit in one `label` frame, so they pulse together.
	local holder = WeaponsPanelKit.GuiOf(button, "label")
	return {
		button = button,
		text = text,
		shadow = WeaponsPanelKit.TextOf(button, "button_text_shadow"),
		pulse = holder or text,
		color = if button:IsA("ImageButton") then button.ImageColor3 else WeaponsPanelKit.WHITE,
		inactive = if typeof(inactive) == "Color3" then inactive else DEFAULT_INACTIVE_COLOR,
	}
end

function WeaponsPanelKit.PaintGlyph(label: TextLabel?, entry: Entry, visible: boolean)
	if not label then
		return
	end
	label.Visible = visible and entry.glyph ~= nil
	label.Text = entry.glyph or ""
	if entry.glyphColor then
		label.TextColor3 = entry.glyphColor
	end
	label.TextTransparency = if entry.dimmed then WeaponsPanelKit.LOCKED_ICON_TRANSPARENCY else 0
end

-- A row of authored star_1..star_3 images: earned stars lit, the rest dark.
function WeaponsPanelKit.PaintStars(row: GuiObject?, stars: number, visible: boolean)
	if not row then
		return
	end
	row.Visible = visible
	for index = 1, #MasteryConfig.Stars do
		local star = row:FindFirstChild(`star_{index}`)
		if star and star:IsA("ImageLabel") then
			star.ImageColor3 = if index <= stars then WeaponsPanelKit.WHITE else STAR_UNLIT
		end
	end
end

function WeaponsPanelKit.LevelOf(id: string): number
	return Loader.WeaponLevelsController:GetLevel(id)
end

-- Cards and tabs carry a badge for what needs attention: a weapon whose XP has filled to its next upgrade, and anything
-- owned but never opened (SeenController's NEW).
function WeaponsPanelKit.UpgradeReady(id: string): boolean
	return Loader.WeaponLevelsController:IsReady(id)
end

function WeaponsPanelKit.IsNew(tab: string, id: string): boolean
	local kind = WeaponsPanelKit.SEEN_KINDS[tab]
	return kind ~= nil and Loader.SeenController:IsNew(kind, id)
end

local NEW_TEXT = "NEW"
local UPGRADE_TEXT = "UP"

-- What a card's or tab's badge says: NEW wins over an upgrade waiting, and nothing hides it.
function WeaponsPanelKit.BadgeText(new: boolean, upgrade: boolean): string?
	return if new then NEW_TEXT elseif upgrade then UPGRADE_TEXT else nil
end

function WeaponsPanelKit.PaintBadge(holder: Instance, new: boolean, upgrade: boolean)
	local text = WeaponsPanelKit.BadgeText(new, upgrade)
	Badge.Set(WeaponsPanelKit.BadgeOf(holder), if text then 1 else 0, text)
end

function WeaponsPanelKit.PaintCardBadge(card: Instance, tab: string, id: string)
	WeaponsPanelKit.PaintBadge(card, WeaponsPanelKit.IsNew(tab, id), tab == "Weapons" and WeaponsPanelKit.UpgradeReady(id))
end

function WeaponsPanelKit.BadgeOf(holder: Instance): GuiObject?
	local badge = holder:FindFirstChild("badge")
	if badge and badge:IsA("GuiObject") then
		return badge
	end
	log:WarnOnce(holder.Name, "%s has no `badge` frame: its NEW/UP badge never shows", holder:GetFullName())
	return nil
end

return WeaponsPanelKit
