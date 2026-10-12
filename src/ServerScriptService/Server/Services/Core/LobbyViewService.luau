--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maps = require(ReplicatedStorage.Shared.Util.Match.Maps)

local LobbyViewService = {}

-- Without a character, streaming has nothing to follow, so each player streams around the lobby camera.
local function focus(player: Player)
	local view = Maps.LobbyCameraView()
	if not view then
		warn("[LobbyViewService] Workspace.Lobby.CameraView is missing; the lobby will not stream in")
		return
	end
	player.ReplicationFocus = view
end

function LobbyViewService:Init()
	Players.CharacterAutoLoads = false
end

function LobbyViewService:Start()
	Players.PlayerAdded:Connect(focus)
	for _, player in Players:GetPlayers() do
		focus(player)
	end
end

return LobbyViewService
