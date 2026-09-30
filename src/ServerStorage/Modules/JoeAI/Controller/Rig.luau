--!optimize 2

-- // Imports

local Config = require(script.Parent.Parent.Config)
local Replication = require(script.Parent.Parent.Replication)

-- // Main

local Rig = {}

-- // Public Methods

function Rig.SetServerOwnership(model: Model)
	for _, instance in model:GetDescendants() do
		if instance:IsA("BasePart") then
			pcall(function()
				instance:SetNetworkOwner(nil)
			end)
		end
	end
end

function Rig.RestoreAfterEvent(self: any)
	self.navigation:Cancel()
	local carWeld = self.rootPart:FindFirstChild("JoeCarWeld")
	if carWeld and carWeld:IsA("WeldConstraint") then
		carWeld:Destroy()
	end
	self.rootPart.Anchored = false
	self.rootPart.AssemblyLinearVelocity = Vector3.zero
	self.rootPart.AssemblyAngularVelocity = Vector3.zero
	self.humanoid.AutoRotate = true
	self.humanoid.WalkSpeed = Config.RoamWalkSpeed
	self.presentation:SetCarAnimationLocked(false)
	self.perception:SetVisionExclusions({})
	self.rig:SetAttribute("CarPhase", nil)
	Replication.SetEvent(nil, nil)
	Rig.SetServerOwnership(self.rig)
end

return Rig
