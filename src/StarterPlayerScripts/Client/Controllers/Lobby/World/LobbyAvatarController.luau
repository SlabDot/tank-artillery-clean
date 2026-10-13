--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Maps = require("@game/ReplicatedStorage/Shared/Util/Match/Maps")
local LobbyRig = require("./LobbyRig")

local VIEW_NAME = "PlayerAvatarView"
local IDLE = LobbyRig.Idle
local WAVE = LobbyRig.Wave
local CHEER = LobbyRig.Cheer
local POINT = LobbyRig.Point
local LAUGH = LobbyRig.Laugh
local LOOK_AROUND = LobbyRig.LookAround
-- Now and then the avatar does one of these beside the tank; mostly it just idles.
local GESTURES = { WAVE, CHEER, POINT, LAUGH, LOOK_AROUND, LOOK_AROUND }
local GESTURE_GAP_MIN = 18
local GESTURE_GAP_MAX = 35
local FADE_SECONDS = 0.25
local LOADING_ATTRIBUTE = "LoadingScreenDone"
local SKIN_ATTRIBUTE = "SkinId"
-- The avatar waves this long after the loading screen opens on the lobby, once the HUD has slid in.
local WAVE_DELAY = 1.2

local LobbyAvatarController = {}

local janitor = Janitor.new()
local tracks: { [string]: AnimationTrack } = {}
local gesture: AnimationTrack? = nil

local function awaitMarker(): BasePart
	local found = Maps.LobbyPlayerAvatar()
	while not found do
		Workspace.DescendantAdded:Wait()
		found = Maps.LobbyPlayerAvatar()
	end
	return found :: BasePart
end

-- One gesture at a time, blended over the idle; a new one cuts the last short.
local function perform(id: string)
	local track = tracks[id]
	if not track then
		return
	end
	local current = gesture
	if current and current ~= track then
		current:Stop(FADE_SECONDS)
	end
	gesture = track
	track:Play(FADE_SECONDS)
end

local function busy(): boolean
	local current = gesture
	return current ~= nil and current.IsPlaying
end

local function revealed(): boolean
	return Players.LocalPlayer:GetAttribute(LOADING_ATTRIBUTE) == true
end

function LobbyAvatarController:Init() end

function LobbyAvatarController:Start()
	local spot = awaitMarker()
	spot.Transparency = 1
	local rig, humanoid = LobbyRig.Build(Players.LocalPlayer.UserId, spot, VIEW_NAME)
	if not rig or not humanoid then
		return
	end
	janitor:Add(rig, "Destroy")
	local animator = LobbyRig.Animator(humanoid)
	local idle = LobbyRig.Load(animator, IDLE, Enum.AnimationPriority.Idle)
	if idle then
		idle.Looped = true
		idle:Play()
	end
	for _, id in { WAVE, CHEER, POINT, LAUGH, LOOK_AROUND } do
		local track = LobbyRig.Load(animator, id, Enum.AnimationPriority.Action)
		if track then
			track.Looped = false
			tracks[id] = track
		end
	end

	local player = Players.LocalPlayer
	local greeted = false
	local function greet()
		if not greeted and revealed() then
			greeted = true
			task.delay(WAVE_DELAY, perform, WAVE)
		end
	end
	janitor:Add(player:GetAttributeChangedSignal(LOADING_ATTRIBUTE):Connect(greet), "Disconnect")
	greet()
	-- A newly equipped tank gets a cheer.
	janitor:Add(player:GetAttributeChangedSignal(SKIN_ATTRIBUTE):Connect(function()
		if revealed() then
			perform(CHEER)
		end
	end), "Disconnect")
	janitor:Add(task.spawn(function()
		while true do
			task.wait(GESTURE_GAP_MIN + math.random() * (GESTURE_GAP_MAX - GESTURE_GAP_MIN))
			if revealed() and not busy() and LobbyRig.ClaimGesture() then
				perform(GESTURES[math.random(#GESTURES)])
			end
		end
	end), true)
end

return LobbyAvatarController
