--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Maps = require(ReplicatedStorage.Shared.Util.Match.Maps)

local VIEW_NAME = "PlayerAvatarView"
-- Roblox's stock R15 animations; an avatar's own animation packs are package ids the client cannot load.
local IDLE = "rbxassetid://507766388"
local WAVE = "rbxassetid://507770239"
local CHEER = "rbxassetid://507770677"
local POINT = "rbxassetid://507770453"
local LAUGH = "rbxassetid://507770818"
local LOOK_AROUND = "rbxassetid://507766666"
-- Every so often the avatar does one of these beside the tank, waving most of all.
local GESTURES = { WAVE, WAVE, WAVE, CHEER, POINT, LAUGH, LOOK_AROUND }
local GESTURE_GAP_MIN = 5
local GESTURE_GAP_MAX = 9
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

local function load(animator: Animator, id: string, priority: Enum.AnimationPriority): AnimationTrack?
	local animation = Instance.new("Animation")
	animation.AnimationId = id
	local ok, track = pcall(animator.LoadAnimation, animator, animation)
	if not ok then
		warn(`[LobbyAvatarController] could not load {id}: {track}`)
		return nil
	end
	track.Priority = priority
	return track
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

-- The lobby spawns no character (it is all camera), so the avatar is built locally from your outfit; every player
-- sees only their own, beside their own tank.
local function build(spot: BasePart): (Model?, Humanoid?)
	local player = Players.LocalPlayer
	-- Test players in Studio have negative ids, which have no outfit.
	local found, description = pcall(Players.GetHumanoidDescriptionFromUserId, Players, math.max(player.UserId, 1))
	if not found then
		description = Instance.new("HumanoidDescription")
	end
	local made, rig = pcall(Players.CreateHumanoidModelFromDescription, Players, description, Enum.HumanoidRigType.R15)
	if not made then
		warn(`[LobbyAvatarController] could not build the avatar: {rig}`)
		return nil, nil
	end
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	local root = rig:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		rig:Destroy()
		return nil, nil
	end
	rig.Name = VIEW_NAME
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.PlatformStand = true
	for _, part in rig:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end
	-- An anchored root holds it on its spot; the limbs still follow the animations through their joints.
	root.Anchored = true
	local hip = humanoid.HipHeight + root.Size.Y / 2
	rig:PivotTo(spot.CFrame * CFrame.new(0, -spot.Size.Y / 2 + hip, 0))
	rig.Parent = Workspace
	return rig, humanoid
end

local function revealed(): boolean
	return Players.LocalPlayer:GetAttribute(LOADING_ATTRIBUTE) == true
end

function LobbyAvatarController:Init() end

function LobbyAvatarController:Start()
	local spot = awaitMarker()
	spot.Transparency = 1
	local rig, humanoid = build(spot)
	if not rig or not humanoid then
		return
	end
	janitor:Add(rig, "Destroy")
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local idle = load(animator, IDLE, Enum.AnimationPriority.Idle)
	if idle then
		idle.Looped = true
		idle:Play()
	end
	for _, id in { WAVE, CHEER, POINT, LAUGH, LOOK_AROUND } do
		local track = load(animator, id, Enum.AnimationPriority.Action)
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
			if revealed() and not busy() then
				perform(GESTURES[math.random(#GESTURES)])
			end
		end
	end), true)
end

return LobbyAvatarController
