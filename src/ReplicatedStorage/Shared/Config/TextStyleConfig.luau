--!strict
-- The game's text looks: a light top, a saturated middle and a deep bottom (a vertical UIGradient over white text),
-- outlined by a UIStroke in a very dark shade of the same hue rather than black. Rarity names share their keys with
-- WeaponConfig.Rarities and SkinConfig tiers.

export type Style = { top: Color3, mid: Color3, bottom: Color3, stroke: Color3 }

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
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
	-- Names and plain labels: solid white, only the dark outline.
	White = { top = rgb(255, 255, 255), mid = rgb(255, 255, 255), bottom = rgb(255, 255, 255), stroke = rgb(24, 22, 32) },
} :: { [string]: Style }

-- How far up the label the middle colour sits (0 = top, 1 = bottom).
TextStyleConfig.MidPoint = 0.5

return TextStyleConfig
