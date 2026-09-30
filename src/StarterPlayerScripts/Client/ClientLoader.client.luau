local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ModuleLoader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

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

-- Once the wait is over, ignite the client!
local PlayerScripts = Players.LocalPlayer:WaitForChild("PlayerScripts")
ModuleLoader.Ignite({
	ReplicatedStorage:WaitForChild("Shared"),
	PlayerScripts:WaitForChild("Client"):WaitForChild("Controllers")
})
