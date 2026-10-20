local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local ModuleLoader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

-- Roblox copies StarterGui into PlayerGui only when a character spawns, and players never get one
-- (LobbyViewService turns CharacterAutoLoads off), so the client copies the authored screens itself.
if not game:IsLoaded() then
	game.Loaded:Wait()
end
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
for _, gui in StarterGui:GetChildren() do
	if gui:IsA("LayerCollector") and not playerGui:FindFirstChild(gui.Name) then
		gui:Clone().Parent = playerGui
	end
end

-- Yield the client until the server framework has ignited (it sets the
-- attribute at the end of ServerLoader). This wait is deliberately unbounded —
-- igniting controllers against a half-booted server just trades one hang for
-- fifty — but it must never be SILENT: if the server is stuck, say so on a
-- cadence so a frozen join is diagnosable from the client log instead of
-- looking like a dead loading screen.
if not ReplicatedStorage:GetAttribute("ServerFrameworkReady") then
	local waitStart = os.clock()
	task.spawn(function()
		while not ReplicatedStorage:GetAttribute("ServerFrameworkReady") do
			task.wait(15)
			if not ReplicatedStorage:GetAttribute("ServerFrameworkReady") then
				warn(("[ClientLoader] Still waiting on ServerFrameworkReady after %.0fs — server boot is stalled.")
					:format(os.clock() - waitStart))
			end
		end
	end)
	ReplicatedStorage:GetAttributeChangedSignal("ServerFrameworkReady"):Wait()
end

local PlayerScripts = Players.LocalPlayer:WaitForChild("PlayerScripts")
ModuleLoader.Ignite({
	ReplicatedStorage:WaitForChild("Shared"),
	PlayerScripts:WaitForChild("Client"):WaitForChild("Controllers")
})
-- LoadingHandler keeps the loading screen up until this: every controller is loaded and has run Init.
Players.LocalPlayer:SetAttribute("ClientFrameworkReady", true)
