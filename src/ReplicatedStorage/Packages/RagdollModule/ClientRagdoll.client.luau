
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Player = Players.LocalPlayer
local Character = Player.Character
local Humanoid = Character:FindFirstChildWhichIsA("Humanoid") or Character:WaitForChild("Humanoid")
local HRP = Character:WaitForChild("HumanoidRootPart")
local Camera = Workspace.CurrentCamera

local function ChangeHumanoidState(Character, Attribute)
	if Character == Player.Character or Players:GetPlayerFromCharacter(Character) == nil then
		local Humanoid = Character:FindFirstChildWhichIsA("Humanoid")
		if Attribute == "Ragdolled" and Humanoid.Health > 0 then
			local AttributeValue: boolean = Character:GetAttribute(Attribute)
			if AttributeValue == false then
				Humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
				Character.PrimaryPart.Massless = false
				Humanoid.AutoRotate = true
				if Character == Player.Character then
					Camera.CameraSubject = Humanoid
					Humanoid.CameraOffset = Vector3.new(0, 0, 0)
				end
			else
				Humanoid:ChangeState(Enum.HumanoidStateType.Physics)
				Character.PrimaryPart.Massless = true
				Humanoid.AutoRotate = false
				if Character == Player.Character then
					Camera.CameraSubject = HRP
					Humanoid.CameraOffset = Vector3.new(0, 2, 0)
					
				end
			end
		end
	end
end


task.wait(0.6)

if not game:IsLoaded() then game.Loaded:Wait() end

Character.AttributeChanged:Connect(function(Attribute)
	ChangeHumanoidState(Character, Attribute)
end)

for _, v in pairs(Workspace:GetDescendants()) do
	if v:IsA("Model") and v:FindFirstChildWhichIsA("Humanoid") then
		v.AttributeChanged:Connect(function(Attribute)
			ChangeHumanoidState(v, Attribute)
		end)
	end
end

Workspace.DescendantAdded:Connect(function(Descendant)
	local Humanoid = Descendant:WaitForChild("Humanoid", 3)
	if not Descendant:IsA("Model") or Humanoid == nil then return end
	
	Descendant.AttributeChanged:Connect(function(Attribute)
		ChangeHumanoidState(Descendant, Attribute)
	end)
end)