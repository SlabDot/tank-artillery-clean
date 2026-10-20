--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local LobbyRig = {}

local log = Log.new("LobbyRig")

-- Roblox's stock R15 animations; an avatar's own animation packs are package ids the client cannot load.
LobbyRig.Idle = "rbxassetid://507766388"
LobbyRig.Wave = "rbxassetid://507770239"
LobbyRig.Cheer = "rbxassetid://507770677"
LobbyRig.Point = "rbxassetid://507770453"
LobbyRig.Laugh = "rbxassetid://507770818"
LobbyRig.LookAround = "rbxassetid://507766666"

-- Every lobby avatar (yours and your party's) shares one turn to gesture, so two never wave at once and the lobby
-- stays calm: after a gesture nobody else starts one for this long.
local SHARED_GESTURE_GAP = 7
local nextGestureAt = 0

-- The lobby spawns no character (it is all camera), so avatars are built locally from each player's outfit and
-- stood on `spot`: its bottom face is the ground, its front face the way the avatar looks. Yields on web calls.
function LobbyRig.Build(userId: number, spot: BasePart, name: string): (Model?, Humanoid?)
	-- Test players in Studio have negative ids, which have no outfit.
	local found, description = pcall(Players.GetHumanoidDescriptionFromUserId, Players, math.max(userId, 1))
	if not found then
		description = Instance.new("HumanoidDescription")
	end
	local made, rig = pcall(Players.CreateHumanoidModelFromDescription, Players, description, Enum.HumanoidRigType.R15)
	if not made then
		log:Warn("CreateHumanoidModelFromDescription failed: %s; that lobby avatar rig is not built", tostring(rig))
		return nil, nil
	end
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	local root = rig:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		rig:Destroy()
		return nil, nil
	end
	rig.Name = name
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

-- True when it is this avatar's turn to gesture (and takes the turn); false while another avatar's is still running.
function LobbyRig.ClaimGesture(): boolean
	local now = os.clock()
	if now < nextGestureAt then
		return false
	end
	nextGestureAt = now + SHARED_GESTURE_GAP
	return true
end

function LobbyRig.Animator(humanoid: Humanoid): Animator
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	return animator
end

function LobbyRig.Load(animator: Animator, id: string, priority: Enum.AnimationPriority): AnimationTrack?
	local animation = Instance.new("Animation")
	animation.AnimationId = id
	local ok, track = pcall(animator.LoadAnimation, animator, animation)
	if not ok then
		log:WarnOnce(id, "LoadAnimation(%s) failed: %s; that animation does not play", id, tostring(track))
		return nil
	end
	track.Priority = priority
	return track
end

return LobbyRig
