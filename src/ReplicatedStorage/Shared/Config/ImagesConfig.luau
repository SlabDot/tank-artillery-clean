--!strict
--[[
	ImagesConfig: the one registry of image asset ids, so a re-upload is a one-line change.

	Read through the helpers. They return "" for a missing entry, and an ImageLabel with
	Image = "" renders nothing; indexing the tables directly gives nil, which errors when it
	reaches a property.
--]]

local ImagesConfig = {}

local function url(id: number): string
	return "rbxassetid://" .. tostring(id)
end

-- A pass missing here falls back to its dashboard icon in StoreController.
ImagesConfig.GamePasses = {} :: { [string]: string }

ImagesConfig.Ui = {
	Currency = url(99795059662384),
	-- The client's built-in Robux glyph, so it always matches the purchase prompt.
	Robux = "rbxasset://textures/ui/common/robux.png",
} :: { [string]: string }

-- Crafting art keyed by what it DEPICTS, not by recipe: every wooden thing points at one id, so
-- a re-upload is still one line however many planks, ladders and crates end up using it.
ImagesConfig.Crafting = {
	Wood = url(119027498434020),
} :: { [string]: string }

-- Flat 2D art layers behind the battlefield (SceneryConfig.Scenery.Sprites).
ImagesConfig.Backdrops = {
	PalmsLeft = url(135878588791340),
	PalmsRight = url(94004987567687),
	SeaT1 = url(102937667502201),
	SeaT2 = url(76338017540298),
	MistyPeaksSky = url(132665747249329),
	MistyPeaksClouds1T1 = url(122382814085592),
	MistyPeaksClouds1T2 = url(82004037361444),
	MistyPeaksClouds2T1 = url(107112065582370),
	MistyPeaksClouds2T2 = url(81843849795969),
	MistyPeaksRocks1T1 = url(85510372248112),
	MistyPeaksRocks1T2 = url(84869062437637),
	MistyPeaksClouds3 = url(110878423055770),
	MistyPeaksRocks2T1 = url(96687556282043),
	MistyPeaksRocks2T2 = url(81496783392492),
	MistyPeaksClouds4 = url(105510557768369),
	CloudRidgeSky = url(82355653435944),
	CloudRidgeClouds1T1 = url(70867535776787),
	CloudRidgeClouds1T2 = url(74908781184104),
	CloudRidgeClouds2T1 = url(116272109275984),
	CloudRidgeClouds2T2 = url(139230353076364),
	CloudRidgeClouds3T1 = url(85255134798827),
	CloudRidgeClouds3T2 = url(70805585142623),
	CloudRidgeBirds = url(140672494873392),
	CloudRidgeRocks3T1 = url(139767378215400),
	CloudRidgeRocks3T2 = url(101790367975833),
	CloudRidgeRocks2T1 = url(84527943684896),
	CloudRidgeRocks2T2 = url(122694316203787),
	CloudRidgeRocks1T1 = url(127507967175505),
	CloudRidgeRocks1T2 = url(131049839859121),
	CloudRidgePinesT1 = url(102046614351041),
	CloudRidgePinesT2 = url(140082762594500),
	MoonlitPinesSky = url(73034187485108),
	MoonlitPinesClouds1T1 = url(112000591815921),
	MoonlitPinesClouds1T2 = url(74817140755740),
	MoonlitPinesRocksT1 = url(95254085981773),
	MoonlitPinesRocksT2 = url(98539653650213),
	MoonlitPinesClouds2 = url(75452029808395),
	MoonlitPinesGround1T1 = url(94563824538965),
	MoonlitPinesGround1T2 = url(114514673251345),
	MoonlitPinesGround2T1 = url(130964163236369),
	MoonlitPinesGround2T2 = url(105880815310532),
	MoonlitPinesGround2T3 = url(104633949051914),
	MoonlitPinesGround2T4 = url(85964253254027),
	MoonlitPinesGround3T1 = url(97617335041993),
	MoonlitPinesGround3T2 = url(122617112547642),
	MoonlitPinesPlant = url(131854067409837),
	TwilightFallsSky = url(130574765390035),
	TwilightFallsClouds1T1 = url(139370576604750),
	TwilightFallsClouds1T2 = url(130053832265555),
	TwilightFallsRocksT1 = url(136900062640069),
	TwilightFallsRocksT2 = url(139891058051820),
	TwilightFallsClouds2 = url(107625192319230),
	TwilightFallsGroundT1 = url(89001553571334),
	TwilightFallsGroundT2 = url(114669401360885),
	SunnyMeadowSky = url(132270572758739),
	Meadow2xFarHillsT1 = url(99099479529490),
	Meadow2xFarHillsT2 = url(82756877658732),
	Meadow2xFarHillsT3 = url(138726279094953),
	Meadow2xFarHillsT4 = url(83887397952481),
	Meadow2xHillsT1 = url(124315900133393),
	Meadow2xHillsT2 = url(102615388807594),
	Meadow2xHillsT3 = url(79563876258677),
	Meadow2xHillsT4 = url(98363308816963),
	Meadow2xHillsT5 = url(124548003718179),
	Meadow2xHillsT6 = url(79895624891594),
	Meadow2xHillsT7 = url(124548003718179),
	Meadow2xHillsT8 = url(124548003718179),
	Meadow2xTreesLeft = url(82589775149874),
	Meadow2xTreesRight = url(76230882462813),
	Meadow2xCloud1 = url(102045383330775),
	Meadow2xCloud2 = url(109770209567041),
	Meadow2xCloud3 = url(90696612056525),
	Meadow2xCloud4 = url(101136761084325),
	MeadowGrassCap = url(71608926348987),
	MeadowGrassBeam = url(133343887436762),
	MeadowDirtTile = url(132427147471022),
	MeadowGrassHD = url(104650981681003),
	MeadowCrust = url(92529411859562),
	MeadowDirtUpper = url(127760119378941),
	MeadowDirtLower = url(106400033742157),
	MeadowGrassCapEndL = url(107669377996647),
	MeadowGrassCapEndR = url(136297443647423),
	MeadowTreeC = url(115501159266756),
	MeadowTreeCM = url(94961859465499),
	MeadowTreeB = url(132318785939398),
	MeadowTreeBM = url(121905530396765),
	MeadowTreeD = url(93635292356783),
	MeadowTreeDM = url(110413737250541),
} :: { [string]: string }

function ImagesConfig.Backdrop(name: string): string
	return ImagesConfig.Backdrops[name] or ""
end

function ImagesConfig.Craft(name: string): string
	return ImagesConfig.Crafting[name] or ""
end

function ImagesConfig.Icon(name: string): string
	return ImagesConfig.Ui[name] or ""
end

function ImagesConfig.GamePass(passKey: string): string
	return ImagesConfig.GamePasses[passKey] or ""
end

return ImagesConfig
