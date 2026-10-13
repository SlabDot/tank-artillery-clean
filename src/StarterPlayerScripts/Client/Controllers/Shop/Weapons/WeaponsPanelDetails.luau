--!strict
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local MasteryConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/MasteryConfig")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local Badge = require("../../Core/Ui/Badge")
local UiMotion = require("../../Core/Ui/UiMotion")
local WeaponView = require("./WeaponView")
local WeaponsPanelEntries = require("./WeaponsPanelEntries")
local Kit = require("./WeaponsPanelKit")
local WeaponsPanelRange = require("./WeaponsPanelRange")
local WeaponsPanelUpgrade = require("./WeaponsPanelUpgrade")

local NAME_POP = 1.08
-- The mastery stars swell smoothly while hovered, squash on press, and give one soft pop when a new weapon shows.
local STAR_HOVER = 1.15
local STAR_PRESS = 0.92
local STAR_POP = 1.12
local STAR_STAGGER = 0.03
local STAR_EASE = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local STAR_POP_EASE = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local SHOWCASE_DISTANCE = 2.6
local STAT_NAMES = { "stat_damage", "stat_radius", "stat_ammo" }
local GAIN_COLOR = "#8CFF5A"

local log = Log.new("WeaponsPanelController")

type Entry = WeaponsPanelEntries.Entry

type StatUi = { root: GuiObject, title: TextLabel?, number: TextLabel?, mask: UIGradient?, nextMask: UIGradient? }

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

export type Hooks = {
	tab: () -> string,
	selectedWeapon: () -> string?,
}

local WeaponsPanelDetails = {}

local spinJanitor = Janitor.new()
local hooks: Hooks? = nil
local details: Details? = nil
local masteryChip: GuiButton? = nil
-- The weapon the stars last popped for.
local hoppedFor: string? = nil
local showcaseModel: string? = nil

local function currentTab(): string
	return if hooks then hooks.tab() else "Weapons"
end

local function paintStats(ui: Details, stats: { WeaponView.Stat }?, nextStats: { WeaponView.Stat }?)
	Kit.Show(ui.statsFrame, stats ~= nil)
	for index, row in ui.stats do
		local stat = if stats then stats[index] else nil
		row.root.Visible = stat ~= nil
		if not stat then
			continue
		end
		local after = if nextStats then nextStats[index] else nil
		local gain = if after then (tonumber(after.value) or 0) - (tonumber(stat.value) or 0) else 0
		Kit.SetText(row.title, stat.label)
		local number = if gain > 0 then `{stat.value} <font color="{GAIN_COLOR}">+{gain}</font>` else stat.value
		Kit.SetText(row.number, number)
		Kit.Fill(row.mask, stat.fraction)
		Kit.Fill(row.nextMask, if after then after.fraction else stat.fraction)
	end
end

-- The model is only swapped when the shown weapon changes, so a refresh does not restart its spin.
local function showcaseView(modelId: string?): boolean
	local view = details and details.view
	if not view then
		return false
	end
	local level = if modelId then Kit.LevelOf(modelId) else nil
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

local function paintShowcase(ui: Details, entry: Entry)
	-- A weapon already shows its render in the header and plays in the range, so its showcase stays empty.
	local live = WeaponsPanelRange.Live() or (currentTab() == "Weapons" and entry.image ~= nil)
	local hasModel = showcaseView(if live then nil else entry.model)
	if ui.view then
		ui.view.Visible = hasModel
		ui.view.ImageColor3 = if entry.dimmed then Kit.LOCKED_MODEL_COLOR else Kit.WHITE
	end
	local hasIcon = not live and not hasModel and entry.image ~= nil
	local icon = ui.icon
	if icon then
		IconArt.Apply(icon, entry.image or "")
		icon.Visible = hasIcon
		icon.ImageTransparency = if entry.dimmed then Kit.LOCKED_ICON_TRANSPARENCY else 0
	end
	local hasGlyph = not live and not hasModel and entry.glyph ~= nil
	Kit.PaintGlyph(ui.glyph, entry, hasGlyph)
	Kit.Show(ui.showcase, hasModel or hasIcon or hasGlyph)
end

local function bindDetails(card: GuiObject): Details
	local view = Kit.Child(card, "preview_view")
	-- The sample model left in the showcase for editing in Studio must never show in game.
	if view and view:IsA("ViewportFrame") then
		WeaponView.Fill(view, nil, SHOWCASE_DISTANCE, 0)
	end
	local icon = Kit.Child(card, "preview_icon")
	local heroIcon = Kit.Child(card, "hero_icon")
	local glow = Kit.Child(card, "glow")
	local statsFrame = Kit.GuiOf(card, "stats")
	local stats: { StatUi } = {}
	for _, name in STAT_NAMES do
		local row = Kit.GuiOf(statsFrame, name)
		if not row then
			continue
		end
		local bar = Kit.Child(Kit.Child(row, "ProgressBar/barbkg"), "BarMoving")
		local number = Kit.TextOf(row, "info_number")
		if number then
			number.RichText = true
		end
		table.insert(stats, {
			root = row,
			title = Kit.TextOf(row, "info_text"),
			number = number,
			mask = bar and bar:FindFirstChildWhichIsA("UIGradient"),
			nextMask = Kit.BarMask(row, "BarNext"),
		})
	end
	local statusStrip = Kit.GuiOf(card, "status_strip")
	local tier = Kit.TextOf(card, "tier_text")
	return {
		card = card,
		name = Kit.TextOf(card, "name_text"),
		tier = tier,
		heroIcon = if heroIcon and heroIcon:IsA("ImageLabel") then heroIcon else nil,
		heroGlyph = Kit.TextOf(card, "hero_glyph"),
		glow = if glow and glow:IsA("ImageLabel") then glow else nil,
		blurb = Kit.TextOf(card, "blurb_text"),
		statusStrip = statusStrip,
		status = Kit.TextOf(statusStrip, "status_text"),
		lockIcon = Kit.GuiOf(statusStrip, "lock_icon"),
		ownedIcon = Kit.GuiOf(statusStrip, "owned_icon"),
		showcase = Kit.GuiOf(card, "showcase"),
		view = if view and view:IsA("ViewportFrame") then view else nil,
		icon = if icon and icon:IsA("ImageLabel") then icon else nil,
		glyph = Kit.TextOf(card, "preview_glyph"),
		statsFrame = statsFrame,
		stats = stats,
		stars = Kit.GuiOf(card, "stars"),
	}
end

local function starScales(row: Instance?): { UIScale }
	local scales = {}
	for index = 1, #MasteryConfig.Stars do
		local star = Kit.GuiOf(row, `star_{index}`)
		if star then
			local scale = star:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
			scale.Parent = star
			table.insert(scales, scale)
		end
	end
	return scales
end

local function sizeStars(scales: { UIScale }, size: number, stagger: number)
	for index, scale in scales do
		task.delay((index - 1) * stagger, function()
			TweenService:Create(scale, STAR_EASE, { Scale = size }):Play()
		end)
	end
end

local function popStars(scales: { UIScale })
	for _, scale in scales do
		scale.Scale = STAR_POP
		TweenService:Create(scale, STAR_POP_EASE, { Scale = 1 }):Play()
	end
end

-- The stars beside the weapon's name are its Mastery button, with a bar toward the next star.
local function bindMasteryChip(card: Instance, janitor: Janitor.Janitor, context: Hooks)
	local chip = Kit.Child(card, "mastery_chip")
	masteryChip = if chip and chip:IsA("GuiButton") then chip else nil
	if not masteryChip then
		log:WarnOnce("mastery_chip", "%s has no `mastery_chip` button: Mastery can't be opened", card:GetFullName())
		return
	end
	local scales = starScales(Kit.Child(masteryChip, "stars"))
	local hovered = false
	janitor:Add(masteryChip.MouseEnter:Connect(function()
		hovered = true
		sizeStars(scales, STAR_HOVER, STAR_STAGGER)
	end), "Disconnect")
	janitor:Add(masteryChip.MouseLeave:Connect(function()
		hovered = false
		sizeStars(scales, 1, 0)
	end), "Disconnect")
	janitor:Add(masteryChip.MouseButton1Down:Connect(function()
		sizeStars(scales, STAR_PRESS, 0)
	end), "Disconnect")
	janitor:Add(masteryChip.MouseButton1Up:Connect(function()
		sizeStars(scales, if hovered then STAR_HOVER else 1, 0)
	end), "Disconnect")
	janitor:Add(masteryChip.Activated:Connect(function()
		local id = context.selectedWeapon()
		if context.tab() == "Weapons" and id then
			Loader.MasteryController:Open(id)
		end
	end), "Disconnect")
end

function WeaponsPanelDetails.Bind(_frame: Instance, card: GuiObject, janitor: Janitor.Janitor, context: Hooks)
	hooks = context
	bindMasteryChip(card, janitor, context)
	details = bindDetails(card)
	janitor:Add(spinJanitor, "Destroy")
end

function WeaponsPanelDetails.PaintProgress(entry: Entry?)
	local chip = masteryChip
	local weaponId = if entry and currentTab() == "Weapons" and entry.info.level then entry.id else nil
	if not chip then
		return
	end
	chip.Visible = weaponId ~= nil
	if not weaponId then
		return
	end
	if weaponId ~= hoppedFor then
		hoppedFor = weaponId
		popStars(starScales(Kit.Child(chip, "stars")))
	end
	local mastery = Loader.MasteryController
	local fraction = mastery:NextFraction(weaponId)
	local fill = Kit.Child(chip, "fill")
	Kit.Fill(if fill then fill:FindFirstChildOfClass("UIGradient") else nil, fraction)
	local maxed = mastery:Stars(weaponId) >= #MasteryConfig.Stars
	Kit.SetText(Kit.TextOf(chip, "percent_text"), if maxed then "MAX" else `{math.floor(fraction * 100)}%`)
	local claimable = mastery:Claimable(weaponId)
	Badge.Set(Kit.GuiOf(chip, "badge"), claimable, if claimable > 0 then "!" else nil)
end

function WeaponsPanelDetails.Paint(entry: Entry?)
	local ui = details
	if not ui then
		return
	end
	local tab = currentTab()
	ui.card.Visible = entry ~= nil
	if not entry then
		showcaseView(nil)
		WeaponsPanelRange.Sync(nil, tab)
		return
	end
	local info = entry.info
	Kit.SetText(ui.name, string.upper(entry.name))
	local tier = ui.tier
	if tier then
		Kit.SetText(tier, info.subtitle, Kit.WHITE)
		TextStyle.Apply(tier, TextStyle.ForName(info.subtitle) or TextStyle.Nearest(entry.color))
	end
	if ui.glow then
		ui.glow.ImageColor3 = entry.color
	end
	local heroIcon = ui.heroIcon
	if heroIcon then
		IconArt.Apply(heroIcon, entry.image or "")
		heroIcon.Visible = entry.image ~= nil
		heroIcon.ImageColor3 = if entry.dimmed then Kit.LOCKED_MODEL_COLOR else Kit.WHITE
	end
	Kit.PaintGlyph(ui.heroGlyph, entry, entry.image == nil)
	Kit.SetText(ui.blurb, info.blurb)
	-- A weapon's level reads from its chip and level panel, so the status strip is only for everything else.
	Kit.Show(ui.statusStrip, info.level == nil)
	Kit.SetText(ui.status, info.detail)
	Kit.Show(ui.lockIcon, entry.dimmed)
	Kit.Show(ui.ownedIcon, not entry.dimmed)
	paintStats(ui, info.stats, info.nextStats)
	-- Every weapon the player has shows its three mastery stars, empty until earned.
	local owned = tab == "Weapons" and info.level ~= nil
	Kit.PaintStars(ui.stars, if owned then Loader.MasteryController:Stars(entry.id) else 0, owned)
	WeaponsPanelDetails.PaintProgress(entry)
	WeaponsPanelUpgrade.Paint(entry, tab == "Weapons")
	paintShowcase(ui, entry)
	WeaponsPanelRange.Sync(entry, tab)
end

function WeaponsPanelDetails.PopName()
	local name = details and details.name
	if name then
		UiMotion.Pop(name, NAME_POP)
	end
end

function WeaponsPanelDetails.Reset()
	spinJanitor:Cleanup()
	hoppedFor = nil
	showcaseModel = nil
end

return WeaponsPanelDetails
