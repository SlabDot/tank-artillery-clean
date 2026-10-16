--!strict

export type Sticker = {
	id: string,
	-- Shown on the Weapons panel's EMOTES tab.
	name: string,
	blurb: string,
	image: string,
	sound: string?,
	-- A template in ReplicatedStorage.Assets.Emojis; shown instead of the flat sticker when present.
	vfx: string?,
	-- Common, Rare, Epic or Legendary: sets its odds and duplicate Medals in the universal crates.
	tier: string,
	-- Everyone has it; every other sticker is owned through OwnedStickers, won from the universal crates.
	free: boolean?,
}

local StickerConfig = {}

StickerConfig.Cooldown = 4
StickerConfig.ShowSeconds = 2.5

StickerConfig.Pop = {
	Size = 56,
	StudsOffsetY = 20,
	FloatStuds = 4,
	-- The emoji effect rises this many of its own heights over the show, and pops this far past full size.
	FloatSizes = 0.5,
	Overshoot = 1.2,
	PopSeconds = 0.3,
	FadeSeconds = 0.5,
	DimTransparency = 0.6,
	Sound = "Notification",
	-- Sticker sounds stay quieter than gameplay cues; scaled further by the Emoji Volume setting.
	Volume = 0.4,
}

StickerConfig.List = {
	{
		id = "Sticker1",
		tier = "Epic",
		name = "Evil Grin",
		blurb = "Mwahaha! Let them know you have a sneaky plan.",
		image = "rbxassetid://110889130932411#8,8",
		sound = "Sticker_EvilLaugh",
		vfx = "devil",
	},
	{
		id = "Sticker2",
		tier = "Rare",
		name = "Fuming",
		blurb = "Steam out of your ears. Save it for a cheap shot.",
		image = "rbxassetid://110889130932411#520,8",
		sound = "Sticker_Angry",
		vfx = "angry",
	},
	{
		id = "Sticker3",
		tier = "Common",
		name = "Blown Kiss",
		blurb = "Mwah! A little love before the shell lands.",
		image = "rbxassetid://110889130932411#776,8",
		sound = "Sticker_HeartKiss",
		vfx = "heart",
	},
	{
		id = "Sticker4",
		tier = "Rare",
		name = "Bruh",
		blurb = "For a shot so bad it was dead on arrival.",
		image = "rbxassetid://110889130932411#8,264",
		sound = "Sticker_SkullBruh",
		vfx = "skul",
	},
	{
		id = "Sticker5",
		tier = "Common",
		free = true,
		name = "Crying Laughing",
		blurb = "Tears of joy after a perfect hit.",
		image = "rbxassetid://110889130932411#264,264",
		sound = "Sticker_LoudLaugh",
		vfx = "joy",
	},
	{
		id = "Sticker6",
		tier = "Common",
		free = true,
		name = "Too Cool",
		blurb = "Deal with it. Nothing rattles you.",
		image = "rbxassetid://110889130932411#520,264",
		sound = "Sticker_Sunglasses",
		vfx = "glasses",
	},
	{
		id = "Sticker7",
		tier = "Common",
		free = true,
		name = "Big Sob",
		blurb = "Lost your tank? Let it all out.",
		image = "rbxassetid://110889130932411#776,264",
		sound = "Sticker_Crying",
		vfx = "sob",
	},
	{
		id = "Sticker8",
		tier = "Rare",
		name = "Snooze",
		blurb = "Wake me up when it's my turn.",
		image = "rbxassetid://110889130932411#8,520",
		sound = "Sticker_Sleepy",
		vfx = "zzz",
	},
	{
		id = "Sticker9",
		tier = "Epic",
		name = "Clown Shot",
		blurb = "Honk honk! For a shot that missed by a mile.",
		image = "rbxassetid://110889130932411#264,520",
		sound = "Sticker_Clown",
		vfx = "clown",
	},
	{
		id = "Sticker10",
		tier = "Legendary",
		name = "Jaw Drop",
		blurb = "Did that really just happen?!",
		image = "rbxassetid://110889130932411#264,8",
		sound = "Sticker_Shocked",
		vfx = "SCREAM",
	},
} :: { Sticker }

function StickerConfig.Get(id: string): Sticker?
	for _, sticker in StickerConfig.List do
		if sticker.id == id then
			return sticker
		end
	end
	return nil
end

return StickerConfig
