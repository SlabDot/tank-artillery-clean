--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CharacterAnims = require(ReplicatedStorage.Shared.Config.CharacterAnims)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)

local player = Players.LocalPlayer

-- Stock Animate scales locomotion clips by humanoid speed / 16, which reads as sped-up at our walk speed.
local MAX_ANIM_SPEED: number = (GameConfig.Movement and GameConfig.Movement.PlayerAnimMaxSpeed) or 1.4

local LOCO_IDS: { [string]: boolean } = {}
do
	local ids = { CharacterAnims.Walk, CharacterAnims.WalkSlow, CharacterAnims.Run }
	for _, id in ipairs(CharacterAnims.RunVariants or {}) do
		table.insert(ids, id)
	end
	for _, id in ipairs(ids) do
		if type(id) == "string" and id ~= "" then LOCO_IDS[id] = true end
	end
end

local watched: { [AnimationTrack]: true } = {}

local function clampWatched()
	for track in pairs(watched) do
		if not track.IsPlaying then
			watched[track] = nil
		elseif track.Speed > MAX_ANIM_SPEED then
			track:AdjustSpeed(MAX_ANIM_SPEED)
		end
	end
end

RunService.Heartbeat:Connect(clampWatched)

local function watchAnimator(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) then return end
	local animator = humanoid:FindFirstChildOfClass("Animator") or humanoid:WaitForChild("Animator", 10)
	if not (animator and animator:IsA("Animator")) then return end

	animator.AnimationPlayed:Connect(function(track)
		local anim = track.Animation
		if not (anim and LOCO_IDS[anim.AnimationId]) then return end
		-- Animate calls Play() and THEN AdjustSpeed(), so clamping here would be
		-- overwritten. Heartbeat picks it up on the next frame instead.
		watched[track] = true
		track.Stopped:Connect(function()
			watched[track] = nil
		end)
	end)
end

-- Both stock idle takes get the custom idle, or the occasional Animation2 flickers back to a stock pose.
local function animMap(): { [string]: { [string]: string } }
	return {
		idle = { Animation1 = CharacterAnims.Idle, Animation2 = CharacterAnims.Idle },
		walk = { WalkAnim = CharacterAnims.Walk },
		run  = { RunAnim = CharacterAnims.Run },
		jump = { JumpAnim = CharacterAnims.Jump },
	}
end

local function applyTo(character: Model)
	local animate = character:FindFirstChild("Animate")
	if not animate then
		animate = character:WaitForChild("Animate", 10)
	end
	if not (animate and animate:IsA("LuaSourceContainer")) then
		warn("[CharacterAnimsController] no Animate script on the character; custom locomotion not applied")
		return
	end

	local changed = 0
	for groupName, clips in pairs(animMap()) do
		local group = animate:FindFirstChild(groupName)
		if group then
			for childName, id in pairs(clips) do
				local anim = group:FindFirstChild(childName)
				if anim and anim:IsA("Animation") and id and id ~= "" then
					if anim.AnimationId ~= id then
						anim.AnimationId = id
						changed += 1
					end
				end
			end
		end
	end

	if changed == 0 then return end

	-- Stock Animate caches its tracks at startup; toggling Disabled forces it to re-read the ids.
	pcall(function()
		(animate :: any).Disabled = true
		task.defer(function()
			if animate.Parent then (animate :: any).Disabled = false end
		end)
	end)
end

local CharacterAnimsController = {}

function CharacterAnimsController:Init() end

function CharacterAnimsController:Start()
	player.CharacterAdded:Connect(function(character)
		table.clear(watched)
		task.spawn(watchAnimator, character)
		task.spawn(applyTo, character)
	end)
	if player.Character then
		task.spawn(watchAnimator, player.Character)
		task.spawn(applyTo, player.Character)
	end
end

return CharacterAnimsController
