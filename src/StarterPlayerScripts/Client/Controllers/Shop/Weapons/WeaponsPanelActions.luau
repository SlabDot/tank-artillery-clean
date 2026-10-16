--!strict
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local UiMotion = require("../../Core/Ui/UiMotion")
local WeaponsPanelEntries = require("./WeaponsPanelEntries")
local Kit = require("./WeaponsPanelKit")

-- A Robux buy shows the action button's authored Robux `button_icon` and moves its label right of it, to the X and
-- width set as attributes on the button.
local ICON_TEXT_X_ATTRIBUTE = "IconTextX"
local ICON_TEXT_WIDTH_ATTRIBUTE = "IconTextWidth"
local ACTION_TINTS: { [WeaponsPanelEntries.ActionKind]: Color3 } = {
	Equip = Color3.fromRGB(29, 255, 93),
	Shop = Color3.fromRGB(29, 255, 93),
	Robux = Color3.fromRGB(255, 17, 1),
	Medals = Color3.fromRGB(29, 255, 93),
	Level = Color3.fromRGB(90, 96, 112),
}
-- The currency art a priced button shows, set as attributes on the action and crate buttons.
local CURRENCY_ICONS: { [string]: string } = { Robux = "RobuxIcon", Medals = "MedalIcon" }

type Entry = WeaponsPanelEntries.Entry
type Press = Kit.Press

local WeaponsPanelActions = {}

local countLabel: TextLabel? = nil
local actionUi: Press? = nil
local actionIcon: GuiObject? = nil
local actionHome: UDim2? = nil
local actionTextHome: { [TextLabel]: { position: UDim2, size: UDim2 } } = {}
local actionBreath: Tween? = nil
local crateUi: Press? = nil
local crateArt: string? = nil
local crateHome: UDim2? = nil

local function placeActionIcon(ui: Press, shown: boolean)
	Kit.Show(actionIcon, shown)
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
		Kit.PaintPress(ui, true)
		Kit.SetPressText(ui, action)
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
	Kit.Show(countLabel, offer == nil)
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
	Kit.PaintPress(ui, true)
	Kit.SetPressText(ui, offer.name)
	local price = offer.price
	Kit.SetText(Kit.TextOf(ui.button, "price_text"), price)
	Kit.SetText(Kit.TextOf(ui.button, "price_shadow"), price)
	local icon = Kit.Child(ui.button, "price_icon")
	local image = ui.button:GetAttribute(if offer.robux then "RobuxIcon" else "MedalIcon")
	if icon and icon:IsA("ImageLabel") and type(image) == "string" then
		icon.Image = image
	end
	-- A price with no crate behind it (the crate-free shop) shows its currency in the crate's place.
	local currencyArt = offer.icon == "Currency"
	Kit.Show(Kit.GuiOf(ui.button, "price_icon"), not currencyArt)
	local art = Kit.Child(ui.button, "crate_icon")
	if art and art:IsA("ImageLabel") then
		-- The authored picture is one crate's; every other crate shows its own, as the shop does.
		local shown = if currencyArt and type(image) == "string" then image else offer.image or crateArt
		if shown then
			art.Image = shown
		end
	end
end

local function bindAction(button: Instance?, janitor: Janitor.Janitor, selectedEntry: () -> Entry?)
	if not button or not button:IsA("GuiButton") then
		return
	end
	actionUi = Kit.BindPress(button, janitor)
	actionHome = button.Position
	actionIcon = Kit.GuiOf(button, "button_icon")
	table.clear(actionTextHome)
	for _, name in { "button_text", "button_text_shadow" } do
		local label = Kit.TextOf(button, name)
		if label then
			actionTextHome[label] = { position = label.Position, size = label.Size }
		end
	end
	janitor:Add(button.Activated:Connect(function()
		local entry = selectedEntry()
		local action = if entry then entry.info.onAction else nil
		if action then
			action()
		end
	end), "Disconnect")
end

local function bindCrate(button: Instance?, janitor: Janitor.Janitor, selectedEntry: () -> Entry?)
	if not button or not button:IsA("GuiButton") then
		return
	end
	crateUi = Kit.BindPress(button, janitor)
	crateHome = button.Position
	local art = Kit.Child(button, "crate_icon")
	crateArt = if art and art:IsA("ImageLabel") then art.Image else nil
	button.Visible = false
	janitor:Add(button.Activated:Connect(function()
		local entry = selectedEntry()
		local offer = if entry then entry.info.crate else nil
		if offer then
			offer.run()
		end
	end), "Disconnect")
end

-- `count` is the owned count the crate button covers while it shows.
function WeaponsPanelActions.Bind(
	frame: Instance,
	count: TextLabel?,
	janitor: Janitor.Janitor,
	selectedEntry: () -> Entry?
)
	countLabel = count
	bindAction(Kit.Child(frame, "action_button"), janitor, selectedEntry)
	bindCrate(Kit.Child(frame, "crate_button"), janitor, selectedEntry)
end

function WeaponsPanelActions.Paint(entry: Entry?)
	paintAction(entry)
	paintCrate(entry)
end

function WeaponsPanelActions.Button(): GuiObject?
	local ui = actionUi
	return if ui then ui.button else nil
end

return WeaponsPanelActions
