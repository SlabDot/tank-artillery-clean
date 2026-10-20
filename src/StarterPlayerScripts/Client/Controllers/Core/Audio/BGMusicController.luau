--!strict
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local SettingsConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SettingsConfig")
local SoundMixConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SoundMixConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ArenaContext = require("../../Arena/View/ArenaContext")

-- Each Sound in SoundService.Bgmusic names its playlist in this attribute; one without it plays in the lobby.
local SCENE_ATTRIBUTE = "Scene"
local LOBBY_SCENE = "Lobby"
local BATTLE_SCENE = "Battle"
local SCENE_POLL_SECONDS = 0.25
local LOAD_TIMEOUT = 10
local SWITCH_FADE = TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)

local BGMusicController = {}

local log = Log.new("BGMusicController")

local player = Players.LocalPlayer

local duckValue = Instance.new("NumberValue")
duckValue.Value = 1
local duckTween: Tween? = nil
local duckToken = 0

local function reportMusic(name: string?)
	local mgr = Loader.SFXController
	if mgr and typeof(mgr.SetMusic) == "function" then
		pcall(function() mgr:SetMusic(name) end)
	end
end
local function reportAmbience(name: string, on: boolean)
	local mgr = Loader.SFXController
	if mgr and typeof(mgr.SetAmbience) == "function" then
		pcall(function() mgr:SetAmbience(name, on) end)
	end
end

local function currentScene(): string
	return if ArenaContext.inArena then BATTLE_SCENE else LOBBY_SCENE
end

local function shuffle(list: { Sound })
	for i = #list, 2, -1 do
		local j = math.random(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

-- Dips the music under a big boom, holds, then eases it back; another boom while ducked restarts the hold.
function BGMusicController:Duck()
	duckToken += 1
	local token = duckToken
	if duckTween then
		duckTween:Cancel()
	end
	duckValue.Value = SoundMixConfig.MusicDuck
	task.delay(SoundMixConfig.MusicDuckHold, function()
		if token ~= duckToken then
			return
		end
		local info = TweenInfo.new(SoundMixConfig.MusicDuckRelease, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		local tween = TweenService:Create(duckValue, info, { Value = 1 })
		duckTween = tween
		tween:Play()
	end)
end

function BGMusicController:Init() end

function BGMusicController:Start()
	local folder = SoundService:WaitForChild("Bgmusic", 30)
	if not folder then
		log:WarnOnce("Bgmusic", "SoundService.Bgmusic did not appear within 30s; there is no background music")
		return
	end

	local songs: { Sound } = {}
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("Sound") then
			table.insert(songs, child)
		end
	end
	if #songs == 0 then
		log:WarnOnce("songs", "SoundService.Bgmusic has no Sound children; there is no background music")
		return
	end

	local musicValue: BoolValue? = nil
	local settingsFolder: Instance? = nil
	do
		-- Event-driven, no 30s give-up: a slow load binds the toggle late, not never.
		local playerData = ClientReady.GetPlayerData()
		settingsFolder = playerData and playerData:WaitForChild("Settings", 10)
		local value = settingsFolder and settingsFolder:WaitForChild("Music", 10)
		if value and value:IsA("BoolValue") then
			musicValue = value
		end
	end

	local musicGroup = Instance.new("SoundGroup")
	musicGroup.Name = "MusicGroup"
	musicGroup.Parent = SoundService
	for _, song in songs do
		song.SoundGroup = musicGroup
	end
	do
		local volumes: { [string]: NumberValue } = {}
		local function applyVolume()
			local function fraction(key: string): number
				local value = volumes[key]
				return SettingsConfig.VolumeFraction(key, value and value.Value)
			end
			musicGroup.Volume = fraction("MasterVolume")
				* fraction("MusicVolume")
				* SoundMixConfig.MusicHeadroom
				* duckValue.Value
		end
		duckValue.Changed:Connect(applyVolume)
		for _, key in { "MasterVolume", "MusicVolume" } do
			local value = settingsFolder and settingsFolder:FindFirstChild(key)
			if value and value:IsA("NumberValue") then
				volumes[key] = value
				value:GetPropertyChangedSignal("Value"):Connect(applyVolume)
			end
		end
		applyVolume()
	end

	local function musicOn(): boolean
		return musicValue == nil or musicValue.Value == true
	end

	do
		local ocean = Instance.new("Sound")
		ocean.Name = "OceanAmbience"
		ocean.SoundId = "rbxassetid://78025480791776"
		ocean.Looped = true
		ocean.Volume = SoundMixConfig.OceanVolume
		ocean.SoundGroup = musicGroup
		ocean.Parent = SoundService
		ocean:Play()
		local function applyOcean()
			if musicOn() then ocean:Resume() else ocean:Pause() end
			reportAmbience("OceanAmbience", musicOn())
		end
		applyOcean()
		if musicValue then
			musicValue:GetPropertyChangedSignal("Value"):Connect(applyOcean)
		end
	end

	local currentSong: Sound? = nil

	if musicValue then
		musicValue:GetPropertyChangedSignal("Value"):Connect(function()
			if not currentSong then return end
			if musicOn() then
				currentSong:Resume()
				reportMusic(currentSong.Name)
			else
				currentSong:Pause()
				reportMusic(nil)
			end
		end)
	end

	local playlists: { [string]: { Sound } } = {}
	local baseVolume: { [Sound]: number } = {}
	for _, song in songs do
		local scene = song:GetAttribute(SCENE_ATTRIBUTE)
		local key = if type(scene) == "string" then scene else LOBBY_SCENE
		playlists[key] = playlists[key] or {}
		table.insert(playlists[key], song)
		baseVolume[song] = song.Volume
	end

	-- Plays `song` until it ends or the scene changes, which fades it out so the other playlist takes over.
	local function playUntilDone(song: Sound, scene: string)
		currentSong = song
		song.Looped = false
		song.Volume = baseVolume[song]
		song:Play()
		reportMusic(musicOn() and song.Name or nil)
		-- Ended never fires while paused, so a song paused by the music toggle waits here until it is back on.
		if not musicOn() then
			song:Pause()
		end
		local ended = false
		local connection = song.Ended:Connect(function()
			ended = true
		end)
		local started = os.clock()
		local skipped = false
		while not ended and currentScene() == scene do
			task.wait(SCENE_POLL_SECONDS)
			-- The join's download crowds the song out, so its load time only counts once the loading screen is gone,
			-- and not while the music is switched off.
			if player:GetAttribute("LoadingScreenDone") ~= true or not musicOn() then
				started = os.clock()
			end
			-- A song that never loads never ends either: skip it rather than sit in silence.
			if os.clock() - started > LOAD_TIMEOUT and (not song.IsLoaded or song.TimeLength == 0) then
				log:Info(
					"song %s (%s) did not load within %ds; skipping to the next song",
					song.Name,
					song.SoundId,
					LOAD_TIMEOUT
				)
				ended = true
				skipped = true
			end
		end
		connection:Disconnect()
		if skipped then
			-- Still playing, so it would start over the next song once it loads.
			song:Stop()
		elseif not ended then
			local fade = TweenService:Create(song, SWITCH_FADE, { Volume = 0 })
			fade:Play()
			fade.Completed:Wait()
			song:Stop()
		end
	end

	task.spawn(function()
		while true do
			local scene = currentScene()
			local list = playlists[scene] or playlists[LOBBY_SCENE] or songs
			shuffle(list)
			for _, song in list do
				playUntilDone(song, scene)
				if currentScene() ~= scene then
					break
				end
			end
		end
	end)
end

return BGMusicController
