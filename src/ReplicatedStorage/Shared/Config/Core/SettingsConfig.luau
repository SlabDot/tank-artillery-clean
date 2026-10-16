--!strict
-- Panel order. The profile defaults, the server's accepted keys and the panel rows all come
-- from these lists, so a new setting is a row here and nothing else.

export type Setting = {
	key: string,
	name: string,
	blurb: string,
	default: boolean,
}

export type Volume = {
	key: string,
	name: string,
	default: number,
}

local Settings: { Setting } = {
	{
		key = "Music",
		name = "Music",
		blurb = "Background music and ambience while you play.",
		default = true,
	},
	{
		key = "SFX",
		name = "Sound Effects",
		blurb = "Cannon fire, blasts and every other sound cue.",
		default = true,
	},
	{
		key = "Stickers",
		name = "Stickers",
		blurb = "Show stickers other players send in a match, with their sounds.",
		default = true,
	},
	{
		key = "VFX",
		name = "Visual Effects",
		blurb = "Particles, confetti and camera shake.",
		default = true,
	},
	{
		key = "PartyInvites",
		name = "Party Invites",
		blurb = "Let other players invite you to their party.",
		default = true,
	},
	{
		key = "FriendsOnlyInvites",
		name = "Friends-Only Invites",
		blurb = "Only your Roblox friends can invite you to a party.",
		default = false,
	},
	{
		key = "Graphics",
		name = "High Graphics",
		blurb = "Turn off for low detail visuals on weaker devices.",
		default = true,
	},
}

local Volumes: { Volume } = {
	{ key = "MasterVolume", name = "Master Volume", default = 80 },
	{ key = "MusicVolume", name = "Music Volume", default = 50 },
	{ key = "SfxVolume", name = "SFX Volume", default = 80 },
	{ key = "EmojiVolume", name = "Emoji Volume", default = 80 },
}

local byKey: { [string]: Setting } = {}
for _, setting in Settings do
	byKey[setting.key] = setting
end

local volumeByKey: { [string]: Volume } = {}
for _, volume in Volumes do
	volumeByKey[volume.key] = volume
end

local SettingsConfig = {
	Settings = Settings,
	Volumes = Volumes,
	VolumeMin = 0,
	VolumeMax = 100,
	WriteGapSeconds = 0.1,
	DragSendSeconds = 0.2,
}

function SettingsConfig.Get(key: string): Setting?
	return byKey[key]
end

function SettingsConfig.GetVolume(key: string): Volume?
	return volumeByKey[key]
end

function SettingsConfig.ClampVolume(value: number): number
	return math.clamp(math.round(value), SettingsConfig.VolumeMin, SettingsConfig.VolumeMax)
end

-- 0..1 multiplier for a volume key; `value` is the mirrored number, or nil before it replicates.
function SettingsConfig.VolumeFraction(key: string, value: number?): number
	local volume = volumeByKey[key]
	local raw = value or (volume and volume.default) or SettingsConfig.VolumeMax
	return SettingsConfig.ClampVolume(raw) / SettingsConfig.VolumeMax
end

function SettingsConfig.Defaults(): { [string]: boolean | number }
	local defaults: { [string]: boolean | number } = {}
	for _, setting in Settings do
		defaults[setting.key] = setting.default
	end
	for _, volume in Volumes do
		defaults[volume.key] = volume.default
	end
	return defaults
end

return SettingsConfig
