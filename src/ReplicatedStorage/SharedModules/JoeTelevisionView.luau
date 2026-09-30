--!strict
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local TELEVISION_TAG = "JoeTelevision"

local JoeTelevisionView = {}

local televisionEnabled = false
local lastTelevision: Instance? = nil

local function findTelevision(): Instance?
	for _, tagged in CollectionService:GetTagged(TELEVISION_TAG) do
		if tagged:IsA("BasePart") and tagged:IsDescendantOf(Workspace) then
			return tagged
		end
	end
	return nil
end

-- The TV's own InteractionPowered attribute overrides what Joe's event asks for.
function JoeTelevisionView.SetEnabled(enabled: boolean)
	televisionEnabled = enabled
	local current = findTelevision()
	if not current then
		lastTelevision = nil
		return
	end
	local powered = current:GetAttribute("InteractionPowered")
	if type(powered) == "boolean" then
		enabled = powered
	end
	local changed = current ~= lastTelevision or current:GetAttribute("JoeTelevisionEnabled") ~= enabled
	lastTelevision = current
	if not changed then
		return
	end
	current:SetAttribute("JoeTelevisionEnabled", enabled)
	for _, child in current:GetChildren() do
		if child:IsA("SurfaceGui") or child:IsA("SurfaceLight") then
			(child :: any).Enabled = enabled
		elseif child:IsA("Sound") and (child.Name == "pluh" or child.Name == "static") then
			if enabled then
				child:Play()
			else
				child:Stop()
			end
		end
	end
end

-- Re-applies the last request, picking up a TV that streamed in or changed power since.
function JoeTelevisionView.Refresh()
	JoeTelevisionView.SetEnabled(televisionEnabled)
end

return JoeTelevisionView
