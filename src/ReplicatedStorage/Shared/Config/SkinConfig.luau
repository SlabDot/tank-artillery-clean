--!strict

export type Tier = "Common" | "Rare" | "Epic" | "Legendary"

export type Scheme = {
	hull: Color3,
	turret: Color3,
	tread: Color3,
	wheel: Color3,
	spoke: Color3,
	barrel: Color3,
	muzzle: Color3,
	accent: Color3,
	material: Enum.Material?,
	accentNeon: boolean?,
}

export type Skin = {
	id: string,
	name: string,
	description: string,
	extra: string?,
	free: boolean,
	-- Owned once the account reaches this level, even if not free; nil = free ones are owned from the start.
	unlockLevel: number?,
	tier: Tier,
	scheme: Scheme,
}

local SkinConfig = {}

SkinConfig.Default = "Cardboard"

SkinConfig.TierColors = {
	Common = Color3.fromRGB(165, 174, 194),
	Rare = Color3.fromRGB(86, 160, 240),
	Epic = Color3.fromRGB(190, 110, 255),
	Legendary = Color3.fromRGB(255, 190, 60),
} :: { [Tier]: Color3 }

local rgb = Color3.fromRGB

SkinConfig.Skins = {
	{
		id = "Cardboard",
		name = "Cardboard",
		description = "Taped cardboard body, bottle-cap wheels, and a paper-tube cannon.",
		free = true,
		tier = "Common",
		scheme = {
			hull = rgb(176, 132, 86),
			turret = rgb(196, 152, 102),
			tread = rgb(120, 90, 60),
			wheel = rgb(200, 50, 45),
			spoke = rgb(225, 225, 225),
			barrel = rgb(214, 190, 150),
			muzzle = rgb(160, 130, 95),
			accent = rgb(232, 214, 170),
			material = Enum.Material.Cardboard,
		},
	},
	{
		id = "Scrapyard",
		name = "Scrapyard",
		description = "Rusty metal panels, mismatched wheels, and an exhaust-pipe cannon.",
		free = true,
		tier = "Common",
		unlockLevel = 2,
		scheme = {
			hull = rgb(150, 82, 46),
			turret = rgb(118, 118, 112),
			tread = rgb(58, 54, 50),
			wheel = rgb(96, 92, 84),
			spoke = rgb(180, 120, 70),
			barrel = rgb(86, 86, 90),
			muzzle = rgb(40, 38, 36),
			accent = rgb(190, 110, 60),
			material = Enum.Material.CorrodedMetal,
		},
	},
	{
		id = "Wooden",
		name = "Wooden",
		description = "Plank armor, wooden wheels, and a barrel-shaped turret.",
		free = true,
		tier = "Common",
		unlockLevel = 6,
		scheme = {
			hull = rgb(160, 110, 64),
			turret = rgb(134, 88, 48),
			tread = rgb(92, 62, 38),
			wheel = rgb(176, 128, 78),
			spoke = rgb(70, 48, 30),
			barrel = rgb(120, 80, 44),
			muzzle = rgb(70, 48, 30),
			accent = rgb(80, 80, 86),
			material = Enum.Material.WoodPlanks,
		},
	},
	{
		id = "Brick",
		name = "Brick",
		description = "Colorful building-block body with studded treads and a blocky cannon.",
		free = true,
		tier = "Common",
		unlockLevel = 10,
		scheme = {
			hull = rgb(214, 52, 48),
			turret = rgb(250, 200, 40),
			tread = rgb(40, 90, 190),
			wheel = rgb(60, 60, 64),
			spoke = rgb(240, 240, 240),
			barrel = rgb(60, 170, 70),
			muzzle = rgb(40, 120, 50),
			accent = rgb(255, 255, 255),
			material = Enum.Material.Plastic,
		},
	},
	{
		id = "Pencil",
		name = "Pencil",
		description = "Eraser turret, pencil cannon, ruler side panels, and sharpener wheels.",
		free = true,
		tier = "Common",
		unlockLevel = 18,
		scheme = {
			hull = rgb(250, 204, 52),
			turret = rgb(240, 140, 150),
			tread = rgb(70, 70, 74),
			wheel = rgb(200, 200, 205),
			spoke = rgb(190, 190, 196),
			barrel = rgb(236, 200, 150),
			muzzle = rgb(50, 50, 56),
			accent = rgb(238, 226, 190),
		},
	},
	{
		id = "Garden",
		name = "Garden",
		description = "Flowerpot turret, watering-can cannon, and leafy vines around the body.",
		free = true,
		tier = "Common",
		unlockLevel = 26,
		scheme = {
			hull = rgb(196, 98, 62),
			turret = rgb(206, 112, 72),
			tread = rgb(90, 70, 52),
			wheel = rgb(120, 84, 58),
			spoke = rgb(100, 180, 80),
			barrel = rgb(90, 160, 120),
			muzzle = rgb(60, 120, 90),
			accent = rgb(80, 170, 70),
		},
	},
	{
		id = "Snow",
		name = "Snow",
		description = "Packed-snow body, ice treads, and a carrot-shaped cannon.",
		free = true,
		tier = "Common",
		unlockLevel = 38,
		scheme = {
			hull = rgb(236, 242, 250),
			turret = rgb(248, 250, 255),
			tread = rgb(150, 200, 235),
			wheel = rgb(180, 215, 240),
			spoke = rgb(255, 255, 255),
			barrel = rgb(240, 130, 40),
			muzzle = rgb(200, 100, 30),
			accent = rgb(40, 40, 48),
			material = Enum.Material.Snow,
		},
	},
	{
		id = "Burger",
		name = "Burger",
		description = "Burger-bun turret, stacked ingredient armor, and a french-fry cannon.",
		free = true,
		tier = "Common",
		unlockLevel = 50,
		scheme = {
			hull = rgb(120, 70, 40),
			turret = rgb(222, 160, 80),
			tread = rgb(80, 50, 30),
			wheel = rgb(214, 60, 50),
			spoke = rgb(255, 220, 90),
			barrel = rgb(250, 210, 90),
			muzzle = rgb(230, 180, 60),
			accent = rgb(110, 190, 70),
		},
	},
	{
		id = "Roadwork",
		name = "Roadwork",
		description = "Yellow construction body, traffic-cone cannon, and striped hazard panels.",
		free = true,
		tier = "Common",
		unlockLevel = 70,
		scheme = {
			hull = rgb(250, 196, 20),
			turret = rgb(240, 180, 10),
			tread = rgb(34, 34, 36),
			wheel = rgb(50, 50, 52),
			spoke = rgb(250, 196, 20),
			barrel = rgb(250, 110, 30),
			muzzle = rgb(245, 245, 245),
			accent = rgb(30, 30, 30),
		},
	},
	{
		id = "Bumper",
		name = "Bumper",
		description = "Rounded bumper-car body, rubber trim, and a tall flag antenna.",
		free = true,
		tier = "Common",
		unlockLevel = 90,
		scheme = {
			hull = rgb(230, 60, 120),
			turret = rgb(60, 160, 230),
			tread = rgb(30, 30, 34),
			wheel = rgb(40, 40, 44),
			spoke = rgb(220, 220, 228),
			barrel = rgb(235, 235, 240),
			muzzle = rgb(30, 30, 34),
			accent = rgb(255, 220, 60),
		},
	},
	{
		id = "Pirate",
		name = "Pirate",
		description = "Mini pirate ship on treads, brass cannon, and a crow's-nest turret.",
		extra = "Swaying pirate flag and a cannon-smoke puff.",
		free = false,
		tier = "Rare",
		scheme = {
			hull = rgb(110, 70, 40),
			turret = rgb(90, 58, 34),
			tread = rgb(44, 36, 30),
			wheel = rgb(70, 50, 34),
			spoke = rgb(200, 160, 70),
			barrel = rgb(196, 150, 64),
			muzzle = rgb(140, 100, 40),
			accent = rgb(230, 220, 190),
			material = Enum.Material.WoodPlanks,
		},
	},
	{
		id = "Balloon",
		name = "Balloon",
		description = "Body, turret, and cannon made from twisted balloons.",
		extra = "Wobbly balloon parts and a confetti muzzle burst.",
		free = false,
		tier = "Rare",
		scheme = {
			hull = rgb(255, 90, 120),
			turret = rgb(80, 180, 255),
			tread = rgb(255, 210, 60),
			wheel = rgb(140, 220, 110),
			spoke = rgb(255, 255, 255),
			barrel = rgb(190, 110, 240),
			muzzle = rgb(255, 150, 60),
			accent = rgb(255, 255, 255),
		},
	},
	{
		id = "Pixel",
		name = "Pixel",
		description = "Chunky voxel body with stepped treads and a pixel cannon.",
		extra = "Animated pixel accents and square smoke particles.",
		free = false,
		tier = "Epic",
		scheme = {
			hull = rgb(70, 200, 110),
			turret = rgb(60, 150, 240),
			tread = rgb(40, 40, 48),
			wheel = rgb(120, 120, 130),
			spoke = rgb(255, 255, 255),
			barrel = rgb(250, 200, 60),
			muzzle = rgb(230, 80, 60),
			accent = rgb(255, 255, 255),
			material = Enum.Material.Plastic,
			accentNeon = true,
		},
	},
	{
		id = "Arcade",
		name = "Arcade",
		description = "Retro arcade-machine body, joystick antenna, and neon cannon.",
		extra = "Animated turret screen and glowing tread strips.",
		free = false,
		tier = "Epic",
		scheme = {
			hull = rgb(26, 22, 44),
			turret = rgb(40, 30, 70),
			tread = rgb(20, 20, 26),
			wheel = rgb(34, 34, 44),
			spoke = rgb(0, 255, 230),
			barrel = rgb(60, 40, 90),
			muzzle = rgb(0, 255, 230),
			accent = rgb(255, 40, 200),
			accentNeon = true,
		},
	},
	{
		id = "Dragon",
		name = "Dragon",
		description = "Armored dragon body, a head-shaped cannon, folded wings, and a tail.",
		extra = "Moving jaw when firing and glowing ember vents.",
		free = false,
		tier = "Legendary",
		scheme = {
			hull = rgb(130, 20, 24),
			turret = rgb(160, 30, 30),
			tread = rgb(50, 20, 20),
			wheel = rgb(90, 30, 24),
			spoke = rgb(230, 180, 60),
			barrel = rgb(200, 150, 50),
			muzzle = rgb(255, 120, 30),
			accent = rgb(255, 140, 40),
			accentNeon = true,
		},
	},
} :: { Skin }

local byId: { [string]: Skin } = {}
for _, skin in SkinConfig.Skins do
	byId[skin.id] = skin
end

function SkinConfig.Get(id: any): Skin?
	return if type(id) == "string" then byId[id] else nil
end

function SkinConfig.Exists(id: any): boolean
	return SkinConfig.Get(id) ~= nil
end

function SkinConfig.IsFree(id: any): boolean
	local skin = SkinConfig.Get(id)
	return skin ~= nil and skin.free
end

return SkinConfig
