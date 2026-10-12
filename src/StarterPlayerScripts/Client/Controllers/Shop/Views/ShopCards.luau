--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local CrateConfig = require(ReplicatedStorage.Shared.Config.Economy.CrateConfig)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.Weapons.ExplosionConfig)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.Ui.ImagesConfig)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.Economy.PremiumShopConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.Cosmetics.SkinConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local Format = require(ReplicatedStorage.Shared.Util.Ui.Format)
local MedalPrice = require(ReplicatedStorage.Shared.Util.Data.MedalPrice)
local TextStyle = require(ReplicatedStorage.Shared.Util.Ui.TextStyle)
local CardKit = require(script.Parent.Parent.Parent:WaitForChild("Lobby"):WaitForChild("CardKit"))
local ArenaArsenal = require(script.Parent.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaArsenal"))
local ShopKit = require(script.Parent:WaitForChild("ShopKit"))
local ShopText = require(script.Parent:WaitForChild("ShopText"))

local PromptProduct = Packet("PromptProduct")

local MEDAL_BUTTON = "medal_button"
local TIER_RANK: { [string]: number } = { Common = 1, Rare = 2, Epic = 3, Legendary = 4 }

type State = ShopKit.State

local child, setText = ShopKit.Child, ShopKit.SetText

-- The Weapons, Explosions and Skins sections are the crate-free shop: accounts that can't buy crates (PolicyService)
-- buy every crate drop here outright, premium items (with a Robux product) for Robux and the rest for Medals. Accounts that can open crates
-- get these from the crates instead, so LobbyShopController hides the sections for them and they aren't painted.
local ShopCards = {}

local function crateFree(state: State): boolean
	return state.premium.paidRandomAllowed ~= true
end

local function rankOf(kind: MedalPrice.Kind, id: string): number
	if kind == "Weapon" then
		local weapon = WeaponConfig.Weapons[id]
		for index, rarity in WeaponConfig.Rarities do
			if weapon and rarity.id == weapon.rarity then
				return index
			end
		end
		return 0
	end
	local tier = if kind == "Explosion"
		then (ExplosionConfig.Get(id) or {} :: any).tier
		else (SkinConfig.Get(id) or {} :: any).tier
	return TIER_RANK[tier] or 0
end

-- Rarest first, then by id.
local function sorted(kind: MedalPrice.Kind): { string }
	local list = MedalPrice.Drops(kind)
	table.sort(list, function(a, b)
		local ra, rb = rankOf(kind, a), rankOf(kind, b)
		return if ra == rb then a < b else ra > rb
	end)
	return list
end

local function setName(card: Instance, name: string)
	local plate = child(card, "name_label")
	for _, label in { "name_text", "name_shadow" } do
		setText(child(plate, label), string.upper(name))
	end
end

local function fadePicture(target: Instance?, fade: number)
	if target and target:IsA("ImageLabel") then
		target.ImageTransparency = fade
	end
end

-- The card's Medal button buys it outright; its own buy button shows the Robux price (or OWNED). Clicking the rest of
-- the card only ever prompts Robux, which Roblox confirms, so Medals are only spent on the Medal button itself.
local function paintBuy(
	state: State,
	card: GuiObject,
	buttonName: string,
	kind: string,
	id: string,
	owned: boolean,
	robux: string?,
	promptRobux: () -> ()
)
	local button = child(card, buttonName)
	local medal = child(card, MEDAL_BUTTON)
	local price = MedalPrice.Of(kind, id)
	local medalShown = price ~= nil and not owned
	ShopKit.Show(medal, medalShown)
	ShopKit.Show(button, owned or robux ~= nil or price == nil)
	ShopKit.Price(button, owned, robux or "")
	ShopKit.Dim(button, owned or robux == nil)
	ShopKit.Pair(medal, button, medalShown and robux ~= nil)
	if price and medal then
		ShopKit.Price(medal, false, Format.Comma(price))
		ShopKit.Connect(state, medal, function()
			state.buyWithMedals(kind, id, price)
		end)
	end
	ShopKit.ConnectCard(state, card, button, function()
		if not owned and robux then
			promptRobux()
		end
	end)
end

function ShopCards.PaintWeapons(state: State)
	if not crateFree(state) then
		return
	end
	local list = sorted("Weapon")
	local cards = ShopKit.Fill(child(state.scroll, "weapons_container"), "Weapon_image", #list)
	for index, card in cards do
		local id = list[index]
		local weapon = if id then WeaponConfig.Weapons[id] else nil
		card.LayoutOrder = index
		card.Visible = weapon ~= nil
		if not id or not weapon then
			continue
		end
		local owned = ArenaArsenal.unlocked[id] == true
		setName(card, weapon.name)
		local rarity = card:FindFirstChild("rarity_text", true)
		if rarity and rarity:IsA("TextLabel") then
			rarity.Text = string.upper(weapon.rarity)
			TextStyle.Apply(rarity, weapon.rarity)
		end
		if card:IsA("ImageLabel") then
			card.ImageColor3 = ShopKit.Darken(ArenaArsenal.RarityColor(id), owned)
		end
		local fade = if owned then ShopKit.OWNED_FADE else 0
		local icon = child(card, "weapon_icon")
		local pictured = CardKit.Picture(icon, ImagesConfig.Weapon(id))
		fadePicture(icon, fade)
		local view = child(card, "weapon_view")
		if view and view:IsA("ViewportFrame") then
			local drop: CrateConfig.Drop = { kind = "Weapon", id = id, name = weapon.name, weight = 0 }
			view.Visible = not pictured and ShopKit.ShowWeapon(view, drop)
			view.ImageTransparency = fade
		end
		ShopKit.Show(child(card, "odds_text"), false)
		ShopKit.Show(child(card, "owned_check"), owned)
		setText(child(card, "stat_text"), `{weapon.damage}-{weapon.maxDamage} DMG`)
		local offer = PremiumShopConfig.WeaponProducts[id]
		local robux = if offer then ShopText.RobuxAmount(offer.Product, offer.Robux) else nil
		paintBuy(state, card, "but_button", "Weapon", id, owned, robux, function()
			PromptProduct:Fire({ kind = "weapon", id = id })
		end)
		state.items[`Weapon:{id}`] = card
	end
end

-- Each explosion card takes its explosion's fireball colour.
function ShopCards.PaintExplosions(state: State)
	if not crateFree(state) then
		return
	end
	local list = sorted("Explosion")
	local cards = ShopKit.Fill(child(state.scroll, "names"), "explosion_card", #list)
	for index, card in cards do
		local id = list[index]
		local explosion = if id then ExplosionConfig.Get(id) else nil
		card.LayoutOrder = index
		card.Visible = explosion ~= nil
		if not id or not explosion then
			continue
		end
		local owned = state.ownedExplosions[id] == true
		setName(card, explosion.name)
		local color = if explosion.palette then explosion.palette.fireball else nil
		if color and card:IsA("ImageLabel") then
			card.ImageColor3 = ShopKit.Darken(color, owned)
		end
		local fade = if owned then ShopKit.OWNED_FADE else 0
		local icon = child(card, "explosion_icon")
		local pictured = CardKit.Picture(icon, ImagesConfig.Explosion(id))
		fadePicture(icon, fade)
		local glyph = child(card, "glyph_text")
		if glyph and glyph:IsA("TextLabel") then
			glyph.Visible = not pictured
			local text, glyphColor = CardKit.BlastGlyphs(id)
			glyph.Text = text
			glyph.TextColor3 = glyphColor or glyph.TextColor3
			glyph.TextTransparency = fade
		end
		ShopKit.Show(child(card, "owned_check"), owned)
		local offer = PremiumShopConfig.ExplosionProducts[id]
		local robux = if offer then ShopText.RobuxAmount(offer.Product, offer.Robux) else nil
		paintBuy(state, card, "claim_button", "Explosion", id, owned, robux, function()
			PromptProduct:Fire({ kind = "explosion", id = id })
		end)
		state.items[`Explosion:{id}`] = card
	end
end

function ShopCards.PaintSkins(state: State)
	if not crateFree(state) then
		return
	end
	local list = sorted("Skin")
	local cards = ShopKit.Fill(child(state.scroll, "skins"), "offer_card", #list)
	local ownedSkins = if type(state.premium.ownedSkins) == "table" then state.premium.ownedSkins else {}
	for index, card in cards do
		local id = list[index]
		local skin = if id then SkinConfig.Get(id) else nil
		card.LayoutOrder = index
		card.Visible = skin ~= nil
		if not id or not skin then
			continue
		end
		local offer = PremiumShopConfig.SkinProducts[id]
		local owned = ownedSkins[id] == true
		setName(card, skin.name)
		local tierText = card:FindFirstChild("tier_text", true)
		if tierText and tierText:IsA("TextLabel") then
			tierText.Text = string.upper(skin.tier)
			TextStyle.Apply(tierText, skin.tier)
		end
		if card:IsA("ImageLabel") then
			card.ImageColor3 = ShopKit.Darken(SkinConfig.TierColors[skin.tier] or card.ImageColor3, owned)
		end
		local fade = if owned then ShopKit.OWNED_FADE else 0
		local icon = child(card, "skin_icon")
		local pictured = CardKit.SkinIcon(icon, id)
		fadePicture(icon, fade)
		local view = child(card, "skin_view")
		local modelled = not pictured
			and view ~= nil
			and view:IsA("ViewportFrame")
			and CardKit.ShowTank(view, id, ShopKit.TANK_DISTANCE)
		if view and view:IsA("ViewportFrame") then
			view.Visible = modelled
			view.ImageTransparency = fade
		end
		ShopKit.Show(child(card, "owned_check"), owned)
		local tier = if offer then PremiumShopConfig.SkinTiers[offer.Tier] else nil
		local robux = if offer then ShopText.RobuxAmount(offer.Product, if tier then tier.Robux else 0) else nil
		paintBuy(state, card, "buy_button", "Skin", id, owned, robux, function()
			PromptProduct:Fire({ kind = "skin", id = id })
		end)
		state.items[`Skin:{id}`] = card
	end
end

return ShopCards
