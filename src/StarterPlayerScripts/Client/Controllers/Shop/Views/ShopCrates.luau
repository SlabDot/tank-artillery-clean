--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local CardKit = require("../../Lobby/CardKit")
local ArenaArsenal = require("../../Arena/View/ArenaArsenal")
local ShopKit = require("./ShopKit")
local ShopMotion = require("./ShopMotion")
local ShopText = require("./ShopText")

local PromptProduct = Packet("PromptProduct")

local CRATE_ROW = "crate_row"
-- A bulk pack shows its saving only from this many percent up.
local MIN_SAVING = 5
local SAVING_COLOR = "#FFE246"
-- A drop takes the weapon rarity with the same chance per roll (Common 15% ... Mythic 0.1%); its greyscale card is
-- tinted that rarity's colour.
local RARITY_FLOORS = { 10, 5, 2, 0.5, 0.2, 0 }

type State = ShopKit.State
type DropSlots = { crate: CrateConfig.Crate, cards: { GuiObject }, shown: { number } }

local child, setText = ShopKit.Child, ShopKit.SetText

local ShopCrates = {}

ShopCrates.ROW_NAME = CRATE_ROW

local dropSlots: { [Instance]: DropSlots } = {}
-- An item's name grows to this share of its card's height at most, so short and long names read about the same size.
local NAME_FILL = 0.27
local fittedNames: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function dropTitle(drop: CrateConfig.Drop): string
	if drop.kind == "WeaponXp" and drop.amount then
		return `{Format.Comma(drop.amount)} XP`
	elseif drop.kind == "Medals" and drop.amount then
		return `{Format.Comma(drop.amount)} MEDALS`
	end
	return string.upper(drop.name)
end

local function ownsDrop(state: State, drop: CrateConfig.Drop): boolean
	if drop.kind == "Skin" then
		local skins = state.premium.ownedSkins
		return type(skins) == "table" and skins[drop.id] == true
	elseif drop.kind == "Weapon" then
		return ArenaArsenal.unlocked[drop.id] == true
	elseif drop.kind == "Explosion" then
		return state.ownedExplosions[drop.id] == true
	end
	return false
end

local function packPrice(pack: CrateConfig.Pack): number
	return pack.medals or pack.robux or 0
end

-- Percent saved per crate against the single crate bought with the same currency.
local function savingOf(crate: CrateConfig.Crate, pack: CrateConfig.Pack): number
	if pack.count <= 1 then
		return 0
	end
	for _, single in crate.packs do
		if single.count == 1 and (single.medals ~= nil) == (pack.medals ~= nil) and packPrice(single) > 0 then
			return math.floor((1 - packPrice(pack) / (packPrice(single) * pack.count)) * 100 + 0.5)
		end
	end
	return 0
end

local function rarityRank(percent: number): number
	for index, floor in RARITY_FLOORS do
		if percent >= floor then
			return index
		end
	end
	return #RARITY_FLOORS
end

-- The authored items, plus copies of the first when there are more to show.
local function enough(state: State, parent: Instance?, name: string, count: number): { GuiObject }
	local items = ShopKit.Named(parent, name)
	local template = items[1]
	while parent and template and #items < count do
		local item = template:Clone()
		item.Parent = parent
		state.janitor:Add(item, "Destroy")
		table.insert(items, item)
	end
	return items
end

local function fitName(card: Instance)
	local name = child(card, "drop_name")
	local limit = name and name:FindFirstChildOfClass("UITextSizeConstraint")
	if not limit or not card:IsA("GuiObject") or fittedNames[name] then
		return
	end
	fittedNames[name] = true
	local function fit()
		limit.MaxTextSize = math.max(1, math.floor(card.AbsoluteSize.Y * NAME_FILL))
	end
	card:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
end

local function paintDropCard(state: State, card: GuiObject, drop: CrateConfig.Drop, percent: number)
	local owned = ownsDrop(state, drop)
	if card:IsA("ImageLabel") then
		card.ImageColor3 = ShopKit.Darken(WeaponConfig.Rarities[rarityRank(percent)].color, owned)
	end
	local fade = if owned then ShopKit.OWNED_FADE else 0
	local icon = child(card, "drop_icon")
	local render = if drop.kind == "Skin"
		then ImagesConfig.Skin(drop.id)
		elseif drop.kind == "Weapon" then ImagesConfig.Weapon(drop.id)
		elseif drop.kind == "Explosion" then ImagesConfig.Explosion(drop.id)
		else ""
	local pictured = CardKit.Picture(icon, render)
	if icon and icon:IsA("ImageLabel") then
		icon.ImageTransparency = fade
	end
	local view = child(card, "drop_view")
	local shown = false
	if view and view:IsA("ViewportFrame") and not pictured then
		shown = if drop.kind == "Skin"
			then CardKit.ShowTank(view, drop.id, ShopKit.TANK_DISTANCE)
			else ShopKit.ShowWeapon(view, drop)
	end
	if view and view:IsA("ViewportFrame") then
		view.Visible = shown
		view.ImageTransparency = fade
	end
	local glyph = child(card, "drop_glyph")
	if glyph and glyph:IsA("TextLabel") then
		local symbols, glyphColor = CardKit.BlastGlyphs(drop.id)
		glyph.Visible = drop.kind == "Explosion" and not pictured
		glyph.Text = symbols
		glyph.TextColor3 = glyphColor or Color3.new(1, 1, 1)
		glyph.TextTransparency = fade
	end
	setText(child(card, "drop_name"), dropTitle(drop))
	fitName(card)
	local chance = child(card, "drop_odds")
	setText(chance, ShopKit.OddsText(percent))
	if chance and chance:IsA("TextLabel") then
		chance.Visible = not owned
	end
	for _, name in { "owned_text", "owned_check" } do
		ShopKit.Show(child(card, name), owned)
	end
end

-- Each crate shows what it can drop with the odds the server rolls, most common first, in its authored card slots;
-- a crate with more drops than slots rotates them (see Rotate).
local function paintDrops(state: State, row: Instance, crate: CrateConfig.Crate)
	local cards = ShopKit.Named(child(row, "drops"), "drop_card")
	local kept = dropSlots[row]
	local slots: DropSlots
	if kept and kept.crate == crate and #kept.cards == #cards then
		slots = kept
	else
		local shown = {}
		for index = 1, math.min(#cards, #crate.drops) do
			shown[index] = index
		end
		slots = { crate = crate, cards = cards, shown = shown }
		dropSlots[row] = slots
	end
	local odds = CrateConfig.Odds(crate.drops)
	for slot, card in cards do
		local index = slots.shown[slot]
		card.LayoutOrder = slot
		card.Visible = index ~= nil
		if index then
			paintDropCard(state, card, crate.drops[index], odds[index])
		end
	end
end

-- Every duplicate from this crate fills its meter; a full one offers a free pick of anything still missing.
local function paintMeter(state: State, row: Instance, crate: CrateConfig.Crate)
	local meter = child(row, "dupe_meter")
	if not meter or not meter:IsA("GuiObject") then
		return
	end
	local picks = Loader.DupePickController
	local count, goal = picks:Meter(crate.id)
	meter.Visible = goal ~= nil
	if not goal then
		return
	end
	local bar = child(meter, "meter_bar")
	setText(child(bar, "meter_text"), `DUPES {math.min(count, goal)}/{goal}`)
	local fill = child(bar, "BarMoving")
	if fill and fill:IsA("GuiObject") then
		fill.Size = UDim2.fromScale(math.min(count / goal, 1), 1)
	end
	local pick = child(meter, "pick_button")
	ShopKit.Show(pick, count >= goal)
	ShopKit.Connect(state, pick, function()
		picks:Open(crate.id)
	end)
end

local function priceIcon(button: Instance): ImageLabel?
	local icon = child(button, "coin_icon") or button:FindFirstChildWhichIsA("ImageLabel")
	return if icon and icon:IsA("ImageLabel") then icon else nil
end

-- Free crates sell for Medals (green buttons), premium ones for Robux (red buttons).
local function paintCrate(state: State, row: GuiObject)
	local crate = CrateConfig.Crates[row:GetAttribute("CrateId") :: any]
	if not crate then
		row.Visible = false
		return
	end
	row.Visible = crate.enabled and state.premium.paidRandomAllowed == true
	for _, label in { "title_text", "title_shadow" } do
		setText(child(row, label), string.upper(crate.name))
	end
	local icon = child(row, "crate_icon")
	local art = ImagesConfig.Crate(tostring(row:GetAttribute("CrateId")))
	if icon and icon:IsA("ImageLabel") and art ~= "" then
		icon.Image = art
	end
	paintDrops(state, row, crate)
	paintMeter(state, row, crate)
	local odds = child(row, "odds_button")
	if odds and odds:IsA("GuiButton") then
		ShopKit.Connect(state, odds, function()
			local panel = Loader.OddsPanelController
			if panel then
				panel:ShowCrate(crate.id)
			end
		end)
	end
	local packs = crate.packs
	local frame = child(row, "Button_frame")
	local buttons = enough(state, frame, "pack_button", #packs)
	for index, button in buttons do
		local pack = packs[index]
		button.Visible = pack ~= nil
		if not pack then
			continue
		end
		local saving = savingOf(crate, pack)
		local countLabel = child(button, "count_text")
		if countLabel and countLabel:IsA("TextLabel") then
			local count = `x{pack.count}`
			countLabel.RichText = true
			countLabel.Visible = pack.count > 1
			countLabel.Text = if saving >= MIN_SAVING then `<font color="{SAVING_COLOR}">-{saving}%</font> {count}` else count
		end
		local medals = pack.medals
		setText(
			child(button, "price_text"),
			if medals then Format.Comma(medals) else ShopText.RobuxAmount(pack.product :: string, pack.robux or 0)
		)
		local icon = priceIcon(button)
		local image = ShopKit.Attribute(frame, if medals then "MedalIcon" else "RobuxIcon")
		if icon and image then
			icon.Image = image
		end
		if button:IsA("ImageButton") then
			button.ImageColor3 = ShopKit.ColorAttribute(button, if medals then "MedalColor" else "RobuxColor")
				or button.ImageColor3
		end
		ShopKit.Connect(state, button, function()
			if medals then
				state.buyMedalPack(crate, pack)
			else
				PromptProduct:Fire({ kind = "crate", crateId = crate.id, count = pack.count })
			end
		end)
	end
end

function ShopCrates.Rows(scroll: Instance?): { GuiObject }
	return ShopKit.Named(scroll, CRATE_ROW)
end

function ShopCrates.Paint(state: State)
	for _, row in ShopCrates.Rows(state.scroll) do
		paintCrate(state, row)
	end
end

-- The showing row of `crateId`, if any.
function ShopCrates.Row(scroll: Instance?, crateId: string): GuiObject?
	for _, row in ShopCrates.Rows(scroll) do
		if row:GetAttribute("CrateId") == crateId and row.Visible then
			return row
		end
	end
	return nil
end

-- The first showing crate row that can drop this item.
function ShopCrates.RowDropping(scroll: Instance?, kind: string, id: string): GuiObject?
	for _, row in ShopCrates.Rows(scroll) do
		local crate = CrateConfig.Crates[row:GetAttribute("CrateId") :: any]
		if not crate or not row.Visible then
			continue
		end
		for _, drop in crate.drops do
			if drop.kind == kind and drop.id == id then
				return row
			end
		end
	end
	return nil
end

function ShopCrates.Rotate(state: State)
	for _, slots in dropSlots do
		local drops = slots.crate.drops
		if #drops <= #slots.shown then
			continue
		end
		local showing: { [number]: boolean } = {}
		for _, index in slots.shown do
			showing[index] = true
		end
		local hidden = {}
		for index in drops do
			if not showing[index] then
				table.insert(hidden, index)
			end
		end
		local slot = math.random(#slots.shown)
		local card = slots.cards[slot]
		local index = hidden[math.random(#hidden)]
		slots.shown[slot] = index
		if card and card.Visible then
			ShopMotion.SwapDrop(card, function()
				paintDropCard(state, card, drops[index], CrateConfig.Odds(drops)[index])
			end)
		end
	end
end

return ShopCrates
