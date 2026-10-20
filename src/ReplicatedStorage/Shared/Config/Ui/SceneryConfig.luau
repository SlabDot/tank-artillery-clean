--!strict

export type Stratum = { color: Color3, thickness: number }

export type Theme = {
	name: string,
	skyTop: Color3,
	skyMid: Color3,
	skyBottom: Color3,
	orb: string,
	sun: Color3,
	stars: boolean,
	clouds: boolean,
	critters: boolean,
	cloud: Color3,
	backdrop: string,
	layers: string?,
	fringe: Color3?,
	-- A painted grass strip (SceneryConfig.GrassCaps) laid along the surface instead of flat grass colour.
	cap: string?,
	-- A vector ground (SceneryConfig.VectorGrounds): the mesh ground drawn from flat-coloured shapes, no images.
	vector: string?,
	-- A painted dirt image (SceneryConfig.DirtArts) shown through the ground below the surface.
	dirt: string?,
	-- Colour of freshly dug ground; the top soil stripe when absent. When set, upper soil stripes dug through
	-- also turn this colour, so a crater shows plain dirt instead of the stripes.
	dug: Color3?,
	-- Thin outline along dug ground; a lighter `dug` when absent.
	dugEdge: Color3?,
	ridges: { Color3 },
	ridgeLayers: { number },
	ridgeScale: number,
	accent: Color3,
	accentLight: Color3,
	grassEdge: Color3,
	grass: Color3,
	soil: { Stratum },
	rock: { Stratum },
	buried: { string },
	buriedColors: { Color3 },
	glow: Color3,
	decor: { string },
	leaf: { Color3 },
	trunk: Color3,
	boulder: Color3,
	flowers: { Color3 },
	post: Color3,
	lamp: Color3,
	ambient: Color3,
	tint: Color3,
	-- Transparency of the sky-coloured veil over the backdrop art (Layered.Haze); `skyBottom` is its colour.
	haze: number?,
}

local SceneryConfig = {}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local function layer(r: number, g: number, b: number, thickness: number): Stratum
	return { color = Color3.fromRGB(r, g, b), thickness = thickness }
end

-- The last soil layer reaches down to y = 0 and the last rock layer to the bottom of the world, so
-- their thickness is ignored. Every map is equally likely; see MapForSeed.
SceneryConfig.Themes = {
	{
		name = "Moon Pop",
		skyTop = rgb(0, 34, 129),
		skyMid = rgb(2, 38, 144),
		skyBottom = rgb(46, 40, 110),
		orb = "none",
		sun = rgb(220, 230, 255),
		stars = false,
		clouds = false,
		critters = false,
		cloud = rgb(220, 220, 255),
		backdrop = "layers",
		layers = "MoonPop",
		vector = "MoonPop",
		ridges = { rgb(130, 70, 180), rgb(110, 60, 160), rgb(81, 132, 235) },
		ridgeLayers = {},
		ridgeScale = 1,
		accent = rgb(81, 132, 235),
		accentLight = rgb(156, 190, 232),
		grassEdge = rgb(214, 222, 250),
		grass = rgb(168, 182, 236),
		dug = rgb(72, 86, 156),
		dugEdge = rgb(50, 56, 114),
		soil = { layer(84, 116, 196, 4), layer(74, 102, 180, 3), layer(64, 88, 162, 0) },
		rock = { layer(110, 60, 170, 12), layer(130, 76, 190, 4), layer(90, 46, 150, 22), layer(70, 36, 124, 0) },
		buried = { "streak", "streak", "crystal", "crystal", "stone" },
		buriedColors = { rgb(80, 236, 240), rgb(130, 250, 255) },
		glow = rgb(255, 110, 200),
		decor = {},
		leaf = { rgb(120, 236, 255) },
		trunk = rgb(110, 60, 170),
		boulder = rgb(130, 160, 230),
		flowers = {},
		post = rgb(90, 80, 140),
		lamp = rgb(130, 240, 255),
		ambient = rgb(130, 130, 170),
		tint = rgb(214, 222, 255),
		haze = 0.78,
	},
	{
		name = "Tropical Tumble",
		skyTop = rgb(34, 178, 246),
		skyMid = rgb(92, 203, 249),
		skyBottom = rgb(208, 232, 236),
		orb = "none",
		sun = rgb(249, 247, 174),
		stars = false,
		clouds = false,
		critters = true,
		cloud = rgb(255, 255, 255),
		backdrop = "layers",
		layers = "TropicalTumble",
		vector = "Tropical",
		ridges = { rgb(6, 188, 232), rgb(248, 172, 50), rgb(252, 205, 71) },
		ridgeLayers = {},
		ridgeScale = 1,
		accent = rgb(6, 188, 232),
		accentLight = rgb(170, 245, 240),
		grassEdge = rgb(156, 208, 96),
		grass = rgb(72, 156, 74),
		dug = rgb(220, 180, 124),
		dugEdge = rgb(168, 128, 82),
		soil = { layer(220, 180, 124, 9), layer(204, 160, 104, 0) },
		rock = { layer(188, 144, 94, 12), layer(222, 178, 118, 4), layer(170, 126, 82, 20), layer(148, 108, 72, 0) },
		buried = { "shell", "shell", "shell", "pocket", "pocket", "stone" },
		buriedColors = { rgb(255, 236, 220), rgb(255, 190, 200), rgb(250, 220, 160) },
		glow = rgb(40, 220, 210),
		decor = {},
		leaf = { rgb(40, 170, 80), rgb(70, 196, 90), rgb(30, 150, 90) },
		trunk = rgb(220, 110, 30),
		boulder = rgb(200, 180, 150),
		flowers = {},
		post = rgb(170, 120, 70),
		lamp = rgb(255, 220, 130),
		ambient = rgb(160, 160, 160),
		tint = rgb(255, 244, 224),
		haze = 0.62,
	},
	{
		name = "Candy Canyon",
		skyTop = rgb(112, 186, 255),
		skyMid = rgb(186, 206, 255),
		skyBottom = rgb(246, 228, 238),
		orb = "none",
		sun = rgb(255, 246, 200),
		stars = false,
		clouds = false,
		critters = true,
		cloud = rgb(255, 242, 250),
		backdrop = "layers",
		layers = "CandyCanyon",
		vector = "Candy",
		ridges = { rgb(159, 117, 171), rgb(233, 143, 192), rgb(232, 110, 120) },
		ridgeLayers = {},
		ridgeScale = 1,
		accent = rgb(233, 143, 192),
		accentLight = rgb(255, 238, 200),
		grassEdge = rgb(236, 160, 188),
		grass = rgb(214, 112, 152),
		dug = rgb(128, 76, 62),
		dugEdge = rgb(94, 52, 44),
		soil = { layer(128, 76, 62, 1.2), layer(112, 64, 52, 0) },
		rock = { layer(80, 32, 24, 12), layer(120, 50, 40, 4), layer(70, 28, 22, 22), layer(56, 22, 18, 0) },
		buried = { "candy" },
		buriedColors = {
			rgb(255, 90, 140),
			rgb(90, 200, 255),
			rgb(255, 220, 70),
			rgb(140, 230, 120),
			rgb(200, 120, 255),
		},
		glow = rgb(255, 255, 255),
		decor = {},
		leaf = { rgb(255, 120, 180), rgb(190, 140, 255) },
		trunk = rgb(255, 250, 245),
		boulder = rgb(255, 200, 220),
		flowers = {},
		post = rgb(240, 140, 190),
		lamp = rgb(255, 200, 240),
		ambient = rgb(170, 160, 175),
		tint = rgb(255, 236, 246),
		haze = 0.64,
	},
	{
		name = "Frosty Fizz",
		skyTop = rgb(45, 176, 252),
		skyMid = rgb(45, 176, 252),
		skyBottom = rgb(216, 230, 244),
		orb = "none",
		sun = rgb(255, 252, 230),
		stars = false,
		clouds = false,
		critters = true,
		cloud = rgb(255, 255, 255),
		backdrop = "layers",
		layers = "FrostyFizz",
		vector = "Frosty",
		ridges = { rgb(140, 190, 240), rgb(100, 160, 230), rgb(69, 88, 191) },
		ridgeLayers = {},
		ridgeScale = 1,
		accent = rgb(69, 88, 191),
		accentLight = rgb(170, 214, 245),
		grassEdge = rgb(232, 240, 248),
		grass = rgb(220, 230, 242),
		dug = rgb(76, 94, 160),
		dugEdge = rgb(48, 62, 120),
		soil = { layer(140, 200, 247, 1), layer(69, 88, 191, 4), layer(58, 76, 181, 0) },
		rock = { layer(44, 62, 160, 12), layer(70, 110, 210, 5), layer(36, 52, 140, 20), layer(28, 40, 116, 0) },
		buried = { "bubble", "bubble", "bubble", "crystal", "crystal" },
		buriedColors = { rgb(240, 250, 255) },
		glow = rgb(120, 220, 255),
		decor = {},
		leaf = { rgb(20, 90, 170), rgb(236, 246, 255) },
		trunk = rgb(110, 80, 60),
		boulder = rgb(190, 210, 230),
		flowers = {},
		post = rgb(110, 140, 190),
		lamp = rgb(170, 230, 255),
		ambient = rgb(160, 166, 180),
		tint = rgb(236, 246, 255),
		haze = 0.58,
	},
	{
		name = "Dino Dig",
		skyTop = rgb(26, 156, 253),
		skyMid = rgb(72, 185, 252),
		skyBottom = rgb(238, 216, 196),
		orb = "none",
		sun = rgb(255, 240, 170),
		stars = false,
		clouds = false,
		critters = true,
		cloud = rgb(255, 255, 255),
		backdrop = "layers",
		layers = "DinoDig",
		vector = "Dino",
		ridges = { rgb(220, 140, 100), rgb(200, 110, 70), rgb(160, 80, 50) },
		ridgeLayers = {},
		ridgeScale = 1,
		accent = rgb(200, 110, 70),
		accentLight = rgb(236, 196, 146),
		grassEdge = rgb(236, 196, 146),
		grass = rgb(226, 178, 124),
		dug = rgb(160, 94, 62),
		dugEdge = rgb(112, 62, 42),
		soil = { layer(190, 120, 80, 1.6), layer(160, 94, 62, 3), layer(134, 78, 54, 0) },
		rock = { layer(84, 35, 22, 12), layer(118, 49, 26, 4), layer(77, 33, 19, 22), layer(60, 26, 16, 0) },
		buried = { "fossil", "fossil", "fossil", "amber", "stone", "stone" },
		buriedColors = { rgb(214, 150, 90), rgb(190, 120, 70) },
		glow = rgb(255, 170, 40),
		decor = {},
		leaf = { rgb(60, 150, 50), rgb(90, 180, 60) },
		trunk = rgb(120, 80, 50),
		boulder = rgb(170, 100, 60),
		flowers = {},
		post = rgb(130, 90, 56),
		lamp = rgb(255, 190, 90),
		ambient = rgb(156, 150, 150),
		tint = rgb(255, 240, 214),
		haze = 0.64,
	},
	{
		name = "Sunny Meadow",
		skyTop = rgb(65, 203, 253),
		skyMid = rgb(102, 215, 252),
		skyBottom = rgb(212, 234, 238),
		orb = "none",
		sun = rgb(255, 244, 200),
		stars = false,
		clouds = false,
		critters = true,
		cloud = rgb(255, 255, 255),
		backdrop = "layers",
		layers = "SunnyMeadow",
		ridges = { rgb(70, 190, 230), rgb(110, 190, 90), rgb(80, 160, 90) },
		ridgeLayers = {},
		ridgeScale = 1,
		accent = rgb(80, 160, 90),
		accentLight = rgb(140, 210, 80),
		grassEdge = rgb(162, 214, 84),
		grass = rgb(112, 178, 64),
		cap = "MeadowGrassCap",
		vector = "Meadow",
		dirt = "MeadowDirt",
		dug = rgb(152, 96, 64),
		dugEdge = rgb(120, 58, 28),
		soil = { layer(112, 56, 30, 0.6), layer(152, 96, 64, 0) },
		rock = { layer(134, 66, 37, 0) },
		buried = { "stone", "stone", "stone", "stone", "root", "root" },
		buriedColors = { rgb(214, 160, 110), rgb(190, 136, 96) },
		glow = rgb(255, 220, 120),
		decor = {},
		leaf = { rgb(90, 180, 40), rgb(120, 200, 50), rgb(70, 150, 40) },
		trunk = rgb(120, 70, 40),
		boulder = rgb(160, 150, 140),
		flowers = { rgb(255, 230, 90), rgb(255, 255, 255) },
		post = rgb(120, 70, 40),
		lamp = rgb(255, 220, 130),
		ambient = rgb(150, 150, 160),
		tint = rgb(255, 248, 235),
		haze = 0.66,
	},
} :: { Theme }

-- The maps matches are played on, by theme name. Themes left out stay defined but are never picked.
SceneryConfig.Rotation = {
	"Moon Pop",
	"Tropical Tumble",
	"Candy Canyon",
	"Frosty Fizz",
	"Dino Dig",
	"Sunny Meadow",
}

-- For playtesting one map: when set to a theme name, every match uses it. Set to nil before publishing.
SceneryConfig.TestMap = nil :: string?

local rotation: { Theme } = {}
local testMap = SceneryConfig.TestMap
local names = if testMap then { testMap } else SceneryConfig.Rotation
for _, name in names do
	for _, theme in SceneryConfig.Themes do
		if theme.name == name then
			table.insert(rotation, theme)
		end
	end
end
if #rotation == 0 then
	rotation = SceneryConfig.Themes
end

-- A uniform pick over the rotation: every map in it has the same chance. Ground, scenery and effects must all
-- use this.
function SceneryConfig.MapForSeed(seed: number): Theme
	return rotation[math.floor(seed) % #rotation + 1]
end

-- A negative X is measured back from the right edge of the map.
export type Cutout = { Image: string, X: number, Width: number, Aspect: number }
-- Image clouds that drift with the wind and wrap; Width and Height are at the frame plane, scaled with depth.
export type CloudDrift = {
	Images: { { Image: string, Aspect: number } },
	Count: number,
	DepthMin: number,
	DepthMax: number,
	HeightMin: number,
	HeightMax: number,
	WidthMin: number,
	WidthMax: number,
	SpeedMin: number,
	SpeedMax: number,
}
-- Image props scattered on the ground behind the tanks; a crater under one removes it.
export type PropScatter = {
	Images: { { Image: string, Aspect: number, Width: number } },
	Count: number,
	MinGap: number,
	ScaleMin: number,
	ScaleMax: number,
	ZMin: number,
	ZMax: number,
}
export type LayerSet = {
	Sky: string,
	Source: Vector2?,
	-- Moves the whole frame up (+) or down (-) in studs at the frame plane; clouds keep their own heights.
	Offset: number?,
	Layers: { { Image: string, Depth: number, Rect: { number } } },
	Cutouts: { Cutout }?,
	Clouds: CloudDrift?,
	Props: PropScatter?,
}

-- Parallax art for the "layers" backdrop, listed far to near. Rect is each image tile's place in its source
-- frame (Source, default 1920x1080); Depth is studs behind the playfield. Tiles stay at most 1024 pixels on a
-- side because Roblox shrinks bigger uploads, which blurs the art once the camera zooms in on a tank.
SceneryConfig.LayerSets = {
	MoonPop = {
		Sky = "MoonPopSky",
		Source = Vector2.new(3344, 1882),
		Offset = 38,
		Layers = {
			-- Sky art rows are shifted down by Offset so the sky stays framed while the land layers rise.
			{ Image = "MoonPopSkyArtT1", Depth = 1100, Rect = { 0, 179, 836, 1120 } },
			{ Image = "MoonPopSkyArtT2", Depth = 1100, Rect = { 836, 179, 1672, 1120 } },
			{ Image = "MoonPopSkyArtT3", Depth = 1100, Rect = { 1672, 179, 2508, 1120 } },
			{ Image = "MoonPopSkyArtT4", Depth = 1100, Rect = { 2508, 179, 3344, 1120 } },
			{ Image = "MoonPopSkyArtT5", Depth = 1100, Rect = { 0, 1120, 836, 2061 } },
			{ Image = "MoonPopSkyArtT6", Depth = 1100, Rect = { 836, 1120, 1672, 2061 } },
			{ Image = "MoonPopSkyArtT7", Depth = 1100, Rect = { 1672, 1120, 2508, 2061 } },
			{ Image = "MoonPopSkyArtT8", Depth = 1100, Rect = { 2508, 1120, 3344, 2061 } },
			{ Image = "MoonPopHillsT1", Depth = 950, Rect = { 0, 684, 836, 1283 } },
			{ Image = "MoonPopHillsT2", Depth = 950, Rect = { 836, 684, 1672, 1283 } },
			{ Image = "MoonPopHillsT3", Depth = 950, Rect = { 1672, 684, 2508, 1283 } },
			{ Image = "MoonPopHillsT4", Depth = 950, Rect = { 2508, 684, 3344, 1283 } },
			{ Image = "MoonPopHillsT5", Depth = 950, Rect = { 0, 1283, 836, 1882 } },
			{ Image = "MoonPopHillsT6", Depth = 950, Rect = { 836, 1283, 1672, 1882 } },
			{ Image = "MoonPopHillsT7", Depth = 950, Rect = { 1672, 1283, 2508, 1882 } },
			{ Image = "MoonPopHillsT8", Depth = 950, Rect = { 2508, 1283, 3344, 1882 } },
			{ Image = "MoonPopTerrainT1", Depth = 700, Rect = { 0, 924, 836, 1882 } },
			{ Image = "MoonPopTerrainT2", Depth = 700, Rect = { 836, 924, 1672, 1882 } },
			{ Image = "MoonPopTerrainT3", Depth = 700, Rect = { 1672, 924, 2508, 1882 } },
			{ Image = "MoonPopTerrainT4", Depth = 700, Rect = { 2508, 924, 3344, 1882 } },
		},
	},
	TropicalTumble = {
		Sky = "TropicalSky",
		Source = Vector2.new(3344, 1882),
		Offset = 25,
		Layers = {
			{ Image = "TropicalSeaT1", Depth = 950, Rect = { 0, 685, 836, 1283 } },
			{ Image = "TropicalSeaT2", Depth = 950, Rect = { 836, 685, 1672, 1283 } },
			{ Image = "TropicalSeaT3", Depth = 950, Rect = { 1672, 685, 2508, 1283 } },
			{ Image = "TropicalSeaT4", Depth = 950, Rect = { 2508, 685, 3344, 1283 } },
			{ Image = "TropicalSeaT5", Depth = 950, Rect = { 0, 1283, 836, 1882 } },
			{ Image = "TropicalSeaT6", Depth = 950, Rect = { 836, 1283, 1672, 1882 } },
			{ Image = "TropicalSeaT7", Depth = 950, Rect = { 1672, 1283, 2508, 1882 } },
			{ Image = "TropicalSeaT8", Depth = 950, Rect = { 2508, 1283, 3344, 1882 } },
			{ Image = "TropicalDunesT1", Depth = 700, Rect = { 0, 1172, 836, 1882 } },
			{ Image = "TropicalDunesT2", Depth = 700, Rect = { 836, 1172, 1672, 1882 } },
			{ Image = "TropicalDunesT3", Depth = 700, Rect = { 1672, 1172, 2508, 1882 } },
			{ Image = "TropicalDunesT4", Depth = 700, Rect = { 2508, 1172, 3344, 1882 } },
		},
		Cutouts = {
			{ Image = "TropicalPalmsL", X = 12, Width = 20, Aspect = 499 / 840 },
			{ Image = "TropicalPalmsR", X = -12, Width = 20, Aspect = 481 / 674 },
		},
	},
	CandyCanyon = {
		Sky = "CandySky",
		Source = Vector2.new(3344, 1882),
		Offset = 50,
		Layers = {
			{ Image = "CandyMesasT1", Depth = 950, Rect = { 0, 723, 836, 1302 } },
			{ Image = "CandyMesasT2", Depth = 950, Rect = { 836, 723, 1672, 1302 } },
			{ Image = "CandyMesasT3", Depth = 950, Rect = { 1672, 723, 2508, 1302 } },
			{ Image = "CandyMesasT4", Depth = 950, Rect = { 2508, 723, 3344, 1302 } },
			{ Image = "CandyMesasT5", Depth = 950, Rect = { 0, 1302, 836, 1882 } },
			{ Image = "CandyMesasT6", Depth = 950, Rect = { 836, 1302, 1672, 1882 } },
			{ Image = "CandyMesasT7", Depth = 950, Rect = { 1672, 1302, 2508, 1882 } },
			{ Image = "CandyMesasT8", Depth = 950, Rect = { 2508, 1302, 3344, 1882 } },
			{ Image = "CandyCliffsT1", Depth = 700, Rect = { 0, 147, 836, 1014 } },
			{ Image = "CandyCliffsT2", Depth = 700, Rect = { 836, 147, 1672, 1014 } },
			{ Image = "CandyCliffsT3", Depth = 700, Rect = { 1672, 147, 2508, 1014 } },
			{ Image = "CandyCliffsT4", Depth = 700, Rect = { 2508, 147, 3344, 1014 } },
			{ Image = "CandyCliffsT5", Depth = 700, Rect = { 0, 1014, 836, 1882 } },
			{ Image = "CandyCliffsT6", Depth = 700, Rect = { 836, 1014, 1672, 1882 } },
			{ Image = "CandyCliffsT7", Depth = 700, Rect = { 1672, 1014, 2508, 1882 } },
			{ Image = "CandyCliffsT8", Depth = 700, Rect = { 2508, 1014, 3344, 1882 } },
		},
		Cutouts = {
			{ Image = "CandyTreatsL", X = 13, Width = 22, Aspect = 709 / 909 },
			{ Image = "CandyTreatsR", X = -13, Width = 22, Aspect = 656 / 917 },
		},
	},
	FrostyFizz = {
		Sky = "FrostySky",
		Source = Vector2.new(3344, 1882),
		Offset = 20,
		Layers = {
			-- Sky art rows are shifted down by Offset so the sky stays framed while the land layers rise.
			{ Image = "FrostySkyArtT1", Depth = 1100, Rect = { 0, 96, 836, 1037 } },
			{ Image = "FrostySkyArtT2", Depth = 1100, Rect = { 836, 96, 1672, 1037 } },
			{ Image = "FrostySkyArtT3", Depth = 1100, Rect = { 1672, 96, 2508, 1037 } },
			{ Image = "FrostySkyArtT4", Depth = 1100, Rect = { 2508, 96, 3344, 1037 } },
			{ Image = "FrostySkyArtT5", Depth = 1100, Rect = { 0, 1037, 836, 1978 } },
			{ Image = "FrostySkyArtT6", Depth = 1100, Rect = { 836, 1037, 1672, 1978 } },
			{ Image = "FrostySkyArtT7", Depth = 1100, Rect = { 1672, 1037, 2508, 1978 } },
			{ Image = "FrostySkyArtT8", Depth = 1100, Rect = { 2508, 1037, 3344, 1978 } },
			{ Image = "FrostyMountainsT1", Depth = 950, Rect = { 0, 601, 836, 1241 } },
			{ Image = "FrostyMountainsT2", Depth = 950, Rect = { 836, 601, 1672, 1241 } },
			{ Image = "FrostyMountainsT3", Depth = 950, Rect = { 1672, 601, 2508, 1241 } },
			{ Image = "FrostyMountainsT4", Depth = 950, Rect = { 2508, 601, 3344, 1241 } },
			{ Image = "FrostyMountainsT5", Depth = 950, Rect = { 0, 1241, 836, 1882 } },
			{ Image = "FrostyMountainsT6", Depth = 950, Rect = { 836, 1241, 1672, 1882 } },
			{ Image = "FrostyMountainsT7", Depth = 950, Rect = { 1672, 1241, 2508, 1882 } },
			{ Image = "FrostyMountainsT8", Depth = 950, Rect = { 2508, 1241, 3344, 1882 } },
			{ Image = "FrostyPinesT1", Depth = 700, Rect = { 0, 577, 836, 1229 } },
			{ Image = "FrostyPinesT2", Depth = 700, Rect = { 836, 577, 1672, 1229 } },
			{ Image = "FrostyPinesT3", Depth = 700, Rect = { 1672, 577, 2508, 1229 } },
			{ Image = "FrostyPinesT4", Depth = 700, Rect = { 2508, 577, 3344, 1229 } },
			{ Image = "FrostyPinesT5", Depth = 700, Rect = { 0, 1229, 836, 1882 } },
			{ Image = "FrostyPinesT6", Depth = 700, Rect = { 836, 1229, 1672, 1882 } },
			{ Image = "FrostyPinesT7", Depth = 700, Rect = { 1672, 1229, 2508, 1882 } },
			{ Image = "FrostyPinesT8", Depth = 700, Rect = { 2508, 1229, 3344, 1882 } },
		},
		Clouds = {
			Images = {
				{ Image = "FrostyCloud1", Aspect = 1024 / 403 },
				{ Image = "FrostyCloud2", Aspect = 1024 / 447 },
				{ Image = "FrostyCloud3", Aspect = 1024 / 265 },
				{ Image = "FrostyCloud4", Aspect = 576 / 168 },
				{ Image = "FrostyCloud5", Aspect = 544 / 168 },
				{ Image = "FrostyCloud6", Aspect = 504 / 104 },
			},
			Count = 8,
			DepthMin = 450,
			DepthMax = 680,
			HeightMin = 195,
			HeightMax = 245,
			WidthMin = 100,
			WidthMax = 188,
			SpeedMin = 1.5,
			SpeedMax = 4,
		},
	},
	DinoDig = {
		Sky = "DinoSky",
		Source = Vector2.new(3344, 1882),
		Offset = 50,
		Layers = {
			-- Sky art rows are shifted down by Offset so the sky stays framed while the land layers rise.
			{ Image = "DinoSkyArtT1", Depth = 1100, Rect = { 0, 239, 836, 1180 } },
			{ Image = "DinoSkyArtT2", Depth = 1100, Rect = { 836, 239, 1672, 1180 } },
			{ Image = "DinoSkyArtT3", Depth = 1100, Rect = { 1672, 239, 2508, 1180 } },
			{ Image = "DinoSkyArtT4", Depth = 1100, Rect = { 2508, 239, 3344, 1180 } },
			{ Image = "DinoSkyArtT5", Depth = 1100, Rect = { 0, 1180, 836, 2121 } },
			{ Image = "DinoSkyArtT6", Depth = 1100, Rect = { 836, 1180, 1672, 2121 } },
			{ Image = "DinoSkyArtT7", Depth = 1100, Rect = { 1672, 1180, 2508, 2121 } },
			{ Image = "DinoSkyArtT8", Depth = 1100, Rect = { 2508, 1180, 3344, 2121 } },
			{ Image = "DinoCanyonT1", Depth = 950, Rect = { 0, 813, 836, 1347 } },
			{ Image = "DinoCanyonT2", Depth = 950, Rect = { 836, 813, 1672, 1347 } },
			{ Image = "DinoCanyonT3", Depth = 950, Rect = { 1672, 813, 2508, 1347 } },
			{ Image = "DinoCanyonT4", Depth = 950, Rect = { 2508, 813, 3344, 1347 } },
			{ Image = "DinoCanyonT5", Depth = 950, Rect = { 0, 1347, 836, 1882 } },
			{ Image = "DinoCanyonT6", Depth = 950, Rect = { 836, 1347, 1672, 1882 } },
			{ Image = "DinoCanyonT7", Depth = 950, Rect = { 1672, 1347, 2508, 1882 } },
			{ Image = "DinoCanyonT8", Depth = 950, Rect = { 2508, 1347, 3344, 1882 } },
		},
		Cutouts = {
			{ Image = "DinoCactiL", X = 12, Width = 22, Aspect = 523 / 404 },
			{ Image = "DinoCactiR", X = -12, Width = 20, Aspect = 550 / 592 },
		},
		Clouds = {
			Images = {
				{ Image = "DinoCloud1", Aspect = 1024 / 337 },
				{ Image = "DinoCloud2", Aspect = 968 / 336 },
				{ Image = "DinoCloud3", Aspect = 936 / 264 },
				{ Image = "DinoCloud4", Aspect = 928 / 264 },
				{ Image = "DinoCloud5", Aspect = 800 / 192 },
			},
			Count = 8,
			DepthMin = 450,
			DepthMax = 680,
			HeightMin = 195,
			HeightMax = 245,
			WidthMin = 100,
			WidthMax = 188,
			SpeedMin = 1.5,
			SpeedMax = 4,
		},
	},
	SunnyMeadow = {
		Sky = "SunnyMeadowSky",
		Source = Vector2.new(3344, 1882),
		Offset = 38,
		Layers = {
			{ Image = "Meadow2xFarHillsT1", Depth = 950, Rect = { 81, 605, 877, 1023 } },
			{ Image = "Meadow2xFarHillsT2", Depth = 950, Rect = { 877, 605, 1673, 1023 } },
			{ Image = "Meadow2xFarHillsT3", Depth = 950, Rect = { 1673, 605, 2469, 1023 } },
			{ Image = "Meadow2xFarHillsT4", Depth = 950, Rect = { 2469, 605, 3265, 1023 } },
			{ Image = "Meadow2xHillsT1", Depth = 700, Rect = { 0, 789, 836, 1335 } },
			{ Image = "Meadow2xHillsT2", Depth = 700, Rect = { 836, 789, 1672, 1335 } },
			{ Image = "Meadow2xHillsT3", Depth = 700, Rect = { 1672, 789, 2508, 1335 } },
			{ Image = "Meadow2xHillsT4", Depth = 700, Rect = { 2508, 789, 3344, 1335 } },
			{ Image = "Meadow2xHillsT5", Depth = 700, Rect = { 0, 1335, 836, 1882 } },
			{ Image = "Meadow2xHillsT6", Depth = 700, Rect = { 836, 1335, 1672, 1882 } },
			{ Image = "Meadow2xHillsT7", Depth = 700, Rect = { 1672, 1335, 2508, 1882 } },
			{ Image = "Meadow2xHillsT8", Depth = 700, Rect = { 2508, 1335, 3344, 1882 } },
		},
		Cutouts = {
			{ Image = "Meadow2xTreesLeft", X = 13, Width = 26, Aspect = 478 / 416 },
			{ Image = "Meadow2xTreesRight", X = -14, Width = 28, Aspect = 506 / 372 },
		},
		Props = {
			Images = {
				{ Image = "MeadowTreeC", Aspect = 332 / 334, Width = 20 },
				{ Image = "MeadowTreeCM", Aspect = 332 / 334, Width = 20 },
				{ Image = "MeadowTreeB", Aspect = 200 / 168, Width = 12 },
				{ Image = "MeadowTreeBM", Aspect = 200 / 168, Width = 12 },
				{ Image = "MeadowTreeD", Aspect = 214 / 186, Width = 13 },
				{ Image = "MeadowTreeDM", Aspect = 214 / 186, Width = 13 },
			},
			Count = 12,
			MinGap = 24,
			ScaleMin = 0.8,
			ScaleMax = 1.25,
			ZMin = -3.8,
			ZMax = -1.8,
		},
		Clouds = {
			Images = {
				{ Image = "Meadow2xCloud1", Aspect = 1022 / 354 },
				{ Image = "Meadow2xCloud2", Aspect = 1022 / 496 },
				{ Image = "Meadow2xCloud3", Aspect = 1024 / 486 },
				{ Image = "Meadow2xCloud4", Aspect = 1024 / 486 },
			},
			Count = 8,
			DepthMin = 450,
			DepthMax = 680,
			HeightMin = 195,
			HeightMax = 245,
			WidthMin = 125,
			WidthMax = 212,
			SpeedMin = 1.5,
			SpeedMax = 4,
		},
	},
} :: { [string]: LayerSet }

-- Painted grass strips, straightened from the art and made to tile. SurfaceRow is the pixel row where the ground
-- surface sits (tufts stick up above it); Height is the strip's height in studs, which also sets how long one
-- repeat of the texture is along the ground.
-- Beam is the same strip turned on its side, as a Beam draws its texture's rows along its length. Ends are rounded
-- pieces laid where the grass meets dug ground, so it rolls off the rim instead of stopping square.
-- A strip the mesh ground draws along the surface: Images are used chunk by chunk in turn, each one chunk
-- (Ground.Mesh.ChunkStuds) long; SurfaceRow and Rows are pixel rows (ground surface, image height); Height is
-- the strip's height in studs.
export type SurfaceStrip = { Images: { string }, SurfaceRow: number, Rows: number, Height: number }
export type GrassCap = {
	Pixels: Vector2,
	SurfaceRow: number,
	Height: number,
	Beam: string,
	-- Mesh ground art.
	Mesh: SurfaceStrip,
	Ends: { Left: string, Right: string, Pixels: Vector2 }?,
}
SceneryConfig.GrassCaps = {
	MeadowGrassCap = {
		Pixels = Vector2.new(905, 72),
		SurfaceRow = 14,
		-- 60 studs per repeat of the 905 x 72 strip, one mesh chunk.
		Height = 60 * 72 / 905,
		Beam = "MeadowGrassBeam",
		-- Drawn for the mesh ground at 1024 x 176 per 30 studs: crisp at any zoom, tiles seamlessly.
		Mesh = { Images = { "MeadowGrassHD" }, SurfaceRow = 40, Rows = 176, Height = 30 * 176 / 1024 },
		Ends = { Left = "MeadowGrassCapEndL", Right = "MeadowGrassCapEndR", Pixels = Vector2.new(80, 72) },
	},
} :: { [string]: GrassCap }

-- A tiling dirt image laid on the ground's own faces as a Texture pinned to the world: TileStuds wide (it repeats
-- sideways) and tall, with its top row at world height Top. Strata in it stay at fixed heights as craters cut in.
-- Mesh ground uses sharper art: Upper covers Top down to Split and Lower covers Split down to the bottom, both
-- repeating every Period studs.
export type DirtArt = {
	Image: string,
	TileStuds: Vector2,
	Top: number,
	Mesh: { Upper: string, Lower: string, Split: number, Period: number, Crust: SurfaceStrip },
}
SceneryConfig.DirtArts = {
	MeadowDirt = {
		Image = "MeadowDirtTile",
		TileStuds = Vector2.new(120, 140),
		Top = 100,
		Mesh = {
			Upper = "MeadowDirtUpper",
			Lower = "MeadowDirtLower",
			Split = 30,
			Period = 60,
			-- Scorched crust that lines dug ground, drawn at 1024 x 112 per 30 studs like the grass.
			Crust = { Images = { "MeadowCrust" }, SurfaceRow = 18, Rows = 112, Height = 30 * 112 / 1024 },
		},
	},
} :: { [string]: DirtArt }

-- Ground drawn as flat-coloured geometry, so it stays sharp at any zoom. Depths are studs into the ground along
-- its normal (negative is above the surface); strata are fixed-height wavy bands, each Base studs up with waves of
-- { period, amplitude, phase }.
export type VectorGround = {
	Bottom: number,
	Dirt: Color3,
	Strata: { { Color: Color3, Base: number, Waves: { { number } } } },
	Grass: {
		Highlight: Color3,
		Body: Color3,
		Shade: Color3,
		Scallop: Color3,
		Rim: Color3,
		Lift: number,
		HighlightDepth: number,
		BodyDepth: number,
		Depth: number,
		ScallopRadius: NumberRange,
		ScallopSpacing: NumberRange,
		RimWidth: number,
	},
	Tufts: { Light: Color3, Dark: Color3, Spacing: NumberRange, Height: NumberRange, Blades: NumberRange },
	Crust: { Burnt: Color3, Scorched: Color3, BurntDepth: number, Depth: number },
	-- The map's own ground art, straightened along its surface: Depth studs of it hang under the ground as built,
	-- repeating every Period studs, over the plain bottom of the strip. Replaces Dirt and Strata.
	Texture: { Image: string, Depth: number, Period: number }?,
}
SceneryConfig.VectorGrounds = {
	Meadow = {
		Bottom = -60,
		Dirt = Color3.fromRGB(152, 96, 64),
		Strata = {
			{ Color = Color3.fromRGB(130, 80, 54), Base = 26, Waves = { { 60, 2.6, 0.4 }, { 30, 1.2, 2.1 }, { 15, 0.4, 1 } } },
			{ Color = Color3.fromRGB(112, 68, 46), Base = 8, Waves = { { 60, 2, 2.6 }, { 30, 0.9, 0.3 }, { 20, 0.35, 1.7 } } },
		},
		Grass = {
			Highlight = Color3.fromRGB(162, 214, 84),
			Body = Color3.fromRGB(112, 178, 64),
			Shade = Color3.fromRGB(92, 154, 56),
			Scallop = Color3.fromRGB(74, 130, 50),
			Rim = Color3.fromRGB(112, 56, 30),
			Lift = 0.06,
			HighlightDepth = 0.38,
			BodyDepth = 1.3,
			Depth = 1.95,
			ScallopRadius = NumberRange.new(0.45, 0.72),
			ScallopSpacing = NumberRange.new(1.05, 1.4),
			RimWidth = 0.16,
		},
		Tufts = {
			Light = Color3.fromRGB(128, 190, 72),
			Dark = Color3.fromRGB(90, 150, 54),
			Spacing = NumberRange.new(1.8, 3.6),
			Height = NumberRange.new(0.5, 0.95),
			Blades = NumberRange.new(3, 5),
		},
		Crust = {
			Burnt = Color3.fromRGB(70, 40, 26),
			Scorched = Color3.fromRGB(120, 64, 34),
			BurntDepth = 0.4,
			Depth = 1.05,
		},
	},
	MoonPop = {
		Bottom = -60,
		Dirt = Color3.fromRGB(72, 86, 156),
		Strata = {
			{ Color = Color3.fromRGB(60, 70, 136), Base = 26, Waves = { { 60, 2.6, 0.4 }, { 30, 1.2, 2.1 }, { 15, 0.4, 1 } } },
			{ Color = Color3.fromRGB(50, 56, 114), Base = 8, Waves = { { 60, 2, 2.6 }, { 30, 0.9, 0.3 }, { 20, 0.35, 1.7 } } },
		},
		Grass = {
			Highlight = Color3.fromRGB(214, 222, 250),
			Body = Color3.fromRGB(168, 182, 236),
			Shade = Color3.fromRGB(132, 146, 212),
			Scallop = Color3.fromRGB(132, 146, 212),
			Rim = Color3.fromRGB(96, 108, 180),
			Lift = 0.06,
			HighlightDepth = 0.5,
			BodyDepth = 1.8,
			Depth = 2.6,
			ScallopRadius = NumberRange.new(0.3, 0.4),
			ScallopSpacing = NumberRange.new(1.2, 1.5),
			RimWidth = 0.1,
		},
		Tufts = {
			Light = Color3.fromRGB(190, 200, 244),
			Dark = Color3.fromRGB(132, 146, 212),
			Spacing = NumberRange.new(6, 10),
			Height = NumberRange.new(0.5, 0.95),
			Blades = NumberRange.new(0, 0),
		},
		Crust = {
			Burnt = Color3.fromRGB(44, 62, 130),
			Scorched = Color3.fromRGB(70, 96, 170),
			BurntDepth = 0.3,
			Depth = 0.9,
		},
	},
	Tropical = {
		Bottom = -60,
		Dirt = Color3.fromRGB(220, 180, 124),
		Strata = {
			{ Color = Color3.fromRGB(204, 160, 104), Base = 26, Waves = { { 60, 2.6, 0.4 }, { 30, 1.2, 2.1 }, { 15, 0.4, 1 } } },
			{ Color = Color3.fromRGB(184, 140, 90), Base = 8, Waves = { { 60, 2, 2.6 }, { 30, 0.9, 0.3 }, { 20, 0.35, 1.7 } } },
		},
		Grass = {
			Highlight = Color3.fromRGB(156, 208, 96),
			Body = Color3.fromRGB(72, 156, 74),
			Shade = Color3.fromRGB(52, 130, 62),
			Scallop = Color3.fromRGB(52, 130, 62),
			Rim = Color3.fromRGB(52, 130, 62),
			Lift = 0.06,
			HighlightDepth = 0.55,
			BodyDepth = 1.8,
			Depth = 2.4,
			ScallopRadius = NumberRange.new(0.3, 0.4),
			ScallopSpacing = NumberRange.new(1.2, 1.5),
			RimWidth = 0.1,
		},
		Tufts = {
			Light = Color3.fromRGB(118, 184, 88),
			Dark = Color3.fromRGB(60, 140, 66),
			Spacing = NumberRange.new(1.8, 3.6),
			Height = NumberRange.new(0.5, 0.95),
			Blades = NumberRange.new(3, 5),
		},
		Crust = {
			Burnt = Color3.fromRGB(118, 84, 56),
			Scorched = Color3.fromRGB(176, 136, 92),
			BurntDepth = 0.3,
			Depth = 0.9,
		},
	},
	Candy = {
		Bottom = -60,
		Dirt = Color3.fromRGB(128, 76, 62),
		Strata = {
			{ Color = Color3.fromRGB(112, 64, 52), Base = 26, Waves = { { 60, 2.6, 0.4 }, { 30, 1.2, 2.1 }, { 15, 0.4, 1 } } },
			{ Color = Color3.fromRGB(94, 52, 44), Base = 8, Waves = { { 60, 2, 2.6 }, { 30, 0.9, 0.3 }, { 20, 0.35, 1.7 } } },
		},
		Grass = {
			Highlight = Color3.fromRGB(104, 44, 70),
			Body = Color3.fromRGB(242, 168, 194),
			Shade = Color3.fromRGB(222, 128, 164),
			Scallop = Color3.fromRGB(222, 128, 164),
			Rim = Color3.fromRGB(104, 44, 70),
			Lift = 0.25,
			HighlightDepth = 0.35,
			BodyDepth = 4.4,
			Depth = 6,
			ScallopRadius = NumberRange.new(1.2, 2.2),
			ScallopSpacing = NumberRange.new(2.6, 4.4),
			RimWidth = 0.2,
		},
		Tufts = {
			Light = Color3.fromRGB(238, 170, 196),
			Dark = Color3.fromRGB(214, 112, 152),
			Spacing = NumberRange.new(5, 9),
			Height = NumberRange.new(0.5, 0.95),
			Blades = NumberRange.new(0, 0),
		},
		Crust = {
			Burnt = Color3.fromRGB(70, 36, 34),
			Scorched = Color3.fromRGB(104, 58, 46),
			BurntDepth = 0.3,
			Depth = 0.9,
		},
	},
	Frosty = {
		Bottom = -60,
		Texture = { Image = "FrostyGround", Depth = 30, Period = 80 },
		Dirt = Color3.fromRGB(100, 124, 186),
		Strata = {
			{ Color = Color3.fromRGB(88, 110, 172), Base = 26, Waves = { { 60, 2.6, 0.4 }, { 30, 1.2, 2.1 }, { 15, 0.4, 1 } } },
			{ Color = Color3.fromRGB(76, 94, 156), Base = 8, Waves = { { 60, 2, 2.6 }, { 30, 0.9, 0.3 }, { 20, 0.35, 1.7 } } },
		},
		Grass = {
			Highlight = Color3.fromRGB(20, 56, 104),
			Body = Color3.fromRGB(228, 236, 246),
			Shade = Color3.fromRGB(196, 214, 234),
			Scallop = Color3.fromRGB(214, 228, 244),
			Rim = Color3.fromRGB(196, 214, 234),
			Lift = 0.25,
			HighlightDepth = 0.2,
			BodyDepth = 2.2,
			Depth = 3.2,
			ScallopRadius = NumberRange.new(0.5, 0.9),
			ScallopSpacing = NumberRange.new(1.2, 2.0),
			RimWidth = 0.15,
		},
		Tufts = {
			Light = Color3.fromRGB(232, 240, 248),
			Dark = Color3.fromRGB(190, 210, 232),
			Spacing = NumberRange.new(5, 9),
			Height = NumberRange.new(0.5, 0.95),
			Blades = NumberRange.new(0, 0),
		},
		Crust = {
			Burnt = Color3.fromRGB(20, 56, 104),
			Scorched = Color3.fromRGB(70, 100, 200),
			BurntDepth = 0.3,
			Depth = 0.9,
		},
	},
	Dino = {
		Bottom = -60,
		Dirt = Color3.fromRGB(186, 110, 70),
		Strata = {
			{ Color = Color3.fromRGB(160, 94, 62), Base = 26, Waves = { { 60, 2.6, 0.4 }, { 30, 1.2, 2.1 }, { 15, 0.4, 1 } } },
			{ Color = Color3.fromRGB(134, 78, 54), Base = 8, Waves = { { 60, 2, 2.6 }, { 30, 0.9, 0.3 }, { 20, 0.35, 1.7 } } },
		},
		Grass = {
			Highlight = Color3.fromRGB(88, 50, 32),
			Body = Color3.fromRGB(226, 178, 124),
			Shade = Color3.fromRGB(200, 146, 96),
			Scallop = Color3.fromRGB(200, 146, 96),
			Rim = Color3.fromRGB(200, 146, 96),
			Lift = 0.25,
			HighlightDepth = 0.2,
			BodyDepth = 2.0,
			Depth = 3.0,
			ScallopRadius = NumberRange.new(0.3, 0.4),
			ScallopSpacing = NumberRange.new(1.2, 1.5),
			RimWidth = 0.1,
		},
		Tufts = {
			Light = Color3.fromRGB(210, 164, 112),
			Dark = Color3.fromRGB(178, 130, 86),
			Spacing = NumberRange.new(5, 9),
			Height = NumberRange.new(0.5, 0.95),
			Blades = NumberRange.new(0, 0),
		},
		Crust = {
			Burnt = Color3.fromRGB(88, 50, 32),
			Scorched = Color3.fromRGB(136, 82, 56),
			BurntDepth = 0.3,
			Depth = 0.9,
		},
	},
} :: { [string]: VectorGround }

-- Counts are the full-detail values; touch screens and low graphics scale them by Quality.
SceneryConfig.Quality = {
	LowQualityLevel = 4,
	LowCountScale = 0.5,
	TouchCountScale = 0.6,
	CullMargin = 1.25,
}

SceneryConfig.Scenery = {
	AnimateRate = 20,
	Overhang = 260,
	Sky = {
		-- Behind the deepest LayerSets layer; it follows the camera, so its size only has to fill the view.
		Depth = 1200,
		Size = Vector3.new(2048, 1500, 2),
		GlowBlend = 0.35,
	},
	Sun = {
		Depth = 150,
		Size = 46,
		Height = 150,
		GlowScales = { 1.35, 1.8, 2.6, 4 },
		LowGlowCount = 2,
		RayCount = 10,
		RayLength = 1.9,
		RayWidth = 4,
		RaySpin = 0.05,
		RayTransparency = 0.8,
	},
	Stars = {
		Count = 30,
		TwinkleSpeed = 2.2,
	},
	Ridges = {
		Depths = { 130, 95, 60 },
		ColumnWidths = { 34, 26, 18 },
		PeakHeights = { 150, 105, 62 },
		MergeTolerance = { 2.5, 2, 1.5 },
		LowMergeScale = 2,
		Floor = 40,
		Bottom = -44,
		Thickness = 12,
		Haze = { 0.45, 0.25, 0.08 },
		Shade = 0.12,
	},
	Clouds = {
		Count = 9,
		DriftMin = 1.5,
		DriftMax = 4.5,
		WindInfluence = 0.5,
		HeightMin = 105,
		HeightMax = 215,
		DepthMin = 45,
		DepthMax = 115,
		Transparency = 0,
		WrapSpan = 560,
	},
	Birds = {
		Count = 5,
		SpeedMin = 6,
		SpeedMax = 11,
		HeightMin = 60,
		HeightMax = 135,
		DepthMin = 20,
		DepthMax = 50,
		FlapSpeed = 9,
		WingLength = 2.2,
	},
	Balloons = {
		Count = 1,
		Colors = { Color3.fromRGB(236, 84, 84), Color3.fromRGB(250, 196, 64), Color3.fromRGB(96, 170, 236) },
		Drift = 1.2,
		HeightMin = 90,
		HeightMax = 130,
		Depth = 80,
	},
	Edges = {
		PostWidth = 3,
		PostExtraHeight = 25,
		WallTransparency = 0.88,
	},
	Decor = {
		BackCount = 18,
		BackMinGap = 9,
		BackZMin = -4,
		BackZMax = -1.5,
		BackScaleMin = 0.7,
		BackScaleMax = 1.3,
		FrontCount = 40,
		FrontZ = 5.8,
		FrontMaxHeight = 1.7,
		FlowerChance = 0.3,
		Sink = 0.4,
		DropTolerance = 0.75,
		EdgeMargin = 6,
	},
	-- Assets/Animals models standing behind the tanks, flung off the map by nearby blasts.
	Animals = {
		Count = 6,
		CowShare = 0.7,
		SeedSalt = 7919,
		Scale = 2.2,
		-- Cows are the map's mascots: drawn bigger than the rest so they read from the battle camera.
		KindScale = { Cow = 1.8 } :: { [string]: number },
		ScaleJitterMin = 0.9,
		ScaleJitterMax = 1.1,
		MinGap = 36,
		TankClearance = 20,
		EdgeMargin = 8,
		-- The ground is drawn as a sheet at z 4.7; the further behind it an animal stands, the more the high camera
		-- shows it floating above the ground line, so they stand just behind it.
		ZMin = 2.6,
		ZMax = 3.2,
		Sink = 0.15,
		MaxTilt = 0.35,
		FlingReachScale = 1.4,
		FlingReachPad = 4,
		-- How hard a tank driving into an animal tosses it (0 to 1, as a blast's closeness).
		BumpStrength = 0.35,
		FlingSpeedMin = 25,
		FlingSpeedMax = 55,
		FlingLiftMin = 45,
		FlingLiftMax = 85,
		FlingTowardCamera = 12,
		Spin = 9,
		Gravity = 60,
		Bounces = 1,
		BounceKeep = 0.45,
		FlightLife = 4,
		-- SFXController sound each animal cries when flung (Assets/Animals model name); one per kind per blast.
		Voices = {
			Cow = "Cow_Moo",
			Chicken = "Animal_Cluck",
			Turkey = "Animal_Gobble",
			Parrot = "Animal_Chirp",
			Toucan = "Animal_Chirp",
			Flamingo = "Animal_Chirp",
			Cheetah = "Animal_Growl",
			Panda = "Animal_Growl",
		} :: { [string]: string },
		DefaultVoice = "Animal_Squeak",
		MaxVoices = 2,
	},
	Ground = {
		-- Ground dug out to the bottom of the map is drawn as a hole of this colour (the void a tank falls into).
		VoidColor = Color3.fromRGB(14, 10, 24),
		EdgeBand = 0.8,
		GrassBand = 2.2,
		-- Columns per drawn span. Columns are 0.5 studs, so the ground is drawn every 1.5 studs while the
		-- simulation keeps the full detail; about 2,600 ground parts.
		SurfaceStride = 3,
		SoilStride = 3,
		-- Scalloped edge under the grass for themes with a `fringe` colour.
		-- Vector mesh ground (Arena/GroundMesh) for themes with `vector`, when the engine allows editable meshes.
		Mesh = {
			Enabled = true,
			-- Grass thins out and the crater crust thins in over this many studs past dug ground.
			Spill = 2.5,
			-- Ground must drop at least this far in one blast to lose its grass; a crater's softened rim only
			-- sinks a little and keeps it.
			DigDepth = 0.4,
		},
		FringeSpacing = 1.1,
		FringeSize = 2.1,
		-- Drawn points per terrain column: the surface is a smooth curve through the column heights.
		Smoothing = 1,
		DugEdgeLighten = 0.15,
		DugGrassLighten = 0.06,
		-- Rock that is not standing on the floor (cave roofs, overhangs, floating islands; Arena/GroundRock) is
		-- drawn as flat-coloured mesh in chunks of ChunkColumns, in the ground's own dirt colour with a dark Outline,
		-- a grass strip GrassDepth deep along the skyline and a shaded band ShadeDepth deep along its undersides.
		-- Caves with no opening to the sky get a back wall of the dirt darkened by CaveDarken, at CaveZ: behind the
		-- tanks, so one inside a cave still shows.
		Rock = {
			ChunkColumns = 120,
			Z = 4.78,
			CaveZ = -6,
			CaveDarken = 0.55,
			Outline = 0.35,
			OutlineDarken = 0.6,
			GrassDepth = 1.8,
			ShadeDepth = 2.4,
			ShadeDarken = 0.3,
		},
	},
	Underground = {
		Count = 36,
		TopGap = 4,
		Bottom = 132,
		RootDepth = 24,
		MinGap = 11,
		ScaleMin = 0.8,
		ScaleMax = 1.5,
		Z = 4.95,
		GlowSpeed = 1.8,
	},
	Planet = {
		Depth = 148,
		Diameter = 170,
		Height = 175,
		MoonDiameter = 26,
	},
	Ocean = {
		Depth = 118,
		Horizon = 62,
		Glints = 8,
		Islands = 2,
		BoatSpeed = 2,
	},
	-- The "sprites" backdrop: uploaded flat art (ImagesConfig.Backdrops) instead of part-built scenery.
	Sprites = {
		Sea = {
			Tiles = {
				{ Image = "SeaT1", Rect = { 0, 0, 960, 720 } },
				{ Image = "SeaT2", Rect = { 960, 0, 1920, 720 } },
			},
			Source = Vector2.new(1920, 720),
			Depth = 118,
			Width = 775,
			-- Fraction of the image, from its top, where the sea meets the sky; it lands on Horizon.
			HorizonAt = 417 / 720,
			Horizon = 62,
			Bottom = -160,
		},
		Cutouts = {
			{ Image = "PalmsLeft", X = 12, Width = 20, Aspect = 205 / 349 },
			{ Image = "PalmsRight", X = -12, Width = 19, Aspect = 199 / 281 },
		} :: { Cutout },
		CutoutZ = -4.5,
		CutoutSink = 1,
	},
	-- How a LayerSets frame is laid out. A layer Depth studs back is scaled about PivotY by
	-- (EyeDistance + Depth) / EyeDistance, so at the widest zoom every layer lines up as the source frame.
	-- EyeDistance is the camera's distance at the widest zoom, so these grow with the map's width.
	Layered = {
		FrameWidth = 700,
		FrameAspect = 16 / 9,
		FrameBottom = -75,
		PivotY = 75,
		EyeDistance = 958,
		-- The art is softened so it reads as background: each tile is redrawn Taps times around itself, Pixels
		-- (on its 1024-wide card) away for the deepest layer and proportionally less for nearer ones. More than
		-- 4 taps on a 20-tile map overflows Roblox's SurfaceGui budget and whole tiles stop drawing.
		Soften = {
			Pixels = 10,
			Taps = 4,
		},
		-- A sky-coloured veil Depth studs back washes out everything behind it, like distant air.
		Haze = {
			Depth = 400,
			Transparency = 0.7,
		},
	},
	Islands = {
		Count = 5,
		HeightMin = 95,
		HeightMax = 175,
		DepthMin = 100,
		DepthMax = 142,
		ScaleMin = 0.8,
		ScaleMax = 1.5,
		Bob = 2.5,
		BobSpeed = 0.5,
	},
	Title = {
		Y = 70,
		HoldSeconds = 2.6,
		FadeSeconds = 0.5,
		TextSize = 30,
	},
	Lighting = {
		-- Image-backdrop maps: an even, nearly unshaded light and no colour grade, so 3D parts show the
		-- colours picked from the art and the art itself is not tinted.
		Art = {
			-- The skybox lights nothing (SceneryLighting), so the flat ambient carries the light the sky used to add.
			Ambient = Color3.fromRGB(220, 220, 220),
			Brightness = 0.9,
			Saturation = -0.1,
			Contrast = 0.04,
			GradeBrightness = -0.03,
			-- Big areas (sky, backdrop, ground) stay calmer than the tanks, shots and UI, which keep full colour.
			-- Painted art cannot be desaturated by tinting, so each map's grade sets how far its art is pulled back.
			Grades = {
				["Moon Pop"] = { Saturation = -0.05, Brightness = -0.02, Tint = Color3.fromRGB(242, 238, 255) },
				["Tropical Tumble"] = { Saturation = -0.14, Brightness = -0.03, Tint = Color3.fromRGB(255, 251, 244) },
				["Candy Canyon"] = { Saturation = -0.12, Brightness = -0.02, Tint = Color3.fromRGB(255, 248, 250) },
				["Frosty Fizz"] = { Saturation = -0.2, Brightness = -0.05, Tint = Color3.fromRGB(246, 250, 255) },
				["Dino Dig"] = { Saturation = -0.16, Brightness = -0.02, Tint = Color3.fromRGB(255, 247, 238) },
				["Sunny Meadow"] = { Saturation = -0.1, Brightness = -0.02, Tint = Color3.fromRGB(255, 252, 245) },
			} :: { [string]: { Saturation: number, Brightness: number, Tint: Color3 } },
		},
		ClockTime = 14,
		Brightness = 2,
		Saturation = 0.15,
		Contrast = 0.08,
		TintBlend = 0.88,
		-- Kept faint: Neon effects already glow on their own, and strong bloom made bubbles, the aim guide and shots
		-- look washed out and shiny.
		BloomIntensity = 0.12,
		BloomSize = 24,
		BloomThreshold = 1.6,
	},
}

SceneryConfig.Fx = {
	Weapons = {
		PopShot = {
			color = Color3.fromRGB(255, 154, 54),
			size = 1.3,
			trailWidth = 1.1,
			smoke = Color3.fromRGB(120, 112, 104),
		},
		TripleScoop = {
			color = Color3.fromRGB(255, 196, 220),
			size = 1.1,
			trailWidth = 0.9,
			smoke = Color3.fromRGB(200, 170, 180),
		},
		TickTock = {
			color = Color3.fromRGB(255, 214, 90),
			size = 1.5,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(120, 110, 90),
		},
		KittyLitter = {
			color = Color3.fromRGB(196, 168, 245),
			size = 1.3,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(200, 186, 170),
		},
		DonutDash = {
			color = Color3.fromRGB(240, 140, 190),
			size = 1.6,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(190, 150, 120),
		},
		DragonSneeze = {
			color = Color3.fromRGB(255, 140, 40),
			size = 1.8,
			trailWidth = 1.2,
			smoke = Color3.fromRGB(90, 84, 80),
		},
		BubbleTrouble = {
			color = Color3.fromRGB(90, 225, 255),
			size = 1.6,
			trailWidth = 0.8,
			smoke = Color3.fromRGB(210, 235, 250),
		},
		YoYo = {
			color = Color3.fromRGB(64, 224, 208),
			size = 1.3,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(150, 110, 110),
		},
		PopcornParty = {
			color = Color3.fromRGB(255, 244, 200),
			size = 1.0,
			trailWidth = 0.8,
			smoke = Color3.fromRGB(230, 220, 190),
		},
		SproutScout = {
			color = Color3.fromRGB(112, 200, 80),
			size = 1.6,
			trailWidth = 1.2,
			smoke = Color3.fromRGB(140, 116, 80),
		},
		BloomBoom = {
			color = Color3.fromRGB(255, 120, 200),
			size = 1.6,
			trailWidth = 1.2,
			smoke = Color3.fromRGB(170, 120, 150),
		},
		KnockKnock = {
			color = Color3.fromRGB(255, 150, 50),
			size = 1.6,
			trailWidth = 1.3,
			smoke = Color3.fromRGB(120, 100, 80),
		},
		PorcuPop = {
			color = Color3.fromRGB(170, 110, 230),
			size = 1.6,
			trailWidth = 1.2,
			smoke = Color3.fromRGB(150, 130, 170),
		},
		ZippyZipper = {
			color = Color3.fromRGB(255, 210, 60),
			size = 1.3,
			trailWidth = 1.1,
			smoke = Color3.fromRGB(110, 150, 170),
		},
		PencilPop = {
			color = Color3.fromRGB(255, 220, 60),
			size = 0.9,
			trailWidth = 0.7,
			smoke = Color3.fromRGB(90, 90, 98),
		},
		GooBoo = {
			color = Color3.fromRGB(140, 255, 120),
			size = 1.6,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(110, 160, 100),
		},
		DirtShark = {
			color = Color3.fromRGB(60, 190, 180),
			size = 1.6,
			trailWidth = 1.2,
			smoke = Color3.fromRGB(122, 96, 72),
		},
		BubblegumBoom = {
			color = Color3.fromRGB(255, 130, 200),
			size = 1.7,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(230, 170, 210),
		},
		DuckDrop = {
			color = Color3.fromRGB(255, 222, 40),
			size = 1.6,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(250, 240, 190),
		},
		SpringChicken = {
			color = Color3.fromRGB(255, 160, 60),
			size = 1.6,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(220, 200, 170),
		},
		CookieCrumble = {
			color = Color3.fromRGB(200, 140, 80),
			size = 1.4,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(140, 110, 80),
		},
		UnicornDart = {
			color = Color3.fromRGB(230, 160, 255),
			size = 1.1,
			trailWidth = 1.4,
			smoke = Color3.fromRGB(210, 190, 240),
		},
		PuppyPatrol = {
			color = Color3.fromRGB(255, 146, 56),
			size = 1.4,
			trailWidth = 1.1,
			smoke = Color3.fromRGB(255, 232, 196),
		},
		WheelieTrio = {
			color = Color3.fromRGB(70, 130, 255),
			size = 1.4,
			trailWidth = 1.0,
			smoke = Color3.fromRGB(90, 90, 96),
		},
		StompStack = {
			color = Color3.fromRGB(160, 90, 230),
			size = 1.8,
			trailWidth = 1.4,
			smoke = Color3.fromRGB(110, 90, 70),
		},
		CrayonRain = {
			color = Color3.fromRGB(90, 160, 255),
			size = 1.3,
			trailWidth = 1.1,
			smoke = Color3.fromRGB(150, 170, 210),
		},
		ZapBug = {
			color = Color3.fromRGB(110, 220, 255),
			size = 1.3,
			trailWidth = 1.1,
			smoke = Color3.fromRGB(150, 170, 190),
		},
		PiggyPlunge = {
			color = Color3.fromRGB(255, 160, 170),
			size = 1.7,
			trailWidth = 1.3,
			smoke = Color3.fromRGB(150, 110, 110),
		},
		SpaceSnacks = {
			color = Color3.fromRGB(170, 120, 255),
			size = 1.6,
			trailWidth = 1.3,
			smoke = Color3.fromRGB(90, 80, 120),
		},
		SpookySurprise = {
			color = Color3.fromRGB(200, 170, 255),
			size = 2.0,
			trailWidth = 1.6,
			smoke = Color3.fromRGB(150, 130, 190),
		},
		Variety = {
			color = Color3.fromRGB(255, 255, 255),
			size = 1.8,
			trailWidth = 0.9,
			smoke = Color3.fromRGB(220, 220, 230),
		},
		SteelStampede = {
			color = Color3.fromRGB(176, 200, 232),
			size = 2.2,
			trailWidth = 1.3,
			smoke = Color3.fromRGB(78, 84, 96),
		},
		WarthogRun = {
			color = Color3.fromRGB(255, 168, 60),
			size = 1.6,
			trailWidth = 1.4,
			smoke = Color3.fromRGB(96, 98, 76),
		},
		BunkerBuster = {
			color = Color3.fromRGB(255, 220, 150),
			size = 2.6,
			trailWidth = 1.6,
			smoke = Color3.fromRGB(92, 84, 76),
		},
		Doomsday = {
			color = Color3.fromRGB(255, 52, 40),
			size = 3.0,
			trailWidth = 2.0,
			smoke = Color3.fromRGB(38, 32, 36),
		},
		Skybreaker = {
			color = Color3.fromRGB(130, 160, 255),
			size = 1.8,
			trailWidth = 1.6,
			smoke = Color3.fromRGB(70, 78, 130),
		},
	},
	DefaultWeapon = "PopShot",
	Special = {
		GooSplat = 3.4,
		GooDrops = 10,
		PierceFlash = 6,
		PierceSparkles = 10,
		PierceColors = {
			Color3.fromRGB(255, 120, 200),
			Color3.fromRGB(255, 220, 120),
			Color3.fromRGB(140, 240, 255),
			Color3.fromRGB(200, 150, 255),
		},
		PullStreaks = 10,
		PullStreakLength = 6,
		PullStreakWidth = 0.4,
		GrowPuff = 10,
		GrowLeaves = 8,
		GrowColor = Color3.fromRGB(120, 210, 90),
		SpookSize = 3.5,
		SpookSeconds = 0.6,
	},
	Flame = {
		Seconds = 0.75,
		GushSeconds = 0.14,
		Licks = 36,
		LickSeconds = 0.4,
		LickStart = 1.2,
		LickGrow = 0.32,
		CoreWidth = 1.2,
		JetWidth = 2.6,
		Embers = 16,
		Smoke = 8,
		LightRange = 28,
		LightBrightness = 5,
		InhaleSize = 3,
		InhaleWisps = 6,
		-- The authored ImpactFx/DragonSneeze effect shoots toward -X, and below this reach it is not drawn.
		AuthoredFacing = 180,
		AuthoredMinReach = 8,
		Hot = { Color3.fromRGB(255, 196, 80), Color3.fromRGB(255, 140, 40) },
		-- Dragon Sneeze breathes fire: orange tongues cooling to red, under grey smoke.
		Mid = { Color3.fromRGB(255, 150, 50), Color3.fromRGB(255, 110, 30) },
		Cool = { Color3.fromRGB(220, 60, 30), Color3.fromRGB(150, 40, 30) },
		SmokeDark = Color3.fromRGB(90, 84, 80),
		SmokeLight = Color3.fromRGB(170, 162, 156),
	},
	Limits = {
		BitBudget = 110,
		BurstEmitters = 24,
		PooledParts = 80,
	},
	Shell = {
		-- Every shell, weapon model and flight kit is drawn this many times its style size, so shots read on the
		-- whole-map camera.
		SizeScale = 1.7,
		Stretch = 1.9,
		GlowRange = 10,
		GlowBrightness = 1.2,
		PulseSpeed = 22,
		PulseAmount = 0.18,
		TrailLifetime = 0.7,
		TrailRate = 45,
		-- A shell leaves the drawn barrel's tip and eases onto its planned path over this much shot time.
		MuzzleBlendSeconds = 0.2,
	},
	Whistle = {
		Seconds = 1.1,
		Chance = 0.6,
		Words = { "wheee~", "fwoooo", "incoming!", "eeeeEEE", "look out!", "brrrr" },
		TextMin = 9,
		TextMax = 15,
	},
	Muzzle = {
		FlashSize = 4.5,
		FlashSeconds = 0.14,
		Sparks = 7,
		Smoke = 9,
		PuffRingSeconds = 0.35,
		Kick = 0.9,
		RecoilDust = 8,
	},
	Ghost = {
		MaxDashes = 36,
		MinStride = 2,
		Thickness = 0.35,
		Seconds = 18,
		StartTransparency = 0.35,
		-- The X where the shot came down, in studs corner to corner. It stands in front of the ground (the trail runs
		-- through its middle, where the ground hid half of a thin X), lifted so it sits on the spot, bold and nearly
		-- solid: players never noticed the thin one.
		MarkSize = 8,
		MarkThickness = 1.3,
		MarkLift = 2.5,
		MarkTransparency = 0,
		-- A dark X this much fatter sits just behind it, so it reads on any ground or sky.
		MarkOutline = 0.6,
		MarkOutlineColor = Color3.fromRGB(21, 23, 28),
	},
	Camera = {
		-- The match camera's lens, which every backdrop depth is authored for, and how tall its widest view is (more on a
		-- wider map). A wide lens was tried (60, camera within 480 studs) but showed the playfield's few-stud layer
		-- offsets and the ground's thickness as seams and side walls; the arena is drawn shrunk instead (ViewScale).
		Fov = 20,
		MaxViewHeight = 400,
		ShakePerRadius = 0.5,
		ShakeSeconds = 0.6,
		ShakeMax = 10,
		ShakeFrequency = 28,
		-- Studs from the camera to the battlefield at which the shake amplitudes above apply as written.
		ShakeDistance = 240,
		-- Degrees of roll per stud of shake.
		ShakeRoll = 0.45,
		-- Every shake also lunges the camera toward the battlefield this many studs per stud of shake.
		ShakePunch = 1,
		ShakeBigBonus = 1.5,
		PunchStuds = 12,
		PunchSeconds = 0.35,
		ScreenFlashTransparency = 0.55,
		ScreenFlashSeconds = 0.3,
		HitstopSeconds = 0.08,
		KillHitstopSeconds = 0.16,
		SlowMoScale = 0.3,
		SlowMoSeconds = 0.4,
		-- The match camera glides like a critically damped spring: it settles on its goal in about FollowSeconds,
		-- pans at most FollowMaxSpeed view widths a second and zooms by at most ZoomMaxRate times a second.
		FollowSeconds = 0.18,
		FollowMaxSpeed = 3,
		ZoomSeconds = 0.1,
		ZoomMaxRate = 6,
		-- A weapon's own camera move (FxCamera.Frame), and any jump of the goal by more than JumpShare of the view
		-- (the next bomb of a volley, the hand-off to the next tank), glide with these instead, easing back over
		-- CinematicSettleSeconds.
		CinematicFollowSeconds = 0.5,
		CinematicMaxSpeed = 0.9,
		CinematicZoomSeconds = 0.6,
		CinematicZoomMaxRate = 2,
		CinematicSettleSeconds = 1.2,
		JumpShare = 0.25,
	},
	Blast = {
		-- Explosions and impact effects are drawn this many times the blast's real radius; damage and craters keep it.
		VisualScale = 1.25,
		FlashScale = 2.4,
		FlashSeconds = 0.1,
		LightRangePerRadius = 3.5,
		LightBrightness = 6,
		LightSeconds = 0.45,
		FireballSeconds = 0.45,
		FireballPuffs = 4,
		FireballHot = Color3.fromRGB(255, 226, 120),
		RingSeconds = 0.55,
		RingStroke = 5,
		EmberCount = 9,
		EmberColor = Color3.fromRGB(255, 176, 70),
		SmokePuffs = 16,
		SmokeLife = 4.5,
		DustPuff = 14,
		DustSkirt = 10,
		-- Spooky Surprise's centre is its safe spot, so it only puffs this share of the ring radius there.
		RingPop = 0.2,
		-- A weapon with its own impact art keeps the generic explosion this small, as an accent under its look.
		OwnFxAccent = 0.4,
	},
	Debris = {
		PerRadius = 1.2,
		Max = 30,
		SpeedMin = 18,
		SpeedMax = 46,
		Gravity = 90,
		Colors = { Color3.fromRGB(110, 84, 60), Color3.fromRGB(84, 62, 44), Color3.fromRGB(96, 122, 72) },
		GrassShare = 0.3,
		Life = 1.7,
		SizeMin = 0.5,
		SizeMax = 1.6,
	},
	Scorch = {
		Color = Color3.fromRGB(28, 22, 20),
		Thickness = 0.9,
		Transparency = 0.2,
		HoldSeconds = 25,
		FadeSeconds = 5,
	},
	Tunnel = {
		-- Just in front of the ground's face: the arena's sheets end near 4.8, the range strip's scallops near 5.15.
		Z = 5.3,
		-- A cartoon outline, the packed dirt around the hole (lighter than the ground's face) with pebbles in it, the hole,
		-- the shadow under its roof and its lit floor; together they read as a tube dug through the dirt.
		OutlineColor = Color3.fromRGB(46, 28, 19),
		OutlineWidth = 0.18,
		RimColor = Color3.fromRGB(172, 116, 74),
		RimWidth = 0.45,
		Color = Color3.fromRGB(62, 40, 29),
		ShadowColor = Color3.fromRGB(36, 23, 17),
		FloorColor = Color3.fromRGB(98, 66, 46),
		-- Shares of the tunnel's half-height, and how far toward the roof (+) or floor (-) each band sits.
		ShadowScale = 0.5,
		ShadowShift = 0.45,
		FloorScale = 0.4,
		FloorShift = 0.55,
		PebbleColors = { Color3.fromRGB(196, 140, 92), Color3.fromRGB(120, 78, 50) },
		PebblesPerSegment = 2,
		PebbleMin = 0.35,
		PebbleMax = 0.65,
		-- Studs between the bands, nearer the camera each time, so they never z-fight.
		LayerGap = 0.02,
		TopMargin = 0.8,
		MinThickness = 0.6,
		SegmentLength = 2,
		MaxSegments = 80,
		BodyGap = 0.15,
	},
	Damage = {
		RiseStuds = 9,
		Seconds = 1.4,
		Small = 15,
		Big = 40,
		MinTextSize = 14,
		MaxTextSize = 24,
		PopScale = 1.3,
		Tilt = 12,
		Colors = {
			Small = Color3.fromRGB(255, 232, 110),
			Mid = Color3.fromRGB(255, 150, 50),
			Big = Color3.fromRGB(255, 64, 56),
			Kill = Color3.fromRGB(255, 90, 220),
		},
	},
	Comic = {
		-- The HUD's font, so floating words match the rest of the match UI.
		Font = Font.new("rbxasset://fonts/families/LuckiestGuy.json"),
		Stroke = Color3.fromRGB(26, 18, 24),
		StrokePerSize = 1 / 8,
		-- Hit words and numbers float this share of the drawn blast radius above the tank, clear of the explosion.
		BlastLift = 0.8,
	},
	Hits = {
		DirectStuds = 3.5,
		-- A perfect shot (the crosshair and PERFECT SHOT!) is rarer than a direct hit: this close to an enemy hull, at
		-- most once per shot and never twice within PerfectCooldown seconds.
		PerfectStuds = 2,
		PerfectCooldown = 12,
		CloseStuds = 10,
		MissWordChance = 0.35,
	},
	-- MatchCombo: every enemy tank hit adds to the shooter's combo, which carries across their shots until one hits no
	-- enemy; shown from MinHits. A direct hit on an enemy is a perfect shot. Colors are picked by combo count (the last one repeats).
	Combo = {
		MinHits = 2,
		Seconds = 1.8,
		PerfectSeconds = 1.6,
		-- Pixels between the bottom of the perfect-shot crosshair and the PERFECT SHOT! banner under it.
		PerfectGap = 6,
		PopScale = 1.6,
		PopSeconds = 0.3,
		HideSeconds = 0.2,
		Colors = {
			Color3.fromRGB(255, 214, 70),
			Color3.fromRGB(255, 150, 50),
			Color3.fromRGB(255, 80, 90),
			Color3.fromRGB(240, 90, 255),
		} :: { Color3 },
		Sound = "UI_Pop",
		PitchStep = 0.12,
		PerfectSound = "Reveal_Chime",
	},
	Words = {
		Lists = {
			Small = { "BONK!", "TINK!", "POW!", "OOF", "BOP!" },
			Big = { "KABOOM!", "WHAM!", "KRAKOOM!", "SMASH!", "BLAMMO!" },
			Kill = { "TOAST!", "BYE BYE!", "SCRAP METAL!", "FLATTENED!", "SO LONG!" },
			Direct = { "BULLSEYE!", "DIRECT HIT!", "RIGHT IN THE HATCH!", "YOINK!" },
			Close = { "CLOSE!", "WHEW!", "SO CLOSE!", "NOT TODAY!", "EEP!" },
			Self = { "OOPS!", "MY BAD", "OOF", "WRONG WAY!" },
			Miss = { "PLOP", "WHIFF", "nope", "*crickets*", "the dirt had it coming" },
		} :: { [string]: { string } },
		Colors = {
			Small = Color3.fromRGB(255, 236, 120),
			Big = Color3.fromRGB(255, 120, 60),
			Kill = Color3.fromRGB(255, 90, 220),
			Direct = Color3.fromRGB(120, 230, 255),
			Close = Color3.fromRGB(170, 255, 140),
			Self = Color3.fromRGB(255, 180, 220),
			Miss = Color3.fromRGB(220, 220, 230),
		} :: { [string]: Color3 },
		TextSize = 18,
		BigTextSize = 24,
		Seconds = 1.3,
		Tilt = 14,
	},
	StarBurst = {
		Rays = 6,
		Seconds = 0.45,
		Studs = 16,
		Bits = 8,
		Colors = { Color3.fromRGB(255, 240, 120), Color3.fromRGB(255, 255, 255) },
	},
	Kill = {
		-- Long enough for the killing shell's own blast to finish, so the death explosion is its own beat.
		BoomDelay = 0.75,
		BoomRadius = 9,
		Scrap = 10,
		ScrapColors = { Color3.fromRGB(70, 72, 78), Color3.fromRGB(120, 124, 130), Color3.fromRGB(46, 46, 50) },
	},
	-- Streaks per 600 studs of map; each flies at its own height but always at least Clearance studs above the ground.
	-- A streak is a gust: it fades in, swooshes along the wind for LifeMin to LifeMax seconds bending up to Curl of
	-- its length, and fades out (Transparency at its brightest), then blows in again somewhere else. It is a comet
	-- shape, TailWidth studs at the back to HeadWidth at the front.
	Wind = {
		StreakCount = 22,
		Speed = 7,
		MinY = 80,
		MaxY = 200,
		Clearance = 30,
		ZMin = 9,
		ZMax = 15,
		Length = 14,
		Transparency = 0.45,
		MinWind = 1,
		TailWidth = 0.08,
		HeadWidth = 0.55,
		Curl = 0.14,
		LifeMin = 1.6,
		LifeMax = 3.2,
	},
}

return SceneryConfig
