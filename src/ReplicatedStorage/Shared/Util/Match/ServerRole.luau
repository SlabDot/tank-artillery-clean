--!strict
-- What this server is for. Lobby servers are public and share one cross-server queue; each match is played in a
-- reserved (private, ownerless) match server. Studio has no teleports, so it queues and plays in the one server,
-- unless StudioConfig.FakeMatchServer asks it to act out the match-server side.
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local StudioConfig = require("@game/ReplicatedStorage/Shared/Config/Core/StudioConfig")

-- Set by the server so clients can tell too.
local MATCH_SERVER_ATTRIBUTE = "MatchServer"

local ServerRole = {}

local function reserved(): boolean
	return game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
end

function ServerRole.IsMatchServer(): boolean
	if RunService:IsServer() then
		local fake = StudioConfig.FakeMatchServer == true or Workspace:GetAttribute("StudioFakeMatchServer") == true
		return reserved() or (RunService:IsStudio() and fake)
	end
	return Workspace:GetAttribute(MATCH_SERVER_ATTRIBUTE) == true
end

-- Teleports work only in a live server of a published place.
function ServerRole.CanTeleport(): boolean
	return not RunService:IsStudio() and game.PlaceId ~= 0
end

-- Lobbies of a live game queue across servers; anywhere else the queue stays in this server.
function ServerRole.UsesGlobalQueue(): boolean
	return ServerRole.CanTeleport() and not ServerRole.IsMatchServer()
end

function ServerRole.Publish()
	Workspace:SetAttribute(MATCH_SERVER_ATTRIBUTE, ServerRole.IsMatchServer())
end

return ServerRole
