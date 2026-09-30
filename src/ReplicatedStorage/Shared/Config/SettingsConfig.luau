--!strict
-- Panel order. The profile defaults, the server's accepted keys and the panel rows all come
-- from this list, so a new setting is a row here and nothing else.

export type Setting = {
	key: string,
	name: string,
	blurb: string,
	default: boolean,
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
		blurb = "Footsteps, doors, Joe and every other sound cue.",
		default = true,
	},
	{
		key = "VFX",
		name = "Visual Effects",
		blurb = "Particles, confetti and camera shake.",
		default = true,
	},
	{
		key = "Graphics",
		name = "High Graphics",
		blurb = "Turn off for low detail visuals on weaker devices.",
		default = true,
	},
}

local byKey: { [string]: Setting } = {}
for _, setting in Settings do
	byKey[setting.key] = setting
end

local SettingsConfig = {
	Settings = Settings,
}

function SettingsConfig.Get(key: string): Setting?
	return byKey[key]
end

function SettingsConfig.Defaults(): { [string]: boolean }
	local defaults: { [string]: boolean } = {}
	for _, setting in Settings do
		defaults[setting.key] = setting.default
	end
	return defaults
end

return SettingsConfig
