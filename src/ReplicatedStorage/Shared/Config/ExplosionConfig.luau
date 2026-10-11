--!strict

export type Tier = "Common" | "Rare" | "Epic" | "Legendary"

export type Palette = {
	fireball: Color3,
	hot: Color3,
	ring: Color3,
	sparks: { Color3 },
	smokeDark: Color3,
	smokeLight: Color3,
}

export type Explosion = {
	id: string,
	name: string,
	description: string,
	free: boolean,
	-- Owned once the account reaches this level, even if not free; nil = free ones are owned from the start.
	unlockLevel: number?,
	tier: Tier,
	-- nil keeps the weapon's own blast colours.
	palette: Palette?,
	glyphs: { string },
	glyphColors: { Color3 },
	-- An SFXController sound played over DeathBoom when this style goes off.
	sound: string?,
}

local ExplosionConfig = {}

ExplosionConfig.Default = "ClassicKaboom"

ExplosionConfig.WeaponBlend = 0.25
-- A style plays as the death explosion of a tank its owner destroys, this big (studs of radius).
ExplosionConfig.DeathRadius = 28
-- Every death explosion booms with this; a style's own `sound` plays on top.
ExplosionConfig.DeathBoom = "Blast_Big"
-- Degrees an authored explosion leans toward the side-on camera, so rings and splashes laid on the ground read as
-- shapes instead of lines. A `CameraTilt` attribute on an Assets/ExplosionFx model overrides it.
ExplosionConfig.CameraTilt = 55
ExplosionConfig.GlyphCount = 6
ExplosionConfig.GlyphSeconds = 0.9
ExplosionConfig.GlyphTextSize = 30
ExplosionConfig.GlyphReach = 1.4

local rgb = Color3.fromRGB
local RAINBOW = {
	rgb(255, 80, 80),
	rgb(255, 170, 60),
	rgb(255, 230, 70),
	rgb(110, 220, 100),
	rgb(80, 170, 255),
	rgb(180, 110, 255),
}

ExplosionConfig.Explosions = {
	{
		id = "ClassicKaboom",
		name = "Classic Kaboom",
		description = "Orange blast, chunky smoke, yellow stars.",
		free = true,
		tier = "Common",
		glyphs = { "★" },
		glyphColors = { rgb(255, 230, 90) },
	},
	{
		id = "BubbleBurst",
		name = "Bubble Burst",
		description = "Blue bubble, rainbow bubbles.",
		free = true,
		tier = "Common",
		unlockLevel = 4,
		palette = {
			fireball = rgb(90, 170, 255),
			hot = rgb(200, 235, 255),
			ring = rgb(120, 200, 255),
			sparks = RAINBOW,
			smokeDark = rgb(150, 200, 240),
			smokeLight = rgb(220, 240, 255),
		},
		glyphs = { "○" },
		glyphColors = RAINBOW,
		sound = "Bubble_Pop",
	},
	{
		id = "SlimeSplash",
		name = "Slime Splash",
		description = "Lime green blobs.",
		free = true,
		tier = "Common",
		unlockLevel = 34,
		palette = {
			fireball = rgb(140, 230, 40),
			hot = rgb(220, 255, 120),
			ring = rgb(170, 255, 70),
			sparks = { rgb(120, 220, 40), rgb(80, 190, 30), rgb(200, 255, 90) },
			smokeDark = rgb(70, 120, 40),
			smokeLight = rgb(150, 200, 100),
		},
		glyphs = { "●" },
		glyphColors = { rgb(140, 230, 40), rgb(90, 200, 30) },
		sound = "Splat",
	},
	{
		id = "FrostyFizzle",
		name = "Frosty Fizzle",
		description = "Ice shell, snowflakes, blue sparkles.",
		free = true,
		tier = "Common",
		unlockLevel = 14,
		palette = {
			fireball = rgb(140, 210, 255),
			hot = rgb(235, 250, 255),
			ring = rgb(180, 230, 255),
			sparks = { rgb(200, 240, 255), rgb(120, 190, 255), rgb(255, 255, 255) },
			smokeDark = rgb(170, 200, 230),
			smokeLight = rgb(235, 245, 255),
		},
		glyphs = { "❄", "✦" },
		glyphColors = { rgb(255, 255, 255), rgb(150, 210, 255) },
		sound = "Zap",
	},
	{
		id = "PetalPop",
		name = "Petal Pop",
		description = "Flower burst, colorful petals.",
		free = true,
		tier = "Common",
		unlockLevel = 22,
		palette = {
			fireball = rgb(255, 120, 180),
			hot = rgb(255, 220, 235),
			ring = rgb(255, 160, 210),
			sparks = { rgb(255, 120, 180), rgb(255, 210, 80), rgb(180, 120, 255), rgb(255, 140, 90) },
			smokeDark = rgb(230, 170, 200),
			smokeLight = rgb(255, 230, 240),
		},
		glyphs = { "✿", "❀" },
		glyphColors = { rgb(255, 120, 180), rgb(255, 210, 80), rgb(180, 120, 255) },
		sound = "Reveal_Chime",
	},
	{
		id = "PartyPoof",
		name = "Party Poof",
		description = "Confetti and balloons.",
		free = true,
		tier = "Common",
		unlockLevel = 46,
		palette = {
			fireball = rgb(255, 180, 60),
			hot = rgb(255, 245, 200),
			ring = rgb(255, 90, 160),
			sparks = RAINBOW,
			smokeDark = rgb(220, 200, 230),
			smokeLight = rgb(255, 245, 250),
		},
		glyphs = { "🎉", "🎈" },
		glyphColors = { rgb(255, 255, 255) },
		sound = "Reveal_Burst",
	},
	{
		id = "GalaxyGulp",
		name = "Galaxy Gulp",
		description = "Purple portal that swallows the blast into a galaxy.",
		free = false,
		tier = "Epic",
		unlockLevel = 58,
		palette = {
			fireball = rgb(130, 60, 220),
			hot = rgb(220, 170, 255),
			ring = rgb(170, 90, 255),
			sparks = { rgb(90, 60, 200), rgb(200, 120, 255), rgb(255, 255, 255), rgb(80, 200, 255) },
			smokeDark = rgb(40, 20, 70),
			smokeLight = rgb(110, 70, 160),
		},
		glyphs = { "✦", "★" },
		glyphColors = { rgb(255, 255, 255), rgb(200, 150, 255), rgb(120, 210, 255) },
		sound = "Doom_Boom",
	},
	{
		id = "DragonHiccup",
		name = "Dragon Hiccup",
		description = "Rainbow fireball, golden sparks.",
		free = false,
		tier = "Legendary",
		unlockLevel = 74,
		palette = {
			fireball = rgb(255, 90, 40),
			hot = rgb(255, 230, 120),
			ring = rgb(255, 200, 60),
			sparks = { rgb(255, 210, 60), rgb(255, 170, 40), rgb(255, 80, 80), rgb(180, 110, 255) },
			smokeDark = rgb(90, 60, 50),
			smokeLight = rgb(170, 140, 120),
		},
		glyphs = { "✦" },
		glyphColors = { rgb(255, 215, 80), rgb(255, 240, 160) },
		sound = "Flame_Whoosh",
	},
	{
		id = "JackpotJamboree",
		name = "Jackpot Jamboree",
		description = "Gold coins, stars and confetti.",
		free = false,
		tier = "Epic",
		unlockLevel = 85,
		palette = {
			fireball = rgb(255, 200, 40),
			hot = rgb(255, 250, 190),
			ring = rgb(255, 215, 60),
			sparks = { rgb(255, 210, 50), rgb(240, 170, 30), rgb(255, 245, 160) },
			smokeDark = rgb(200, 170, 90),
			smokeLight = rgb(250, 235, 190),
		},
		glyphs = { "💰", "⭐", "🎉" },
		glyphColors = { rgb(255, 255, 255) },
		sound = "Chaching",
	},
	{
		id = "RoyalCatastrophe",
		name = "Royal Catastrophe",
		description = "Pink-and-gold burst with paw prints and crowns.",
		free = false,
		tier = "Legendary",
		unlockLevel = 97,
		palette = {
			fireball = rgb(255, 120, 190),
			hot = rgb(255, 225, 130),
			ring = rgb(255, 200, 80),
			sparks = { rgb(255, 130, 200), rgb(255, 210, 80), rgb(255, 255, 255) },
			smokeDark = rgb(200, 130, 170),
			smokeLight = rgb(255, 220, 240),
		},
		glyphs = { "👑", "🐾" },
		glyphColors = { rgb(255, 255, 255) },
		sound = "Reveal_Jackpot",
	},
} :: { Explosion }

local byId: { [string]: Explosion } = {}
for _, explosion in ExplosionConfig.Explosions do
	byId[explosion.id] = explosion
end

function ExplosionConfig.Get(id: any): Explosion?
	return if type(id) == "string" then byId[id] else nil
end

function ExplosionConfig.Exists(id: any): boolean
	return ExplosionConfig.Get(id) ~= nil
end

function ExplosionConfig.IsFree(id: any): boolean
	local explosion = ExplosionConfig.Get(id)
	return explosion ~= nil and explosion.free
end

return ExplosionConfig
