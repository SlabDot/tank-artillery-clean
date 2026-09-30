local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ModuleLoader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

ModuleLoader.Ignite({
	ReplicatedStorage:WaitForChild("Shared"),
	ServerScriptService.Server.Services
})

-- ClientLoader waits on this attribute before starting the client framework.
ReplicatedStorage:SetAttribute("ServerFrameworkReady", true)