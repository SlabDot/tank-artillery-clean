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
	FuelFill = url(139169962782346),
	FuelBack = url(135427632882732),
	PerfectRing = url(115602092425275),
	PerfectLock = url(122473781822809),
	XpUp = url(90281836472257),
	Streak = url(138510664454338),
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
	TropicalGround = url(100873179003115),
	MoonPopGround = url(71278842556666),
	DinoGround = url(118772550968660),
	FrostyGround = url(122686081099759),
	CandyGround = url(138677245042808),
	MoonPopSky = url(74574868027089),
	MoonPopSkyArtT1 = url(99778465230448),
	MoonPopSkyArtT2 = url(92290612259954),
	MoonPopSkyArtT3 = url(99440340198427),
	MoonPopSkyArtT4 = url(87315696917541),
	MoonPopSkyArtT5 = url(79610729996540),
	MoonPopSkyArtT6 = url(79669187594014),
	MoonPopSkyArtT7 = url(94635295821458),
	MoonPopSkyArtT8 = url(84425282893025),
	MoonPopHillsT1 = url(125101550770068),
	MoonPopHillsT2 = url(121900649660002),
	MoonPopHillsT3 = url(107299060680356),
	MoonPopHillsT4 = url(105964624596564),
	MoonPopHillsT5 = url(84964753392065),
	MoonPopHillsT6 = url(100983550367771),
	MoonPopHillsT7 = url(102584801632362),
	MoonPopHillsT8 = url(115392708280119),
	MoonPopTerrainT1 = url(129527025352871),
	MoonPopTerrainT2 = url(92496111574198),
	MoonPopTerrainT3 = url(78298089763610),
	MoonPopTerrainT4 = url(94113215173263),
	TropicalSky = url(74679398453072),
	TropicalSeaT1 = url(82105576077208),
	TropicalSeaT2 = url(127536717139360),
	TropicalSeaT3 = url(136227358693686),
	TropicalSeaT4 = url(133107732022305),
	TropicalSeaT5 = url(100511795031798),
	TropicalSeaT6 = url(131786984553288),
	TropicalSeaT7 = url(87296914356906),
	TropicalSeaT8 = url(84646124944829),
	TropicalDunesT1 = url(106587300047584),
	TropicalDunesT2 = url(107860192207999),
	TropicalDunesT3 = url(126288846936589),
	TropicalDunesT4 = url(138147245318462),
	TropicalPalmsL = url(73204496321243),
	TropicalPalmsR = url(133588163289930),
	CandySky = url(140438698162858),
	CandyMesasT1 = url(128217999686889),
	CandyMesasT2 = url(110073078951289),
	CandyMesasT3 = url(123221136444879),
	CandyMesasT4 = url(96755318981546),
	CandyMesasT5 = url(119308237969209),
	CandyMesasT6 = url(75651184773159),
	CandyMesasT7 = url(88530349627783),
	CandyMesasT8 = url(99803922906431),
	CandyCliffsT1 = url(73727145309879),
	CandyCliffsT2 = url(95748638230375),
	CandyCliffsT3 = url(100580251251269),
	CandyCliffsT4 = url(128907465867937),
	CandyCliffsT5 = url(71091810661608),
	CandyCliffsT6 = url(74213291737007),
	CandyCliffsT7 = url(129852331790153),
	CandyCliffsT8 = url(109854929054011),
	CandyTreatsL = url(117498679262021),
	CandyTreatsR = url(115420523066639),
	FrostySky = url(139446636878539),
	FrostySkyArtT1 = url(123630424553118),
	FrostySkyArtT2 = url(105224429634514),
	FrostySkyArtT3 = url(114315451537878),
	FrostySkyArtT4 = url(102201749127551),
	FrostySkyArtT5 = url(87515349921976),
	FrostySkyArtT6 = url(94323148134163),
	FrostySkyArtT7 = url(134982109264455),
	FrostySkyArtT8 = url(137690334988076),
	FrostyMountainsT1 = url(117445500828813),
	FrostyMountainsT2 = url(79812928925929),
	FrostyMountainsT3 = url(114986116594610),
	FrostyMountainsT4 = url(130430306143600),
	FrostyMountainsT5 = url(100159258628043),
	FrostyMountainsT6 = url(111490330254875),
	FrostyMountainsT7 = url(90305501949770),
	FrostyMountainsT8 = url(70660820923591),
	FrostyPinesT1 = url(85796126274440),
	FrostyPinesT2 = url(126916629876630),
	FrostyPinesT3 = url(114120553638648),
	FrostyPinesT4 = url(130282408259712),
	FrostyPinesT5 = url(133809473112835),
	FrostyPinesT6 = url(74662051382837),
	FrostyPinesT7 = url(123833184646544),
	FrostyPinesT8 = url(128360511890657),
	FrostyCloud1 = url(72953075174700),
	FrostyCloud2 = url(126250815950515),
	FrostyCloud3 = url(125368326562763),
	FrostyCloud4 = url(132028508163336),
	FrostyCloud5 = url(134798613384010),
	FrostyCloud6 = url(72694861562877),
	DinoSky = url(93687528521554),
	DinoSkyArtT1 = url(130747996366593),
	DinoSkyArtT2 = url(133596185662331),
	DinoSkyArtT3 = url(73184864898138),
	DinoSkyArtT4 = url(132967671660267),
	DinoSkyArtT5 = url(88841640061531),
	DinoSkyArtT6 = url(78201068943829),
	DinoSkyArtT7 = url(114037801979444),
	DinoSkyArtT8 = url(92846805539019),
	DinoCanyonT1 = url(90359820763660),
	DinoCanyonT2 = url(84597573964416),
	DinoCanyonT3 = url(106987030633385),
	DinoCanyonT4 = url(107622683312639),
	DinoCanyonT5 = url(82179533236969),
	DinoCanyonT6 = url(97581959730388),
	DinoCanyonT7 = url(114993874023175),
	DinoCanyonT8 = url(126121720626132),
	DinoCactiL = url(113479465014885),
	DinoCactiR = url(120077946588453),
	DinoCloud1 = url(118362218298616),
	DinoCloud2 = url(109832643405098),
	DinoCloud3 = url(103775933364588),
	DinoCloud4 = url(125831213089670),
	DinoCloud5 = url(132171490316028),
} :: { [string]: string }

-- Card art per tank class (ClassesConfig id) and per weapon (WeaponConfig id). An id missing here
-- keeps the card template's own authored icon.
-- Sprite sheets: 1024 x 1024, a 4 x 4 grid of 256px cells, each icon the SpriteSize square at its cell's x, y (with
-- a clear 8px border so neighbours never bleed). Icons on them read "<sheet>#<x>,<y>"; show them with IconArt.Apply.
ImagesConfig.SpriteSize = 240
ImagesConfig.Sheets = {
	WeaponsA = url(88051299638830),
	WeaponsB = url(127406966525122),
	Skins = url(117253721230000),
	Extra = url(77389307047106),
	Stickers = url(110889130932411),
} :: { [string]: string }

local function sprite(sheet: string, x: number, y: number): string
	return `{ImagesConfig.Sheets[sheet]}#{x},{y}`
end

ImagesConfig.Tanks = {
	Standard = sprite("Extra", 776, 264),
	Heavy = sprite("Extra", 776, 8),
	Scout = sprite("Extra", 520, 264),
	Sapper = sprite("Extra", 264, 264),
	Marksman = sprite("Extra", 8, 264),
} :: { [string]: string }

ImagesConfig.Weapons = {
	PopShot = sprite("WeaponsB", 8, 8),
	TripleScoop = sprite("WeaponsB", 8, 776),
	TickTock = sprite("WeaponsB", 776, 520),
	KittyLitter = sprite("WeaponsA", 8, 776),
	DonutDash = sprite("WeaponsA", 776, 264),
	DragonSneeze = sprite("WeaponsA", 264, 520),
	BubbleTrouble = sprite("WeaponsA", 264, 8),
	YoYo = sprite("Extra", 8, 8),
	PopcornParty = sprite("WeaponsB", 264, 8),
	SproutScout = sprite("WeaponsB", 8, 520),
	BloomBoom = sprite("WeaponsA", 8, 8),
	KnockKnock = sprite("WeaponsA", 264, 776),
	PorcuPop = sprite("WeaponsB", 520, 8),
	ZippyZipper = sprite("Extra", 520, 8),
	PencilPop = sprite("WeaponsA", 520, 776),
	GooBoo = sprite("WeaponsA", 776, 520),
	DirtShark = sprite("WeaponsA", 520, 264),
	BubblegumBoom = sprite("WeaponsA", 520, 8),
	DuckDrop = sprite("WeaponsA", 520, 520),
	SpringChicken = sprite("WeaponsB", 776, 264),
	CookieCrumble = sprite("WeaponsA", 8, 264),
	UnicornDart = sprite("WeaponsB", 264, 776),
	PuppyPatrol = sprite("WeaponsB", 776, 8),
	WheelieTrio = sprite("WeaponsB", 776, 776),
	StompStack = sprite("WeaponsB", 520, 520),
	CrayonRain = sprite("WeaponsA", 264, 264),
	ZapBug = sprite("Extra", 264, 8),
	PiggyPlunge = sprite("WeaponsA", 776, 776),
	SpaceSnacks = sprite("WeaponsB", 264, 264),
	SpookySurprise = sprite("WeaponsB", 520, 264),
	-- Both sheets are full, so this one is its own image.
	Variety = url(126586857847569),
	SteelStampede = sprite("WeaponsB", 264, 520),
	WarthogRun = sprite("WeaponsB", 520, 776),
	BunkerBuster = sprite("WeaponsA", 776, 8),
	Doomsday = sprite("WeaponsA", 8, 520),
	Skybreaker = sprite("WeaponsB", 8, 264),
} :: { [string]: string }

-- A render of each tank skin (SkinConfig id), for cards that show a skin without its 3D model.
ImagesConfig.Skins = {
	Cardboard = sprite("Skins", 264, 264),
	Scrapyard = sprite("Skins", 8, 776),
	Wooden = sprite("Skins", 520, 776),
	Brick = sprite("Skins", 520, 8),
	Pencil = sprite("Skins", 8, 520),
	Garden = sprite("Skins", 776, 264),
	Snow = sprite("Skins", 264, 776),
	Burger = sprite("Skins", 8, 264),
	Roadwork = sprite("Skins", 776, 520),
	Bumper = sprite("Skins", 776, 8),
	Pirate = sprite("Skins", 264, 520),
	Balloon = sprite("Skins", 264, 8),
	Pixel = sprite("Skins", 520, 520),
	Arcade = sprite("Skins", 8, 8),
	Dragon = sprite("Skins", 520, 264),
} :: { [string]: string }

-- Explosion icons by ExplosionConfig id; one without an icon falls back to its glyphs.
ImagesConfig.Explosions = {
	ClassicKaboom = url(112743159314299),
	BubbleBurst = url(140175014302615),
	SlimeSplash = url(94059850787388),
	PetalPop = url(82555774306616),
	GalaxyGulp = url(122328701299604),
	DragonHiccup = url(84322754773553),
	JackpotJamboree = url(114623674652160),
	RoyalCatastrophe = url(83306809270141),
} :: { [string]: string }

-- Reward art by CrateConfig item id or grant kind, read by every reward list (gifts, daily, road, reveal,
-- inventory) so they can't drift apart. A screen's own `Icon_<key>` attribute is only the fallback.
ImagesConfig.Rewards = {
	Medals = url(114205366274240),
	Medal = url(102772725933204),
	Keys = url(5446478161),
	CoinBoost = url(93201140241520),
	XpBoost = url(90281836472257),
	SkinTicket = url(95305952326098),
	PickCard = url(114831269150086),
	PickCardMini = url(114831269150086),
	CoinGacha = url(73275169004944),
	CardboardCrate = url(114388461611796),
	WeaponCrate = url(114434700111153),
	UniversalCrate = url(114434700111153),
	RareCrate = url(83300638310956),
	EpicCrate = url(110401460050127),
	LegendaryCrate = url(114388461611796),
	WheelSpin = url(84749144477143),
	LuckyWheel = url(84749144477143),
	PurplePack = url(110401460050127),
	ExplosionCrate = url(75201988853855),
	LevelUpCrate = url(95305952326098),
	VictoryCrate = url(114434700111153),
	MedalBag = url(114205366274240),
	-- A wheel segment's weapon XP (no weapon chosen yet), and an effect whose own icon is missing.
	WeaponXp = url(90281836472257),
	Explosion = url(75201988853855),
} :: { [string]: string }

-- Shop crate art by CrateConfig.Crates id.
ImagesConfig.Crates = {
	Weapon = url(114434700111153),
	War = url(114388461611796),
	FreeSkin = url(83300638310956),
	Skin = url(110401460050127),
	FreeExplosion = url(75201988853855),
	Explosion = url(110401460050127),
} :: { [string]: string }

-- Terrain vote cards by ArenaConfig.MapStyles id.
ImagesConfig.Terrain = {
	Classic = url(79654344117110),
	Mountains = url(127135407549696),
	Spiky = url(127124027040425),
} :: { [string]: string }

function ImagesConfig.TerrainCard(styleId: string): string
	return ImagesConfig.Terrain[styleId] or ""
end

function ImagesConfig.Reward(key: string): string
	return ImagesConfig.Rewards[key] or ""
end

function ImagesConfig.Crate(crateId: string): string
	return ImagesConfig.Crates[crateId] or ""
end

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

function ImagesConfig.Tank(classId: string): string
	return ImagesConfig.Tanks[classId] or ""
end

function ImagesConfig.Weapon(weaponId: string): string
	return ImagesConfig.Weapons[weaponId] or ""
end

function ImagesConfig.Skin(skinId: string): string
	return ImagesConfig.Skins[skinId] or ""
end

function ImagesConfig.Explosion(explosionId: string): string
	return ImagesConfig.Explosions[explosionId] or ""
end

return ImagesConfig
