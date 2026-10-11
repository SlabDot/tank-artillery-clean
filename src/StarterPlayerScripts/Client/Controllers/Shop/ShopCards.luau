--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.PremiumShopConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local TextStyle = require(ReplicatedStorage.Shared.Util.TextStyle)
local CardKit = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("CardKit"))
local ArenaArsenal = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("ArenaArsenal"))
local ShopKit = require(script.Parent:WaitForChild("ShopKit"))
local ShopText = require(script.Parent:WaitForChild("ShopText"))

local PromptProduct = Packet("PromptProduct")

local SKIN_TIER_ORDER: { [string]: number } = { Common = 1, Rare = 2, Epic = 3, Legendary = 4 }

type State = ShopKit.State

local child, setText = ShopKit.Child, ShopKit.SetText

local ShopCards = {}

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

-- The War weapons, the only ones sold for Robux: bought directly (`PremiumShopConfig.WeaponProducts`) or won from
-- the War Crate, in the crate's order with its odds.
function ShopCards.PaintWeapons(state: State)
	local cards = ShopKit.Named(child(state.scroll, "weapons_container"), "Weapon_image")
	local crate = CrateConfig.Crates.War
	local drops: { CrateConfig.Drop } = if crate then crate.drops else {}
	local odds = CrateConfig.Odds(drops)
	local index = 0
	for dropIndex, drop in drops do
		local weapon = WeaponConfig.Weapons[drop.id]
		if drop.kind ~= "Weapon" or not weapon then
			continue
		end
		index += 1
		local card = cards[index]
		if not card then
			break
		end
		local owned = ArenaArsenal.unlocked[drop.id] == true
		setName(card, weapon.name)
		local rarity = card:FindFirstChild("rarity_text", true)
		if rarity and rarity:IsA("TextLabel") then
			rarity.Text = string.upper(weapon.rarity)
			TextStyle.Apply(rarity, weapon.rarity)
		end
		if card:IsA("ImageLabel") then
			card.ImageColor3 = ShopKit.Darken(ArenaArsenal.RarityColor(drop.id), owned)
		end
		local fade = if owned then ShopKit.OWNED_FADE else 0
		local icon = child(card, "weapon_icon")
		local pictured = CardKit.Picture(icon, ImagesConfig.Weapon(drop.id))
		fadePicture(icon, fade)
		local view = child(card, "weapon_view")
		if view and view:IsA("ViewportFrame") then
			view.Visible = not pictured and ShopKit.ShowWeapon(view, drop)
			view.ImageTransparency = fade
		end
		local chance = child(card, "odds_text")
		setText(chance, ShopKit.OddsText(odds[dropIndex]))
		ShopKit.Show(chance, not owned)
		ShopKit.Show(child(card, "owned_check"), owned)
		setText(child(card, "stat_text"), `{weapon.damage}-{weapon.maxDamage} DMG`)
		local button = child(card, "but_button")
		local offer = PremiumShopConfig.WeaponProducts[drop.id]
		ShopKit.Price(button, owned, if offer then ShopText.RobuxAmount(offer.Product, offer.Robux) else "")
		ShopKit.Dim(button, owned or offer == nil)
		if offer then
			state.items[`Weapon:{drop.id}`] = card
		end
		ShopKit.ConnectCard(state, card, button, function()
			if not owned and offer then
				PromptProduct:Fire({ kind = "weapon", id = drop.id })
			end
		end)
	end
	for extra = index + 1, #cards do
		cards[extra].Visible = false
	end
end

-- The paid explosions, bought directly (`PremiumShopConfig.ExplosionProducts`) or won from the Premium Blast Crate;
-- each card takes its explosion's fireball colour.
function ShopCards.PaintExplosions(state: State)
	local cards = ShopKit.Named(child(state.scroll, "names"), "explosion_card")
	local index = 0
	for _, explosion in ExplosionConfig.Explosions do
		if explosion.free then
			continue
		end
		index += 1
		local card = cards[index]
		if not card then
			break
		end
		local owned = state.ownedExplosions[explosion.id] == true
		setName(card, explosion.name)
		local color = if explosion.palette then explosion.palette.fireball else nil
		if color and card:IsA("ImageLabel") then
			card.ImageColor3 = ShopKit.Darken(color, owned)
		end
		local fade = if owned then ShopKit.OWNED_FADE else 0
		local icon = child(card, "explosion_icon")
		local pictured = CardKit.Picture(icon, ImagesConfig.Explosion(explosion.id))
		fadePicture(icon, fade)
		local glyph = child(card, "glyph_text")
		if glyph and glyph:IsA("TextLabel") then
			glyph.Visible = not pictured
			local text, glyphColor = CardKit.BlastGlyphs(explosion.id)
			glyph.Text = text
			glyph.TextColor3 = glyphColor or glyph.TextColor3
			glyph.TextTransparency = fade
		end
		ShopKit.Show(child(card, "owned_check"), owned)
		local offer = PremiumShopConfig.ExplosionProducts[explosion.id]
		local button = child(card, "claim_button")
		ShopKit.Price(button, owned, if offer then ShopText.RobuxAmount(offer.Product, offer.Robux) else "")
		ShopKit.Dim(button, owned or offer == nil)
		if offer then
			state.items[`Explosion:{explosion.id}`] = card
		end
		ShopKit.ConnectCard(state, card, button, function()
			if not owned and offer then
				PromptProduct:Fire({ kind = "explosion", id = explosion.id })
			end
		end)
	end
	for extra = index + 1, #cards do
		cards[extra].Visible = false
	end
end

-- The skins sold for Robux, rarest first.
local function skinOrder(): { SkinConfig.Skin }
	local skins = {}
	for _, skin in SkinConfig.Skins do
		if PremiumShopConfig.SkinProducts[skin.id] then
			table.insert(skins, skin)
		end
	end
	local rank: { [SkinConfig.Skin]: number } = {}
	for index, skin in SkinConfig.Skins do
		rank[skin] = index
	end
	table.sort(skins, function(a, b)
		local ta, tb = SKIN_TIER_ORDER[a.tier] or 0, SKIN_TIER_ORDER[b.tier] or 0
		if ta ~= tb then
			return ta > tb
		end
		return rank[a] < rank[b]
	end)
	return skins
end

function ShopCards.PaintSkins(state: State)
	local section = child(state.scroll, "skins")
	local cards = ShopKit.Named(section, "offer_card")
	local template = cards[1]
	if not template then
		return
	end
	local skins = skinOrder()
	-- The authored section holds sample cards; one card per skin is cloned from the first.
	for _ = #cards + 1, #skins do
		local copy = template:Clone()
		copy.Parent = section
		table.insert(cards, copy)
	end
	local ownedSkins = if type(state.premium.ownedSkins) == "table" then state.premium.ownedSkins else {}
	for index, card in cards do
		local skin = skins[index]
		card.LayoutOrder = template.LayoutOrder + index
		card.Visible = skin ~= nil
		if not skin then
			continue
		end
		local id = skin.id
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
		local button = child(card, "buy_button")
		local tier = if offer then PremiumShopConfig.SkinTiers[offer.Tier] else nil
		local price = if offer then ShopText.RobuxAmount(offer.Product, if tier then tier.Robux else 0) else ""
		ShopKit.Price(button, owned, price)
		ShopKit.Dim(button, owned)
		state.items[`Skin:{id}`] = card
		ShopKit.ConnectCard(state, card, button, function()
			if not owned and offer then
				PromptProduct:Fire({ kind = "skin", id = id })
			end
		end)
	end
end

return ShopCards
