--!strict
-- The ODDS popup: every outcome of a random reward with its chance per roll (Shared/Util/Data/RandomOdds), opened from
-- a shop crate's ODDS button or a held item's.
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PullRetry = require("@game/ReplicatedStorage/Shared/Util/Core/PullRetry")
local ItemRarity = require("@game/ReplicatedStorage/Shared/Util/Data/ItemRarity")
local RandomOdds = require("@game/ReplicatedStorage/Shared/Util/Data/RandomOdds")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local UiMotion = require("../Core/Ui/UiMotion")
local UiFocus = require("../Core/Ui/UiFocus")
local PopupShade = require("../Core/Ui/PopupShade")
local ArenaArsenal = require("../Arena/View/ArenaArsenal")

local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")

local GUI_NAME = "LobbyOdds"
local ROOT_NAME = "Odds"
local FOCUS_KEY = "Odds"
local CARD_NAME = "odds_card"
-- An item takes its own rarity's colour and name; anything without one (Medals, XP) the colour of its chance.
local RARITY_FLOORS = { 10, 5, 2, 0.5, 0.2, 0 }
-- An owned prize is dimmed with the green check: it still rolls, and pays Medals or weapon XP instead.
local OWNED_DIM = 0.55
local OWNED_FADE = 0.5

local OddsPanelController = {}

local log = Log.new("OddsPanelController")
local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local root: GuiObject? = nil
local shade: PopupShade.Shade? = nil
local holder: Instance? = nil
local template: GuiObject? = nil
local owned: { [string]: { [string]: boolean } } = { Skin = {}, Explosion = {} }
-- Items paged through with the arrows (ShowItems); nil while one crate or item shows.
local pages: { string }? = nil
local pageIndex = 1
local received = false

local function find(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function setText(parent: Instance?, name: string, text: string)
	local label = find(parent, name)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

local function owns(kind: string, id: string): boolean
	if kind == "Weapon" then
		return ArenaArsenal.unlocked[id] == true
	end
	local ids = owned[kind]
	return ids ~= nil and ids[id] == true
end

local function rarityColor(percent: number): Color3
	for index, floor in RARITY_FLOORS do
		if percent >= floor then
			local rarity = WeaponConfig.Rarities[index]
			return if rarity then rarity.color else Color3.new(1, 1, 1)
		end
	end
	return Color3.new(1, 1, 1)
end

local function close()
	local frame = root
	UiFocus.Unfocus(FOCUS_KEY)
	if shade then
		shade.hide()
	end
	if frame and frame.Visible then
		UiMotion.Close(frame, function()
			frame.Visible = false
		end)
	end
end

local function artOf(row: RandomOdds.Row): string
	if row.kind == "Skin" then
		return ImagesConfig.Skin(row.id)
	elseif row.kind == "Weapon" then
		return ImagesConfig.Weapon(row.id)
	elseif row.kind == "Explosion" then
		return ImagesConfig.Explosion(row.id)
	elseif row.kind == "Medals" or row.kind == "WeaponXp" or row.kind == "Keys" then
		return ImagesConfig.Reward(row.kind)
	end
	return ImagesConfig.Reward(row.id)
end

local function fill(rows: { RandomOdds.Row })
	cardJanitor:Cleanup()
	local parent, sample = holder, template
	if not parent or not sample then
		return
	end
	for index, row in rows do
		local card = sample:Clone()
		card.LayoutOrder = index
		card.Visible = true
		local owned = row.note ~= nil
		setText(card, "item_name", string.upper(row.name))
		setText(card, "odds_text", RandomOdds.Text(row.percent))
		setText(card, "odds_text_shadow", RandomOdds.Text(row.percent))
		local check = find(card, "owned_check")
		if check and check:IsA("GuiObject") then
			check.Visible = owned
		end
		local rarity = ItemRarity.Of(row.kind, row.id)
		local label = find(card, "rarity_text")
		if label and label:IsA("TextLabel") then
			label.Visible = rarity ~= nil
			if rarity then
				label.Text = string.upper(rarity)
				TextStyle.Apply(label, rarity)
			end
		end
		local tint = if rarity then ItemRarity.Color(rarity) else rarityColor(row.percent)
		if card:IsA("ImageLabel") then
			card.ImageColor3 = if owned then tint:Lerp(Color3.new(0, 0, 0), OWNED_DIM) else tint
		end
		local icon = find(card, "item_icon")
		if icon and icon:IsA("ImageLabel") then
			IconArt.Apply(icon, artOf(row))
			icon.ImageTransparency = if owned then OWNED_FADE else 0
		end
		card.Parent = parent
		cardJanitor:Add(card, "Destroy")
	end
end

-- CrateService swaps an owned prize's Medals for a timed XP boost at random, so that chance is shown too.
local function footer(): string
	local boost = CrateConfig.DuplicateXpBoost
	local chance = RandomOdds.Text(boost.Chance * 100)
	return `Chance per roll. Owned prizes still roll and pay Medals or weapon XP; {chance} of those Medal payouts are`
		.. ` a 2x XP boost instead. Rounded, so it may not total 100%.`
end

local function paint(frame: GuiObject, title: string, rows: { RandomOdds.Row })
	setText(frame, "crate_name", `{string.upper(title)} · {#rows} {if #rows == 1 then "PRIZE" else "PRIZES"}`)
	setText(frame, "footer_text", footer())
	local list = pages
	for _, name in { "prev_button", "next_button", "page_text" } do
		local part = find(frame, name)
		if part and part:IsA("GuiObject") then
			part.Visible = list ~= nil and #list > 1
		end
	end
	if list then
		setText(frame, "page_text", `{pageIndex} / {#list}`)
	end
	fill(rows)
	local scroll = holder
	if scroll and scroll:IsA("ScrollingFrame") then
		scroll.CanvasPosition = Vector2.zero
	end
end

local function open(title: string?, rows: { RandomOdds.Row }): boolean
	local frame = root
	if not frame then
		log:WarnOnce("unbound", "%s/%s is not bound: no odds to show", GUI_NAME, ROOT_NAME)
		return false
	end
	if not title or #rows == 0 then
		return false
	end
	paint(frame, title, rows)
	Sfx.Play("UI_Open")
	UiFocus.Focus(FOCUS_KEY, close)
	if shade then
		shade.show()
	end
	UiMotion.Open(frame)
	return true
end

-- Shows a shop crate's odds; false when it has none to show.
function OddsPanelController:ShowCrate(crateId: string): boolean
	pages = nil
	local title, rows = RandomOdds.Crate(crateId, owns)
	return open(title, rows)
end

-- Shows a held item's odds (a crate item, Skin Ticket, Medal Ball or Pick Any Card); false when it rolls nothing.
function OddsPanelController:ShowItem(itemId: string): boolean
	pages = nil
	local title, rows = RandomOdds.Item(itemId, owns)
	return open(title, rows)
end

-- Shows several items' odds, one page each with arrows between them (a road's crates); false when none rolls.
function OddsPanelController:ShowItems(itemIds: { string }): boolean
	local list: { string } = {}
	for _, id in itemIds do
		local _, rows = RandomOdds.Item(id, owns)
		if #rows > 0 then
			table.insert(list, id)
		end
	end
	if #list == 0 then
		return false
	end
	pages, pageIndex = list, 1
	local title, rows = RandomOdds.Item(list[1], owns)
	return open(title, rows)
end

local function turnPage(step: number)
	local list, frame = pages, root
	if not list or not frame or #list < 2 then
		return
	end
	pageIndex = (pageIndex - 1 + step) % #list + 1
	local title, rows = RandomOdds.Item(list[pageIndex], owns)
	if title then
		Sfx.Play("UI_Pop")
		paint(frame, title, rows)
	end
end

local function applyOwned(data: any)
	if type(data) ~= "table" then
		return
	end
	received = true
	local lists: { [string]: string } = { Skin = "skins", Explosion = "explosions" }
	for kind, key in lists do
		local rows = data[key]
		if type(rows) == "table" then
			table.clear(owned[kind])
			for _, row in rows do
				if type(row) == "table" and type(row.id) == "string" then
					owned[kind][row.id] = row.owned == true
				end
			end
		end
	end
end

-- The grid's rows are spaced by a share of the scroll window's height, and the canvas is sized to them here. Left to
-- AutomaticCanvasSize, the canvas never grew past the window (the scale-sized grid measures against the canvas
-- itself), so a fourth row was cut off and could not be scrolled to.
local function fitCanvas(scroll: ScrollingFrame, grid: UIGridLayout, rowGap: number)
	local window = scroll.AbsoluteWindowSize.Y
	local gap = grid.CellPadding
	grid.CellPadding = UDim2.new(gap.X.Scale, gap.X.Offset, 0, rowGap * window)
	local padding = scroll:FindFirstChildOfClass("UIPadding")
	local edges = 0
	if padding then
		local top, bottom = padding.PaddingTop, padding.PaddingBottom
		edges = (top.Scale + bottom.Scale) * window + top.Offset + bottom.Offset
	end
	scroll.CanvasSize = UDim2.fromOffset(0, grid.AbsoluteContentSize.Y + edges)
end

local function bindCanvas(scroll: Instance?)
	local grid = scroll and scroll:FindFirstChildOfClass("UIGridLayout")
	if not scroll or not scroll:IsA("ScrollingFrame") or not grid then
		return
	end
	local rowGap = grid.CellPadding.Y.Scale
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.None
	local function refit()
		fitCanvas(scroll, grid, rowGap)
	end
	janitor:Add(grid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(refit), "Disconnect")
	janitor:Add(scroll:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(refit), "Disconnect")
	refit()
end

local function bind(gui: Instance)
	janitor:Cleanup()
	cardJanitor:Cleanup()
	local frame = gui:FindFirstChild(ROOT_NAME)
	if not frame or not frame:IsA("GuiObject") then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing", GUI_NAME, ROOT_NAME)
		return
	end
	root = frame
	frame.Visible = false
	shade = PopupShade.Bind(gui, close, janitor)
	holder = find(frame, "cards")
	bindCanvas(holder)
	-- The authored sample cards stay in Studio; one is kept as the template for the real grid.
	local sample: GuiObject? = nil
	local children: { Instance } = if holder then holder:GetChildren() else {}
	for _, card in children do
		if card.Name == CARD_NAME and card:IsA("GuiObject") then
			sample = sample or card
			card.Parent = nil
		end
	end
	template = sample
	if sample then
		janitor:Add(sample, "Destroy")
	else
		log:WarnOnce(CARD_NAME, "%s/%s has no %s template", GUI_NAME, ROOT_NAME, CARD_NAME)
	end
	local closeButton = find(frame, "close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(close), "Disconnect")
	end
	for name, step in ({ prev_button = -1, next_button = 1 } :: { [string]: number }) do
		local arrow = find(frame, name)
		if arrow and arrow:IsA("GuiButton") then
			arrow.Visible = false
			janitor:Add(arrow.Activated:Connect(function()
				turnPage(step)
			end), "Disconnect")
		end
	end
	UiMotion.Buttons(frame)
end

function OddsPanelController:Init() end

function OddsPanelController:Start()
	CosmeticsSnapshot.OnClientEvent:Connect(applyOwned)
	-- What is owned decides the owned notes and a Skin Ticket's pool, so a snapshot sent before this listened is
	-- asked for again.
	PullRetry.Run(RequestCosmetics, function(): boolean
		return received
	end, "OddsCosmetics")
	ClientReady.BindGui(GUI_NAME, bind)
end

return OddsPanelController
