--!strict
--!optimize 2

-- // Roblox Services

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- // Variables

local animations: {Instance} = {}

-- // Main

for _, instance in ReplicatedStorage:WaitForChild("Assets"):GetDescendants() do
	if instance:IsA("Animation") then
		table.insert(animations, instance)
	end
end

task.spawn(function()
	pcall(function()
		ContentProvider:PreloadAsync(animations)
	end)
end)