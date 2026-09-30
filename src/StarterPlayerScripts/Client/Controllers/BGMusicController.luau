--!strict
local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)

local BGMusicController = {}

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

local function shuffle(list: { Sound })
	for i = #list, 2, -1 do
		local j = math.random(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

function BGMusicController:Init() end

function BGMusicController:Start()
	local folder = SoundService:WaitForChild("Bgmusic", 30)
	if not folder then
		warn("[BGMusicController] SoundService.Bgmusic not found")
		return
	end

	local songs: { Sound } = {}
	for _, child in ipairs(folder:GetChildren()) do
		if child:IsA("Sound") then
			table.insert(songs, child)
		end
	end
	if #songs == 0 then
		warn("[BGMusicController] No songs found in Bgmusic folder")
		return
	end

	local musicValue: BoolValue? = nil
	do
		-- Event-driven, no 30s give-up: a slow load binds the toggle late, not never.
		local playerData = ClientReady.GetPlayerData()
		local settingsFolder = playerData and playerData:WaitForChild("Settings", 10)
		local value = settingsFolder and settingsFolder:WaitForChild("Music", 10)
		if value and value:IsA("BoolValue") then
			musicValue = value
		end
	end

	local function musicOn(): boolean
		return musicValue == nil or musicValue.Value == true
	end

	do
		local ocean = Instance.new("Sound")
		ocean.Name = "OceanAmbience"
		ocean.SoundId = "rbxassetid://78025480791776"
		ocean.Looped = true
		ocean.Volume = 0.18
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

	task.spawn(function()
		while true do
			shuffle(songs)
			for _, song in ipairs(songs) do
				currentSong = song
				song.Looped = false
				song:Play()
				reportMusic(musicOn() and song.Name or nil)
				-- Ended never fires while paused, so Ended:Wait() below waits for music to be toggled back on.
				if not musicOn() then
					song:Pause()
				end
				song.Ended:Wait()
			end
		end
	end)
end

return BGMusicController
