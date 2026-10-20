--!strict
local GUIDE_ATTRIBUTE = "LobbyGuide"
-- The paused guide's nudge only points at PLAY: a player on it is free to play any way they like.
local PLAY_NUDGE = "PlayNow"

local GuideGate = {}

-- True while a lobby guide step holds the player, so rooms, the Campaign and challenges wait until it is done.
function GuideGate.Busy(player: Player): boolean
	local step = player:GetAttribute(GUIDE_ATTRIBUTE)
	return step ~= nil and step ~= PLAY_NUDGE
end

return GuideGate
