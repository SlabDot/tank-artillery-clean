--!optimize 2

-- <- Roblox Services -> --

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

-- <- Modules -> --

local Replication = require(script.Parent.Replication)

-- <- Private Methods -> --

local function waitWhileActive(duration, isActive)
	local deadline = os.clock() + duration
	while os.clock() < deadline do
		if not isActive() then
			return false
		end
		task.wait(math.min(0.05, math.max(deadline - os.clock(), 0)))
	end
	return isActive()
end

local function resolveTarget(target)
	if not target or not target.player or not target.character then
		return nil
	end

	local player = target.player
	local character = target.character
	if player.Parent ~= Players or player.Character ~= character or not character.Parent then
		return nil
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not rootPart
		or not rootPart:IsA("BasePart")
		or not humanoid
		or humanoid.Health <= 0
	then
		return nil
	end

	return player, character, rootPart, humanoid
end

-- <- Public Methods -> --

local Jumpscare = {}

function Jumpscare.Run(context, target, isActive)
	if not isActive() then
		return false
	end
	local player, character, targetRoot, targetHumanoid = resolveTarget(target)
	if not player then
		return false
	end

	local joeAnchored = context.rootPart.Anchored
	local turnTween = nil
	local joeWalkSpeed = context.humanoid.WalkSpeed
	local joeAutoRotate = context.humanoid.AutoRotate
	local targetWalkSpeed = targetHumanoid.WalkSpeed
	local targetJumpPower = targetHumanoid.JumpPower
	local targetJumpHeight = targetHumanoid.JumpHeight
	local targetAutoRotate = targetHumanoid.AutoRotate
	local targetAnchored = targetRoot.Anchored

	local function targetIsCurrent()
		return isActive()
			and player.Parent == Players
			and player.Character == character
			and character.Parent ~= nil
			and targetRoot.Parent ~= nil
			and targetHumanoid.Parent ~= nil
			and targetHumanoid.Health > 0
	end

	local function cleanup()
		if turnTween then
			turnTween:Cancel()
		end
		if context.rootPart and context.rootPart.Parent then
			context.rootPart.Anchored = joeAnchored
			context.rootPart.AssemblyLinearVelocity = Vector3.zero
			context.rootPart.AssemblyAngularVelocity = Vector3.zero
		end

		if context.humanoid and context.humanoid.Parent then
			context.humanoid.WalkSpeed = joeWalkSpeed
			context.humanoid.AutoRotate = joeAutoRotate
		end

		if targetRoot.Parent then
			targetRoot.Anchored = targetAnchored
		end

		if player.Character == character
			and character.Parent
			and targetHumanoid.Parent
			and targetHumanoid.Health > 0
		then
			targetHumanoid.WalkSpeed = targetWalkSpeed
			targetHumanoid.JumpPower = targetJumpPower
			targetHumanoid.JumpHeight = targetJumpHeight
			targetHumanoid.AutoRotate = targetAutoRotate
		end
	end

	local succeeded, completed = xpcall(function()
		context.navigation:Cancel()
		context.humanoid:MoveTo(context.rootPart.Position)
		context.humanoid.WalkSpeed = 0
		context.humanoid.AutoRotate = false

		local offset = targetRoot.Position - context.rootPart.Position
		local direction = Vector3.new(offset.X, 0, offset.Z)
		if direction.Magnitude > 0.1 then
			turnTween = TweenService:Create(
				context.rootPart,
				TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{
					CFrame = CFrame.new(
						context.rootPart.Position,
						context.rootPart.Position + direction
					),
				}
			)
			turnTween:Play()
		end

		targetHumanoid.WalkSpeed = 0
		targetHumanoid.JumpPower = 0
		targetHumanoid.JumpHeight = 0
		targetHumanoid.AutoRotate = false
		targetRoot.Anchored = true

		context.mainRemote:FireClient(player, "joe/jumpscare", {
			character = character,
			startedAt = workspace:GetServerTimeNow(),
		})

		local track = context.presentation:Play("Jumpscare", 0)
		track:AdjustSpeed(0.75)
		context.presentation:GetSound("laugh"):Play()
		Replication.Cue("laugh")

		local duration = (track.Length > 0 and track.Length or 2) / 0.75 + 0.5
		local finished = waitWhileActive(duration, targetIsCurrent)
		if finished and targetIsCurrent() then
			-- The handler owns the verdict: on the lower difficulties a grab wounds the player
			-- and moves them instead of ending their round.
			if not context.onCaught or context.onCaught(player) ~= false then
				targetHumanoid.Health = 0
			end
		end
		return finished
	end, debug.traceback)

	cleanup()
	if not succeeded then
		error(completed, 0)
	end
	return completed
end

return Jumpscare
