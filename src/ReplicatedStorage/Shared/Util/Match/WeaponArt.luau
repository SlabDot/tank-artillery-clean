--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local WeaponSoundConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponSoundConfig")

local SOUND_FOLDER = "SoundEffects"
local SOUND_KEYS = { "fire", "impact", "layer", "incoming" }

local WeaponArt = {}

-- Assets/<folder> art that otherwise loads on a weapon's first use, named "<weaponId>" or "<weaponId>_<part>".
WeaponArt.Folders = { "WeaponModels", "ShellFx", "ImpactFx", "WeaponFx", "ExplosionFx", "Emojis" }

local function soundNames(weaponId: string): { string }
	local sound = WeaponSoundConfig.Weapons[weaponId]
	local names: { string } = {}
	if not sound then
		return names
	end
	for _, key in SOUND_KEYS do
		local name = (sound :: any)[key]
		if type(name) == "string" then
			table.insert(names, name)
		end
	end
	for _, cue in (sound :: any).cues or {} do
		if type(cue) == "table" and type(cue.sound) == "string" then
			table.insert(names, cue.sound)
		end
	end
	return names
end

-- One weapon's models, effects and sounds, ready for ContentProvider:PreloadAsync.
function WeaponArt.List(weaponId: string): { Instance }
	local list: { Instance } = {}
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local prefix = `{weaponId}_`
	for _, name in WeaponArt.Folders do
		local folder = assets and assets:FindFirstChild(name)
		for _, item in if folder then folder:GetChildren() else {} do
			if item.Name == weaponId or string.sub(item.Name, 1, #prefix) == prefix then
				table.insert(list, item)
			end
		end
	end
	local sounds = SoundService:FindFirstChild(SOUND_FOLDER)
	for _, name in soundNames(weaponId) do
		local sound = sounds and sounds:FindFirstChild(name)
		if sound then
			table.insert(list, sound)
		end
	end
	return list
end

return WeaponArt
