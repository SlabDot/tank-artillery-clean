--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")

local SendSticker = Packet("SendSticker")
local StickerShown = Packet("StickerShown")

-- The client dims its buttons for the full cooldown from its own click; network jitter can land the
-- next send a little early here, so accept it within this margin instead of silently eating it.
local LATENCY_GRACE = 0.25

local StickerService = {}

local known: { [string]: boolean } = {}
local lastSentAt: { [Player]: number } = {}

local function canSend(player: Player): boolean
	local RoundService = Loader.RoundService
	if not RoundService then
		return false
	end
	local match = RoundService:MatchOf(player)
	local phase = if match then match.phase else "Lobby"
	if phase ~= "Countdown" and phase ~= "Active" then
		return false
	end
	local status = RoundService:GetStatus(player)
	return status == "Alive" or status == "Dead"
end

local function onSend(player: Player, data: any)
	if type(data) ~= "table" or type(data.id) ~= "string" or not known[data.id] then
		return
	end
	if not canSend(player) or not Loader.CosmeticService:Owns(player, "Sticker", data.id) then
		return
	end
	local now = os.clock()
	local last = lastSentAt[player]
	if last and now - last < StickerConfig.Cooldown - LATENCY_GRACE then
		return
	end
	lastSentAt[player] = now
	local match = Loader.RoundService:MatchOf(player)
	if match then
		Loader.RoundService:Fire(match.id, StickerShown, { userId = player.UserId, id = data.id })
	end
end

-- A bot's sticker, shown to its match exactly as a player's is. BotService decides when and keeps its cooldown.
function StickerService:SendAsBot(matchId: number, userId: number, id: string): boolean
	local tank = Loader.ArenaService:TankById(userId)
	if not known[id] or not tank or not tank.bot or tank.player or tank.matchId ~= matchId then
		return false
	end
	local phase = Loader.RoundService:GetPhase(matchId)
	if phase ~= "Countdown" and phase ~= "Active" then
		return false
	end
	Loader.RoundService:Fire(matchId, StickerShown, { userId = userId, id = id })
	return true
end

function StickerService:Init()
	for _, sticker in StickerConfig.List do
		known[sticker.id] = true
	end
end

function StickerService:Start()
	SendSticker.OnServerEvent:Connect(onSend)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastSentAt[player] = nil
	end)
end

return StickerService
