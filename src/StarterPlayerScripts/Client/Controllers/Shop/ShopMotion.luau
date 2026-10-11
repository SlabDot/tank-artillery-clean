--!strict
local RunService = game:GetService("RunService")

local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local GLOW_DEGREES_PER_SECOND = 20
local CRATE_SWAY_DEGREES = 4
local CRATE_SWAY_SPEED = 2.2
local CARD_HOVER = 1.04
local CARD_PRESS = 0.97
local DROPS_DELAY = 0.15
local DROPS_ROW_STEP = 0.08
local GLOWS = { card_glow = true, crate_glow = true }
local CARDS = { Weapon_image = true, explosion_card = true, offer_card = true, drop_card = true }

local ShopMotion = {}

local function isCard(item: Instance): boolean
	return CARDS[item.Name] == true or string.match(item.Name, "^bundle_%d+$") ~= nil
end

-- Hovering a card lifts it a little; cards cloned in later (extra drops, skins) are bound too.
function ShopMotion.Cards(list: Instance)
	local function bind(item: Instance)
		if isCard(item) and item:IsA("GuiObject") then
			UiMotion.Hoverable(item, CARD_HOVER, CARD_PRESS)
		end
	end
	for _, item in list:GetDescendants() do
		bind(item)
	end
	list.DescendantAdded:Connect(bind)
end

-- Glows turn and crates sway while the shop is open. Returns the stop function.
function ShopMotion.Idle(list: Instance): () -> ()
	local glows, crates = {}, {}
	for _, item in list:GetDescendants() do
		if GLOWS[item.Name] and item:IsA("GuiObject") then
			table.insert(glows, item)
		elseif item.Name == "crate_icon" and item:IsA("GuiObject") then
			table.insert(crates, item)
		end
	end
	local connection = RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local spin = (now * GLOW_DEGREES_PER_SECOND) % 360
		for _, glow in glows do
			glow.Rotation = spin
		end
		for index, crate in crates do
			crate.Rotation = math.sin(now * CRATE_SWAY_SPEED + index) * CRATE_SWAY_DEGREES
		end
	end)
	return function()
		connection:Disconnect()
	end
end

-- The tabs drop in one after another as the shop opens.
function ShopMotion.Tabs(tabs: { GuiObject })
	local ordered = table.clone(tabs)
	table.sort(ordered, function(a, b)
		return a.AbsolutePosition.X < b.AbsolutePosition.X
	end)
	UiMotion.Stagger(ordered)
end

-- The crates' drop cards deal in left to right, a row after the sections cascade in.
function ShopMotion.Drops(list: Instance)
	local rows = {}
	for _, row in list:GetChildren() do
		local drops = row:FindFirstChild("drops")
		if row:IsA("GuiObject") and row.Visible and drops then
			table.insert(rows, { row = row, drops = drops })
		end
	end
	table.sort(rows, function(a, b)
		return a.row.LayoutOrder < b.row.LayoutOrder
	end)
	for index, entry in rows do
		local cards = {}
		for _, card in entry.drops:GetChildren() do
			if card.Name == "drop_card" and card:IsA("GuiObject") and card.Visible then
				table.insert(cards, card)
			end
		end
		table.sort(cards, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		task.delay(DROPS_DELAY + (index - 1) * DROPS_ROW_STEP, UiMotion.Stagger, cards)
	end
end

return ShopMotion
