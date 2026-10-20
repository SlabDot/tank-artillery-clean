--!strict
-- How queue-fill bots present themselves: usernames built from these parts in the styles real players use, a level
-- near the players they fill in for, and an outfit of free, Roblox-made catalog items (never another user's).

local BotIdentityConfig = {}

BotIdentityConfig.Words = {
	"Shadow", "Blaze", "Pixel", "Turbo", "Frost", "Storm", "Ninja", "Ghost", "Rocket", "Viper",
	"Nova", "Bolt", "Toast", "Noodle", "Pickle", "Waffle", "Mango", "Cookie", "Bacon", "Taco",
	"Dragon", "Tiger", "Wolf", "Panda", "Fox", "Shark", "Eagle", "Cobra", "Bunny", "Duck",
	"Sky", "Lava", "Ice", "Moon", "Star", "Cosmic", "Neon", "Crystal", "Thunder", "Ember",
	"Sniper", "Tank", "Cannon", "Boom", "Blast", "Gunner", "Rogue", "Ace", "Chief", "Captain",
	"Lucky", "Sneaky", "Crazy", "Silent", "Epic", "Mega", "Super", "Hyper", "Golden", "Dark",
}
BotIdentityConfig.Tails = {
	"Gamer", "Master", "King", "Queen", "Pro", "Kid", "Boy", "Girl", "Dude", "Player",
	"YT", "Plays", "Hunter", "Slayer", "Legend", "Squad", "Buddy", "Guy", "Bro", "Lord",
}
-- Username shapes: Word, Tail, a number (two or four digits) and separators, as real names mix them.
BotIdentityConfig.Patterns = {
	"{Word}{Tail}{n2}",
	"{Word}_{Tail}",
	"{word}{n4}",
	"{Word}{Word}{n2}",
	"xX{Word}Xx",
	"{word}_{word}{n2}",
	"{Word}{n4}",
	"its{Word}{Tail}",
	"{Word}{Tail}_{n2}",
	"{word}{tail}{n4}",
	"Not{Word}{n2}",
	"{Word}_{n4}",
}
-- Display names are often just the username, sometimes the Word part or a lower-case nickname.
BotIdentityConfig.DisplayAsUsername = 0.6

-- A bot's level is the average level of the real players in its match, moved up or down by up to this much.
BotIdentityConfig.LevelSpread = 4
BotIdentityConfig.MinLevel = 1

BotIdentityConfig.SkinTones = {
	Color3.fromRGB(255, 204, 153),
	Color3.fromRGB(234, 184, 146),
	Color3.fromRGB(204, 142, 105),
	Color3.fromRGB(175, 148, 131),
	Color3.fromRGB(124, 92, 70),
	Color3.fromRGB(86, 66, 54),
}
-- Roblox now gives a new avatar a dynamic head, which ignores classic faces and leaves every bot the same blank
-- stare. Bots wear the Roblox Classic Head instead, with one of these free Roblox faces (Smile, the commonest, weighted
-- up): Smile, Check It, Silly Fun, Smiling Girl, Man Face, YAAAWWN.
BotIdentityConfig.Head = 2432102561
BotIdentityConfig.Faces = { 144075659, 144075659, 144075659, 7074786, 7699174, 209994875, 86487700, 162068415 }
BotIdentityConfig.Hair = {
	63690008, 451221329, 376526888, 376524487, 376548738, 376527350, 451220849, 3814474927, 3814476174, 62234425,
	7193442167, 6993754725, 7193448258, 9244111257, 9174355709, 9243987340, 9244095135, 7193444640, 9243992729,
	9244097555, 7193448988, 9244089488, 9244021842, 9174354743, 7193386173, 7193449810, 7193445686, 7193450455,
	9174353649, 6993758617, 7193401217, 7193419595, 7193405096, 1103003368, 2956239660,
}
BotIdentityConfig.Hats = { 607702162, 417457461, 48474313, 2646473721, 607700713, 3403874988 }
BotIdentityConfig.HatChance = 0.25
BotIdentityConfig.Glasses = { 376526673, 376527500 }
BotIdentityConfig.GlassesChance = 0.15
BotIdentityConfig.Shirts = {
	144076358, 607785314, 398633584, 144076436, 398634295, 3670737444, 382538059, 398635081, 382537702, 382537085,
	382538295, 4047884939, 4047886060,
}
-- Bots wear and carry what real players of their level would: any skin or explosion, crate ones too, picked by these
-- rarity weights. Rare and rarer items only reach full weight from RareFullLevel, so a level 3 bot seldom shows a
-- legendary while a level 40 bot often does.
BotIdentityConfig.TierWeights = { Common = 4, Uncommon = 3, Rare = 2, Epic = 1, Legendary = 0.4, Mythic = 0.2 }
BotIdentityConfig.RareFullLevel = 30
BotIdentityConfig.RareMinShare = 0.15
-- Each bot gets up to CrateWeaponsMax extra weapons (crate-only ones, or free ones above its level, as players win
-- them), each with CrateWeaponChance, weighted by the same rarity weights.
BotIdentityConfig.CrateWeaponChance = 0.5
BotIdentityConfig.CrateWeaponsMax = 2
BotIdentityConfig.Pants = { 144076760, 398634487, 398633812, 398635338, 382537806, 382538503, 382537569, 382537950 }

return BotIdentityConfig
