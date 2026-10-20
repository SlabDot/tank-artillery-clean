--!strict
-- Who a bot appears to be: a username in the styles real players use, a display name, a level, an outfit, the skin
-- and explosion it shows and the crate weapons it carries. The server makes them; clients turn a look into a HumanoidDescription to show the avatar.

local BotIdentityConfig = require("@game/ReplicatedStorage/Shared/Config/Match/BotIdentityConfig")
local ClassesConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/ClassesConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local CONFIG = BotIdentityConfig

-- Item ids, plus the index of the skin tone in BotIdentityConfig.SkinTones. Plain numbers, so it travels in packets.
export type Look = {
	skin: number,
	face: number?,
	hair: number,
	hat: number?,
	glasses: number?,
	shirt: number,
	pants: number,
}
export type Identity = {
	userId: number,
	name: string,
	displayName: string,
	level: number,
	look: Look?,
	skinId: string,
	explosionId: string,
	classId: string,
	-- Weapons beyond those its level unlocks (crate weapons), added to its arsenal.
	weapons: { string }?,
}

local BotIdentity = {}

local function pick<T>(random: Random, list: { T }): T
	return list[random:NextInteger(1, #list)]
end

local function username(random: Random): (string, string)
	local word = pick(random, CONFIG.Words)
	local pattern = pick(random, CONFIG.Patterns)
	local name = pattern
		:gsub("{Word}", function()
			return pick(random, CONFIG.Words)
		end)
		:gsub("{word}", function()
			return string.lower(pick(random, CONFIG.Words))
		end)
		:gsub("{Tail}", function()
			return pick(random, CONFIG.Tails)
		end)
		:gsub("{tail}", function()
			return string.lower(pick(random, CONFIG.Tails))
		end)
		:gsub("{n2}", function()
			return tostring(random:NextInteger(10, 99))
		end)
		:gsub("{n4}", function()
			return tostring(random:NextInteger(1000, 9999))
		end)
	return name, word
end

local function displayName(random: Random, name: string, word: string): string
	if random:NextNumber() < CONFIG.DisplayAsUsername then
		return name
	end
	return if random:NextNumber() < 0.5 then word else string.lower(word)
end

local function look(random: Random): Look
	return {
		skin = random:NextInteger(1, #CONFIG.SkinTones),
		face = pick(random, CONFIG.Faces),
		hair = pick(random, CONFIG.Hair),
		hat = if random:NextNumber() < CONFIG.HatChance then pick(random, CONFIG.Hats) else nil,
		glasses = if random:NextNumber() < CONFIG.GlassesChance then pick(random, CONFIG.Glasses) else nil,
		shirt = pick(random, CONFIG.Shirts),
		pants = pick(random, CONFIG.Pants),
	}
end

-- A random pick among the items a player at `level` owns without buying anything.
local RARE_TIERS: { [string]: boolean } = { Rare = true, Epic = true, Legendary = true, Mythic = true }

-- How likely a bot of `level` shows an item of `tier`.
local function weightOf(tier: string?, level: number): number
	local weight = (CONFIG.TierWeights :: any)[tier or "Common"] or 1
	if tier and RARE_TIERS[tier] then
		weight *= math.clamp(level / CONFIG.RareFullLevel, CONFIG.RareMinShare, 1)
	end
	return weight
end

local function weighted(random: Random, choices: { { id: string, weight: number } }, fallback: string): string
	local total = 0
	for _, choice in choices do
		total += choice.weight
	end
	if total <= 0 then
		return fallback
	end
	local roll = random:NextNumber() * total
	for _, choice in choices do
		roll -= choice.weight
		if roll <= 0 then
			return choice.id
		end
	end
	return choices[#choices].id
end

-- A skin or explosion as a player of `level` might have one: free ones they have reached, or any won from a crate.
local function owned(random: Random, items: { any }, level: number, fallback: string): string
	local choices = {}
	for _, item in items do
		local reached = item.free and (item.unlockLevel == nil or item.unlockLevel <= level)
		if reached or not item.free then
			table.insert(choices, { id = item.id, weight = weightOf(item.tier, level) })
		end
	end
	return weighted(random, choices, fallback)
end

-- Crate weapons a player of `level` might carry: crate-only ones, or free ones they have not reached yet.
local function crateWeapons(random: Random, level: number): { string }
	local choices = {}
	for _, id in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[id]
		if weapon and weapon.ammo ~= nil and (weapon.paid or weapon.unlockLevel > level) then
			table.insert(choices, { id = id, weight = weightOf(weapon.rarity, level) })
		end
	end
	local list = {}
	for _ = 1, CONFIG.CrateWeaponsMax do
		if random:NextNumber() < CONFIG.CrateWeaponChance and #choices > 0 then
			local id = weighted(random, choices, "")
			for index, choice in choices do
				if choice.id == id then
					table.remove(choices, index)
					break
				end
			end
			table.insert(list, id)
		end
	end
	return list
end

-- `count` bots with unique names and ids from `firstUserId` downward (negative, so never a real account), at levels
-- around `level`.
function BotIdentity.Make(count: number, level: number, firstUserId: number): { Identity }
	local random = Random.new()
	local taken: { [string]: boolean } = {}
	local made: { Identity } = {}
	for index = 1, count do
		local name, word = username(random)
		while taken[string.lower(name)] do
			name, word = username(random)
		end
		taken[string.lower(name)] = true
		local spread = random:NextInteger(-CONFIG.LevelSpread, CONFIG.LevelSpread)
		local botLevel = math.max(CONFIG.MinLevel, math.floor(level + spread))
		table.insert(made, {
			userId = firstUserId - (index - 1),
			name = name,
			displayName = displayName(random, name, word),
			level = botLevel,
			look = look(random),
			skinId = owned(random, SkinConfig.Skins, botLevel, SkinConfig.Default),
			explosionId = owned(random, ExplosionConfig.Explosions, botLevel, ExplosionConfig.Default),
			classId = pick(random, ClassesConfig.Classes).id,
			weapons = crateWeapons(random, botLevel),
		})
	end
	return made
end

-- The avatar a look describes; nil when the payload is malformed.
function BotIdentity.Description(data: any): HumanoidDescription?
	if type(data) ~= "table" or type(data.skin) ~= "number" then
		return nil
	end
	local description = Instance.new("HumanoidDescription")
	local skin = CONFIG.SkinTones[data.skin] or CONFIG.SkinTones[1]
	description.HeadColor = skin
	description.TorsoColor = skin
	description.LeftArmColor = skin
	description.RightArmColor = skin
	description.LeftLegColor = skin
	description.RightLegColor = skin
	description.Head = CONFIG.Head
	description.Face = if type(data.face) == "number" then data.face else CONFIG.Faces[1]
	description.HairAccessory = if type(data.hair) == "number" then tostring(data.hair) else ""
	description.HatAccessory = if type(data.hat) == "number" then tostring(data.hat) else ""
	description.FaceAccessory = if type(data.glasses) == "number" then tostring(data.glasses) else ""
	description.Shirt = if type(data.shirt) == "number" then data.shirt else 0
	description.Pants = if type(data.pants) == "number" then data.pants else 0
	return description
end

return BotIdentity
