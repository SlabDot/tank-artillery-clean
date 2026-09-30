--!strict
local Workspace = game:GetService("Workspace")

local VISUAL_NAME = "JoeVisual"

local JoeVisualRig = {}

JoeVisualRig.VISUAL_NAME = VISUAL_NAME

function JoeVisualRig.Candidates(): { Model }
	local candidates = {}

	for _, instance in Workspace:GetChildren() do
		if instance:IsA("Model") and instance.Name == VISUAL_NAME then
			table.insert(candidates, instance)
		end
	end

	return candidates
end

local function serverJoePosition(serverJoe: Instance?): Vector3?
	local succeeded, pivot = pcall(function()
		return (serverJoe :: any):GetPivot()
	end)

	return succeeded and pivot.Position or nil
end

-- Keeps the candidate closest to the server Joe and destroys every other copy.
function JoeVisualRig.SelectExisting(serverJoe: Instance?): Model?
	local candidates = JoeVisualRig.Candidates()
	if #candidates == 0 then
		return nil
	end

	local serverPosition = serverJoePosition(serverJoe)
	local selected = candidates[1]
	local selectedDistance = math.huge

	if serverPosition then
		for _, candidate in candidates do
			local succeeded, pivot = pcall(function()
				return candidate:GetPivot()
			end)

			if succeeded then
				local distance = (pivot.Position - serverPosition).Magnitude
				if distance < selectedDistance then
					selected = candidate
					selectedDistance = distance
				end
			end
		end
	end

	for _, candidate in candidates do
		if candidate ~= selected then
			candidate:Destroy()
		end
	end

	return selected
end

local function stopRuntime(model: Model)
	local joe = model:FindFirstChild("JOE")
	local animationController = joe and joe:FindFirstChildOfClass("AnimationController")
	local animator = animationController and animationController:FindFirstChildOfClass("Animator")

	if animator then
		for _, track in animator:GetPlayingAnimationTracks() do
			track:Stop(0)
		end
	end

	for _, instance in model:GetDescendants() do
		if instance:IsA("Sound") then
			instance:Stop()
		end
	end
end

function JoeVisualRig.Prepare(model: Model)
	stopRuntime(model)

	for _, instance in model:GetDescendants() do
		if instance:IsA("BasePart") then
			instance.CanCollide = false
			instance.CanTouch = false
			instance.CanQuery = false
			instance.Massless = true
		end
	end
end

return JoeVisualRig
