--!strict
-- The game's text looks: a light top, a saturated middle and a deep bottom (a vertical UIGradient over white text),
-- outlined by a UIStroke in a very dark shade of the same hue rather than black. Rarity names share their keys with
-- WeaponConfig.Rarities and SkinConfig tiers. A style with `stops` uses them instead of top/mid/bottom (a hard
-- "comic" split is two stops close together), turned by `rotation` degrees (90 = top to bottom).

export type Stop = { at: number, color: Color3 }
export type Style = { top: Color3, mid: Color3, bottom: Color3, stroke: Color3, stops: { Stop }?, rotation: number? }

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local function split(top: Color3, above: Color3, below: Color3, bottom: Color3): { Stop }
	return {
		{ at = 0, color = top },
		{ at = 0.5, color = above },
		{ at = 0.52, color = below },
		{ at = 1, color = bottom },
	}
end

local TextStyleConfig = {}

TextStyleConfig.Styles = {
	Common = { top = rgb(255, 255, 255), mid = rgb(222, 229, 238), bottom = rgb(158, 172, 190), stroke = rgb(28, 36, 48) },
	Uncommon = { top = rgb(232, 255, 214), mid = rgb(124, 232, 96), bottom = rgb(46, 170, 52), stroke = rgb(12, 52, 16) },
	Rare = { top = rgb(222, 247, 255), mid = rgb(84, 196, 255), bottom = rgb(30, 118, 255), stroke = rgb(10, 36, 92) },
	Epic = { top = rgb(246, 224, 255), mid = rgb(198, 112, 255), bottom = rgb(132, 46, 230), stroke = rgb(44, 12, 82) },
	Legendary = { top = rgb(255, 248, 196), mid = rgb(255, 204, 64), bottom = rgb(255, 136, 0), stroke = rgb(90, 40, 0) },
	Mythic = { top = rgb(255, 222, 232), mid = rgb(255, 92, 140), bottom = rgb(214, 18, 72), stroke = rgb(76, 0, 26) },
	Gold = { top = rgb(255, 250, 210), mid = rgb(255, 214, 72), bottom = rgb(255, 150, 20), stroke = rgb(84, 40, 0) },
	Green = { top = rgb(236, 255, 214), mid = rgb(128, 240, 92), bottom = rgb(40, 184, 48), stroke = rgb(14, 56, 12) },
	Red = { top = rgb(255, 226, 220), mid = rgb(255, 104, 84), bottom = rgb(214, 36, 30), stroke = rgb(74, 8, 6) },
	Blue = { top = rgb(230, 246, 255), mid = rgb(120, 200, 255), bottom = rgb(44, 140, 255), stroke = rgb(12, 40, 96) },
	-- Shop offer titles: no pale top, so they stay rich on bright cards; ink outline like headlines.
	TitleGold = { top = rgb(255, 238, 110), mid = rgb(255, 196, 0), bottom = rgb(255, 118, 0), stroke = rgb(21, 23, 28) },
	TitleGreen = { top = rgb(214, 255, 120), mid = rgb(120, 232, 40), bottom = rgb(34, 164, 20), stroke = rgb(21, 23, 28) },
	TitleRoyal ={ top = rgb(236, 180, 255), mid = rgb(184, 84, 255), bottom = rgb(110, 26, 214), stroke = rgb(21, 23, 28) },
	-- The crate reveal: amounts and prompts split gold, titles and Legendary fire, tier names split in their hue.
	ComicGold = {
		top = rgb(255, 250, 190),
		mid = rgb(255, 225, 80),
		bottom = rgb(255, 120, 0),
		stroke = rgb(70, 30, 0),
		stops = split(rgb(255, 250, 190), rgb(255, 225, 80), rgb(255, 165, 25), rgb(255, 120, 0)),
	},
	ComicSilver = {
		top = rgb(255, 255, 255),
		mid = rgb(228, 234, 242),
		bottom = rgb(135, 148, 170),
		stroke = rgb(28, 36, 48),
		stops = split(rgb(255, 255, 255), rgb(228, 234, 242), rgb(170, 182, 200), rgb(135, 148, 170)),
	},
	ComicBlue = {
		top = rgb(235, 250, 255),
		mid = rgb(130, 215, 255),
		bottom = rgb(25, 100, 230),
		stroke = rgb(10, 36, 92),
		stops = split(rgb(235, 250, 255), rgb(130, 215, 255), rgb(45, 150, 255), rgb(25, 100, 230)),
	},
	ComicPurple = {
		top = rgb(248, 230, 255),
		mid = rgb(215, 150, 255),
		bottom = rgb(120, 35, 215),
		stroke = rgb(44, 12, 82),
		stops = split(rgb(248, 230, 255), rgb(215, 150, 255), rgb(160, 70, 245), rgb(120, 35, 215)),
	},
	Fire = {
		top = rgb(255, 255, 200),
		mid = rgb(255, 205, 60),
		bottom = rgb(215, 35, 35),
		stroke = rgb(80, 10, 0),
		stops = {
			{ at = 0, color = rgb(255, 255, 200) },
			{ at = 0.35, color = rgb(255, 205, 60) },
			{ at = 0.7, color = rgb(255, 110, 30) },
			{ at = 1, color = rgb(215, 35, 35) },
		},
	},
	-- Names and plain labels: solid white, only the dark outline.
	White = { top = rgb(255, 255, 255), mid = rgb(255, 255, 255), bottom = rgb(255, 255, 255), stroke = rgb(24, 22, 32) },
} :: { [string]: Style }

-- How far up the label the middle colour sits (0 = top, 1 = bottom).
TextStyleConfig.MidPoint = 0.5

return TextStyleConfig
