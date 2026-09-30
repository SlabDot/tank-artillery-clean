--!strict
--!optimize 2

-- // Roblox Services

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local throwablesFolder = ServerStorage:WaitForChild("Assets"):WaitForChild("TOOLS_THROWABLE")
local General = {}
local doorStates = {}

local function getState(doorModel)
	local state = doorStates[doorModel]
	if not state then
		state = { holders = {}, lastToggle = 0, physicalOpen = false, pendingRecheck = false }
		doorStates[doorModel] = state
	end
	return state
end

local function applyDoorTransition(doorModel, state, isOpen, fromPosition)
	local hinge = doorModel:FindFirstChild("HingeConstraint")
	local openValue = doorModel:FindFirstChild("Open")
	local hitbox = doorModel:FindFirstChild("hitbox")
	local pathfind_barrier = doorModel:FindFirstChild("pathfind_barrier")
	if not hinge or not openValue or not hitbox or not pathfind_barrier then return end
	if isOpen then
		local localPos = hitbox.CFrame:PointToObjectSpace(fromPosition or hitbox.Position)
		hinge.TargetAngle = localPos.Z >= 0 and 90 or -90
		openValue.Value = true
		pathfind_barrier.CanQuery = false
		doorModel.sounds.open:Play()
	else
		hinge.TargetAngle = 0
		openValue.Value = false
		pathfind_barrier.CanQuery = true
		task.delay(0.3, function()
			doorModel.sounds.close:Play()
		end)
	end
	state.physicalOpen = isOpen
	state.lastToggle = os.clock()
end

local function scheduleRecheck(doorModel, state)
	if state.pendingRecheck then return end
	state.pendingRecheck = true
	local waitTime = math.max(0.7 - (os.clock() - state.lastToggle), 0.05)
	task.delay(waitTime, function()
		state.pendingRecheck = false
		local desiredOpen = next(state.holders) ~= nil
		if desiredOpen ~= state.physicalOpen then
			local ok = pcall(applyDoorTransition, doorModel, state, desiredOpen, nil)
			if not ok then
				scheduleRecheck(doorModel, state)
			end
		end
	end)
end

function General.DoorSetHolder(doorModel, holderKey, shouldHold, fromPosition)
	local state = getState(doorModel)
	if shouldHold then
		state.holders[holderKey] = true
	else
		state.holders[holderKey] = nil
	end
	local desiredOpen = next(state.holders) ~= nil
	if desiredOpen == state.physicalOpen then return end
	local useDebounce = holderKey ~= "npc"
	if useDebounce and os.clock() - state.lastToggle < 0.7 then
		scheduleRecheck(doorModel, state)
		return
	end
	local ok = pcall(applyDoorTransition, doorModel, state, desiredOpen, fromPosition)
	if not ok then
		scheduleRecheck(doorModel, state)
	end
end
function General.DoorClose(doorModel)
	local state = getState(doorModel)
	table.clear(state.holders)
	if state.physicalOpen then
		pcall(applyDoorTransition, doorModel, state, false, nil)
	end
end

function General.IsHolding(doorModel, holderKey)
	local state = doorStates[doorModel]
	return state ~= nil and state.holders[holderKey] == true
end

local ThrowPhysics = require(ReplicatedStorage.SharedModules:WaitForChild("ThrowPhysics"))

function General.ThrowTool(player, tool, aimDirection, distance)
	if typeof(tool) ~= "Instance" or not tool:IsA("Tool") then return end
	if typeof(aimDirection) ~= "Vector3" or typeof(distance) ~= "number" then return end
	local directionMagnitude = aimDirection.Magnitude
	if directionMagnitude ~= directionMagnitude or directionMagnitude < 0.001 or directionMagnitude > 1.1 then return end
	if distance ~= distance or distance < 0 or distance == math.huge then return end
	aimDirection = aimDirection.Unit
	local character = player.Character
	if not character or tool.Parent ~= character then return end
	local head = character:FindFirstChild("Head")
	if not head then return end
	local weightValue = tool:FindFirstChild("Weight")
	local weight = weightValue and weightValue.Value or 1
	local infValue = tool:FindFirstChild("inf")
	local isInfinite = infValue and infValue.Value or false
	distance = math.clamp(distance, 0, ThrowPhysics.GetMaxDistance(weight))
	local throwablePart = throwablesFolder:FindFirstChild(tool.Name)
	if not throwablePart or not throwablePart:IsA("BasePart") then return end
	local spawnPosition = head.Position + aimDirection * 2
	local fallbackHorizontal = Vector3.new(head.CFrame.LookVector.X, 0, head.CFrame.LookVector.Z)
	fallbackHorizontal = fallbackHorizontal.Magnitude > 0.01 and fallbackHorizontal.Unit or Vector3.new(0, 0, -1)
	local velocity = ThrowPhysics.ComputeVelocity(aimDirection, distance, fallbackHorizontal, weight)
	local clone = throwablePart:Clone()
	clone.CFrame = CFrame.new(spawnPosition, spawnPosition + velocity)
	clone.Anchored = false
	clone.CanCollide = true
	clone.Parent = workspace
	clone:SetNetworkOwner(nil)
	clone.AssemblyLinearVelocity = velocity
	if not isInfinite then
		tool:Destroy()
	end
	return clone
end

Players.PlayerRemoving:Connect(function(player)
	for doorModel in pairs(doorStates) do
		if General.IsHolding(doorModel, player) then
			General.DoorSetHolder(doorModel, player, false)
		end
	end
end)

return General