--!strict
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local WeaponSoundConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponSoundConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")

local ArenaState = Packet("ArenaState")
local TankUpdate = Packet("TankUpdate")

-- Weapon art that otherwise loads on first use (Assets/<folder>), which hitched a player's first shot of each weapon.
-- Tank models are left out: the arena loads them while the doors are closed, and they hold Animations, whose clip
-- data PreloadAsync would pull into memory at join.
local ASSET_FOLDERS = { "WeaponModels", "ShellFx", "ImpactFx", "WeaponFx", "ExplosionFx", "Emojis" }
local SOUND_FOLDER = "SoundEffects"
local LOADING_WAIT = 30
local START_DELAY = 3
-- A few items per call, with a pause between, so the background fetch never stalls the lobby.
local BATCH_SIZE = 12
local BATCH_GAP = 0.15

local PreloadController = {}

-- Weapons already fetched on their own, so a weapon is fetched at most once however often it is dealt.
local fetched: { [string]: boolean } = {}

local function collect(): { Instance }
	local list: { Instance } = {}
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	for _, name in ASSET_FOLDERS do
		local folder = assets and assets:FindFirstChild(name)
		if folder then
			for _, item in folder:GetChildren() do
				table.insert(list, item)
			end
		end
	end
	local sounds = SoundService:FindFirstChild(SOUND_FOLDER)
	if sounds then
		for _, sound in sounds:GetDescendants() do
			if sound:IsA("Sound") then
				table.insert(list, sound)
			end
		end
	end
	return list
end

local function preload(list: { Instance })
	for first = 1, #list, BATCH_SIZE do
		local batch = table.move(list, first, math.min(first + BATCH_SIZE - 1, #list), 1, {})
		pcall(ContentProvider.PreloadAsync, ContentProvider, batch)
		task.wait(BATCH_GAP)
	end
end

local function soundNames(weaponId: string): { string }
	local sound = WeaponSoundConfig.Weapons[weaponId]
	local names: { string } = {}
	if not sound then
		return names
	end
	for _, key in { "fire", "impact", "layer", "incoming" } do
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

-- One weapon's art and sounds, right away: as soon as it is in any tank's hand (the player's or an enemy's), before
-- anyone fires it.
function PreloadController:Weapon(weaponId: string)
	if fetched[weaponId] then
		return
	end
	fetched[weaponId] = true
	local list: { Instance } = {}
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	for _, name in ASSET_FOLDERS do
		local folder = assets and assets:FindFirstChild(name)
		local item = folder and folder:FindFirstChild(weaponId)
		if item then
			table.insert(list, item)
		end
	end
	local sounds = SoundService:FindFirstChild(SOUND_FOLDER)
	for _, name in soundNames(weaponId) do
		local sound = sounds and sounds:FindFirstChild(name)
		if sound then
			table.insert(list, sound)
		end
	end
	if #list > 0 then
		task.spawn(pcall, ContentProvider.PreloadAsync, ContentProvider, list)
	end
end

local function fromTanks(rows: any)
	for _, row in if type(rows) == "table" then rows else {} do
		local ammo = if type(row) == "table" then row.ammo else nil
		for weaponId in if type(ammo) == "table" then ammo else {} do
			if type(weaponId) == "string" then
				PreloadController:Weapon(weaponId)
			end
		end
	end
end

function PreloadController:Init() end

function PreloadController:Start()
	ArenaState.OnClientEvent:Connect(function(data: any)
		fromTanks(if type(data) == "table" then data.tanks else nil)
	end)
	TankUpdate.OnClientEvent:Connect(function(data: any)
		fromTanks({ data })
	end)
	task.spawn(function()
		ClientReady.WaitForLoadingDone(LOADING_WAIT)
		task.wait(START_DELAY)
		preload(collect())
	end)
end

return PreloadController
