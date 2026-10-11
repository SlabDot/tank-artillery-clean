--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local WeaponView = require(script.Parent:WaitForChild("WeaponView"))

local DIM = 0.45
local WEAPON_DISTANCE = 1.4
local WEAPON_YAW = math.rad(-30)

export type Daily = { day: number, claimed: number, canClaim: boolean, secondsLeft: number }

-- What every section painter reads. `cards` holds the click connections and is emptied on each render; `items` maps
-- "<Kind>:<id>" to the card that sells that item, for LobbyShopController:ShowItem.
export type State = {
	scroll: ScrollingFrame,
	premium: { [string]: any },
	ownedExplosions: { [string]: boolean },
	daily: Daily?,
	dailyAt: number,
	cards: Janitor.Janitor,
	janitor: Janitor.Janitor,
	items: { [string]: GuiObject },
	buyMedalPack: (crate: CrateConfig.Crate, pack: CrateConfig.Pack) -> (),
}

local ShopKit = {}

-- An owned item keeps its card, darkened, with its picture faded under a green check.
ShopKit.OWNED_DARKEN = 0.55
ShopKit.OWNED_FADE = 0.5
ShopKit.TANK_DISTANCE = 1.55

function ShopKit.Child(parent: Instance?, name: string): any
	return parent and parent:FindFirstChild(name)
end

function ShopKit.SetText(label: Instance?, text: string)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

function ShopKit.Darken(color: Color3, owned: boolean): Color3
	return if owned then color:Lerp(Color3.new(0, 0, 0), ShopKit.OWNED_DARKEN) else color
end

function ShopKit.Show(target: Instance?, shown: boolean)
	if target and target:IsA("GuiObject") then
		target.Visible = shown
	end
end

-- A dimmed button and its card's hit area stop taking clicks and hovers (owned, claimed, locked).
function ShopKit.Dim(target: Instance?, dimmed: boolean)
	if target and target:IsA("GuiButton") then
		target.AutoButtonColor = not dimmed
		target.Interactable = not dimmed
		if target:IsA("ImageButton") then
			target.ImageTransparency = if dimmed then DIM else 0
		end
		local hit = target.Parent and target.Parent:FindFirstChild("hit_button")
		if hit and hit:IsA("GuiButton") then
			hit.Interactable = not dimmed
		end
	end
end

function ShopKit.Connect(state: State, button: Instance?, onClick: () -> ())
	if button and button:IsA("GuiButton") then
		state.cards:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

-- The card's buy button and its hit area both buy.
function ShopKit.ConnectCard(state: State, card: Instance, button: Instance?, onClick: () -> ())
	ShopKit.Connect(state, button, onClick)
	ShopKit.Connect(state, ShopKit.Child(card, "hit_button"), onClick)
end

-- Same-named siblings in their on-screen order: LayoutOrder first, then the order they were authored in.
function ShopKit.Named(parent: Instance?, name: string): { GuiObject }
	local list = {}
	if not parent then
		return list
	end
	local authored: { [GuiObject]: number } = {}
	for index, item in parent:GetChildren() do
		if item.Name == name and item:IsA("GuiObject") then
			table.insert(list, item)
			authored[item] = index
		end
	end
	table.sort(list, function(a, b)
		if a.LayoutOrder ~= b.LayoutOrder then
			return a.LayoutOrder < b.LayoutOrder
		end
		return authored[a] < authored[b]
	end)
	return list
end

function ShopKit.Attribute(target: Instance?, name: string): string?
	local value = target and target:GetAttribute(name)
	return if type(value) == "string" and value ~= "" then value else nil
end

function ShopKit.ColorAttribute(target: Instance?, name: string): Color3?
	local value = target and target:GetAttribute(name)
	return if typeof(value) == "Color3" then value else nil
end

function ShopKit.OddsText(percent: number): string
	local text = string.format("%.1f", percent)
	return (if string.sub(text, -2) == ".0" then string.sub(text, 1, -3) else text) .. "%"
end

-- A weapon with no render shows its model; a card already showing it is left alone.
function ShopKit.ShowWeapon(view: ViewportFrame, drop: CrateConfig.Drop): boolean
	if drop.kind ~= "Weapon" then
		return false
	end
	if view:GetAttribute("ShownWeapon") == drop.id then
		return true
	end
	local shown = WeaponView.Fill(view, drop.id, WEAPON_DISTANCE, WEAPON_YAW) ~= nil
	view:SetAttribute("ShownWeapon", if shown then drop.id else nil)
	return shown
end

-- The price label of a card's buy button: OWNED, or the price with its currency icon.
function ShopKit.Price(button: Instance?, owned: boolean, price: string)
	ShopKit.SetText(ShopKit.Child(button, "price_text"), if owned then "OWNED" else price)
	ShopKit.Show(ShopKit.Child(button, "coin_icon"), not owned)
end

return ShopKit
