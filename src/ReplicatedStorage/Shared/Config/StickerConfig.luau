--!strict

export type Sticker = {
	id: string,
	image: string,
}

local StickerConfig = {}

StickerConfig.Cooldown = 4
StickerConfig.ShowSeconds = 2.5

StickerConfig.Pop = {
	Size = 96,
	StudsOffsetY = 16,
	FloatStuds = 4,
	PopSeconds = 0.3,
	FadeSeconds = 0.5,
	DimTransparency = 0.6,
	Sound = "Notification",
}

StickerConfig.List = {
	{ id = "Sticker1", image = "rbxassetid://123102584484633" },
	{ id = "Sticker2", image = "rbxassetid://96713847975417" },
	{ id = "Sticker3", image = "rbxassetid://108547708609649" },
	{ id = "Sticker4", image = "rbxassetid://108921496459111" },
	{ id = "Sticker5", image = "rbxassetid://92942361330627" },
	{ id = "Sticker6", image = "rbxassetid://105082890350262" },
	{ id = "Sticker7", image = "rbxassetid://104927182463906" },
	{ id = "Sticker8", image = "rbxassetid://121576874124151" },
	{ id = "Sticker9", image = "rbxassetid://73261678279968" },
	{ id = "Sticker10", image = "rbxassetid://80061171672157" },
} :: { Sticker }

return StickerConfig
