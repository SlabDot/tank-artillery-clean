--!strict
-- Who a queue-fill bot appears to be: a username in the styles real players use, a display name, a level and an
-- outfit. The server makes them; clients turn a look into a HumanoidDescription to show the avatar.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotIdentityConfig = require(ReplicatedStorage.Shared.Config.Match.BotIdentityConfig)
local ClassesConfig = require(ReplicatedStorage.Shared.Config.Progression.ClassesConfig)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.Weapons.ExplosionConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.Cosmetics.SkinConfig)

local CONFIG = BotIdentityConfig

-- Item ids, plus the index of the skin tone in BotIdentityConfig.SkinTones. Plain numbers, so it travels in packets.
export type Look = { skin: number, hair: number, hat: number?, glasses: number?, shirt: number, pants: number }
export type Identity = {
	userId: number,
	name: string,
	displayName: string,
	level: number,
	look: Look?,
	skinId: string,
	explosionId: string,
	classId: string,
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
		hair = pick(random, CONFIG.Hair),
		hat = if random:NextNumber() < CONFIG.HatChance then pick(random, CONFIG.Hats) else nil,
		glasses = if random:NextNumber() < CONFIG.GlassesChance then pick(random, CONFIG.Glasses) else nil,
		shirt = pick(random, CONFIG.Shirts),
		pants = pick(random, CONFIG.Pants),
	}
end

-- A random pick among the items a player at `level` owns without buying anything.
local function owned(random: Random, items: { any }, level: number, fallback: string): string
	local choices = {}
	for _, item in items do
		if item.free and (item.unlockLevel == nil or item.unlockLevel <= level) then
			table.insert(choices, item.id)
		end
	end
	return if #choices > 0 then pick(random, choices) else fallback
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
	description.HairAccessory = if type(data.hair) == "number" then tostring(data.hair) else ""
	description.HatAccessory = if type(data.hat) == "number" then tostring(data.hat) else ""
	description.FaceAccessory = if type(data.glasses) == "number" then tostring(data.glasses) else ""
	description.Shirt = if type(data.shirt) == "number" then data.shirt else 0
	description.Pants = if type(data.pants) == "number" then data.pants else 0
	return description
end

return BotIdentity
