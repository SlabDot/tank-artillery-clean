--!strict
-- Server access to a player's loaded profile data, plus a hook that runs once each player's data is ready.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

local PlayerProfile = {}

function PlayerProfile.IsLoaded(player: Player): boolean
	return player.Parent ~= nil and player:GetAttribute("DataLoaded") == true
end

-- The live profile table (mutated in place, saved by ProfileService), or nil while it isn't loaded.
function PlayerProfile.Get(player: Player): any
	if not PlayerProfile.IsLoaded(player) then
		return nil
	end
	local DataManager = Loader.DataManager
	local profile = DataManager and DataManager:GetProfile(player)
	return profile and profile.Data
end

-- Runs `callback` once per player when their data loads, for players already in the server and future joins.
function PlayerProfile.OnLoaded(callback: (Player) -> ()): RBXScriptConnection
	local function watch(player: Player)
		if PlayerProfile.IsLoaded(player) then
			task.spawn(callback, player)
			return
		end
		local connection: RBXScriptConnection
		connection = player:GetAttributeChangedSignal("DataLoaded"):Connect(function()
			if PlayerProfile.IsLoaded(player) then
				connection:Disconnect()
				task.spawn(callback, player)
			end
		end)
	end
	for _, player in ipairs(Players:GetPlayers()) do
		watch(player)
	end
	return Players.PlayerAdded:Connect(watch)
end

return PlayerProfile
