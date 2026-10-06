--!strict

export type Sticker = {
	id: string,
	image: string,
	sound: string?,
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
	-- Sticker sounds stay quieter than gameplay cues; scaled further by the Emoji Volume setting.
	Volume = 0.4,
}

StickerConfig.List = {
	{ id = "Sticker1", image = "rbxassetid://123102584484633", sound = "Sticker_EvilLaugh" },
	{ id = "Sticker2", image = "rbxassetid://96713847975417", sound = "Sticker_Angry" },
	{ id = "Sticker3", image = "rbxassetid://108547708609649", sound = "Sticker_HeartKiss" },
	{ id = "Sticker4", image = "rbxassetid://108921496459111", sound = "Sticker_SkullBruh" },
	{ id = "Sticker5", image = "rbxassetid://92942361330627", sound = "Sticker_LoudLaugh" },
	{ id = "Sticker6", image = "rbxassetid://105082890350262", sound = "Sticker_Sunglasses" },
	{ id = "Sticker7", image = "rbxassetid://104927182463906", sound = "Sticker_Crying" },
	{ id = "Sticker8", image = "rbxassetid://121576874124151", sound = "Sticker_Sleepy" },
	{ id = "Sticker9", image = "rbxassetid://73261678279968", sound = "Sticker_Clown" },
	{ id = "Sticker10", image = "rbxassetid://80061171672157", sound = "Sticker_Shocked" },
} :: { Sticker }

return StickerConfig
