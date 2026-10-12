--!strict
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local CardKit = require("../../Lobby/CardKit")
local Badge = require("../../Core/Ui/Badge")
local InputMode = require("../../Core/System/InputMode")
local UiMotion = require("../../Core/Ui/UiMotion")
local WeaponView = require("./WeaponView")
local WeaponsPanelEntries = require("./WeaponsPanelEntries")
local Kit = require("./WeaponsPanelKit")

local CARD_MARKER = "weapon_name"
-- A press that moves further than this is a scroll drag, not a click.
local CLICK_SLOP = 12
local LOCKED_DIM = 0.55
local CARD_POP = 1.08
-- Cards sit in a clipped strip, so hover lightens and outlines them instead of growing them.
local CARD_HOVER_LIGHTEN = 0.2
local CARD_HOVER_STROKE = 0.55
local CARD_PRESS = 0.95
local CARD_DISTANCE = 2.3
local CARD_YAW = math.rad(-20)

type Entry = WeaponsPanelEntries.Entry

export type Hooks = {
	tab: () -> string,
	selectedId: () -> string?,
	entry: (id: string?) -> Entry?,
	onClick: (entry: Entry) -> (),
}

local WeaponsPanelStrip = {}

local stripJanitor = Janitor.new()
local strip: WeaponView.Strip? = nil
local hooks: Hooks? = nil
local cards: { [string]: GuiObject } = {}
local shownCards = ""
local hoveredId: string? = nil

-- The selected card has a solid outline; a hovered one lightens and shows it faintly.
local function paintFrame(card: GuiObject, entry: Entry, context: Hooks)
	local hovered = hoveredId == entry.id
	local chosen = context.selectedId() == entry.id
	local base = if entry.dimmed then entry.color:Lerp(Kit.BLACK, LOCKED_DIM) else entry.color
	if card:IsA("ImageButton") or card:IsA("ImageLabel") then
		(card :: any).ImageColor3 = if hovered then base:Lerp(Kit.WHITE, CARD_HOVER_LIGHTEN) else base
	end
	local stroke = card:FindFirstChild("select_stroke")
	if stroke and stroke:IsA("UIStroke") then
		stroke.Enabled = chosen or hovered
		stroke.Transparency = if chosen then 0 else CARD_HOVER_STROKE
	end
end

-- Touch never sends MouseLeave, so the last hovered card is repainted when another takes over.
local function setHovered(id: string?)
	local context = hooks
	if not context then
		return
	end
	local previous = hoveredId
	hoveredId = id
	for _, key in { previous, id } do
		local card = if key then cards[key] else nil
		local entry = context.entry(key)
		if card and entry then
			paintFrame(card, entry, context)
		end
	end
end

local function paintCard(card: GuiObject, entry: Entry, context: Hooks)
	local tab = context.tab()
	Badge.Set(Kit.BadgeOf(card), if Kit.NeedsLook(tab, entry.id) then 1 else 0)
	Kit.SetText(Kit.TextOf(card, "weapon_name"), string.upper(entry.name))
	Kit.SetText(Kit.TextOf(card, "weapon_lvl"), entry.status)
	local owned = tab == "Weapons" and entry.info.level ~= nil
	Kit.PaintStars(Kit.GuiOf(card, "stars"), if owned then Loader.MasteryController:Stars(entry.id) else 0, owned)
	paintFrame(card, entry, context)
	local view = Kit.Child(card, "weapon_view")
	local hasModel = false
	if view and view:IsA("ViewportFrame") then
		hasModel = view.Visible
		view.ImageColor3 = if entry.dimmed then Kit.LOCKED_MODEL_COLOR else Kit.WHITE
	end
	local icon = Kit.Child(card, "weapon_icon")
	if icon and icon:IsA("ImageLabel") then
		if entry.image then
			icon.Image = entry.image
		end
		icon.Visible = not hasModel and entry.glyph == nil
		icon.ImageTransparency = if entry.dimmed then Kit.LOCKED_ICON_TRANSPARENCY else 0
	end
	Kit.PaintGlyph(Kit.TextOf(card, "glyph_text"), entry, true)
	Kit.Show(Kit.GuiOf(card, "lock_icon"), entry.dimmed)
end

local function bindCard(card: GuiObject, entry: Entry, context: Hooks)
	local view = Kit.Child(card, "weapon_view")
	if view and view:IsA("ViewportFrame") then
		-- A weapon with a render shows the picture; its 3D model is the fallback.
		local level = if entry.model then Kit.LevelOf(entry.model) else nil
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
			local current = context.entry(id)
			if current and InputMode.IsGamepad() then
				context.onClick(current)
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
		local current = context.entry(id)
		if pointer and start and current and (input.Position - start).Magnitude <= CLICK_SLOP then
			context.onClick(current)
		end
	end), "Disconnect")
end

-- Returns false when the list has no card to copy.
function WeaponsPanelStrip.Bind(scroller: ScrollingFrame, janitor: Janitor.Janitor, context: Hooks): boolean
	local layout = WeaponView.CaptureStrip(scroller, CARD_MARKER)
	if not layout then
		return false
	end
	janitor:Add(layout.card, "Destroy")
	-- A card's own UIScale keeps UiMotion.Buttons' hover grow off it; bindCard gives it the strip's hover instead.
	UiTheme.New("UIScale", { Name = "Motion" }, layout.card)
	strip = layout
	hooks = context
	janitor:Add(stripJanitor, "Destroy")
	return true
end

-- Cards are only rebuilt when the tab's list changes, so the replies to the requests made on open repaint them
-- in place instead of flickering the strip and cutting its stagger short.
function WeaponsPanelStrip.Fill(entries: { Entry })
	local layout, context = strip, hooks
	if not layout or not context then
		return
	end
	local ids = {}
	for _, entry in entries do
		table.insert(ids, entry.id)
	end
	local key = `{context.tab()}:{table.concat(ids, ",")}`
	if key ~= shownCards then
		shownCards = key
		stripJanitor:Cleanup()
		table.clear(cards)
		for index, entry in entries do
			local card = CardKit.Clone(layout.card, layout.scroller, index, stripJanitor)
			bindCard(card, entry, context)
			cards[entry.id] = card
		end
	end
	for _, entry in entries do
		local card = cards[entry.id]
		if card then
			paintCard(card, entry, context)
		end
	end
end

function WeaponsPanelStrip.MarkSelected()
	local context = hooks
	if not context then
		return
	end
	for id, card in cards do
		local entry = context.entry(id)
		if entry then
			paintFrame(card, entry, context)
		end
	end
end

function WeaponsPanelStrip.PaintBadges(tab: string)
	for id, card in cards do
		Badge.Set(Kit.BadgeOf(card), if Kit.NeedsLook(tab, id) then 1 else 0)
	end
end

function WeaponsPanelStrip.Pop(id: string)
	local card = cards[id]
	if card then
		UiMotion.Pop(card, CARD_POP)
	end
end

function WeaponsPanelStrip.Focus(id: string)
	local layout, card = strip, cards[id]
	if layout and card then
		UiMotion.Pop(card, CARD_POP)
		WeaponView.ScrollTo(layout.scroller, card)
	end
end

function WeaponsPanelStrip.ScrollHome()
	local layout = strip
	if layout then
		layout.scroller.CanvasPosition = Vector2.zero
	end
end

function WeaponsPanelStrip.Settle()
	local layout = strip
	if not layout then
		return
	end
	UiMotion.StaggerChildren(layout.scroller)
	WeaponView.ScrollSoon(layout.scroller, function()
		local context = hooks
		local id = if context then context.selectedId() else nil
		return if id then cards[id] else nil
	end)
end

function WeaponsPanelStrip.Reset()
	stripJanitor:Cleanup()
	table.clear(cards)
	shownCards = ""
end

return WeaponsPanelStrip
