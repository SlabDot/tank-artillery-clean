--!strict
--[[
	PacketGuard: per-player rate limiting for client->server packets.

	`OnServerEvent` fires as fast as a client sends, so a modified client could hold a `Request*` pull endpoint
	down and make the server do the work for everyone (web calls, fresh threads per packet).

		PacketGuard.connect(RequestFooData, "RequestFooData", 2, function(player)
			self:SendFoo(player)
		end)

	`minGap` is the minimum seconds between ACCEPTED calls from one player; pick it from what a legitimate client
	does, with headroom. Extra packets inside the window are DROPPED, not queued: a pull endpoint answers with a
	snapshot, so a legitimate client never notices.

	This is for IDEMPOTENT READ endpoints. Never make it an action packet's only defence (dropping one silently
	loses input); actions validate state server-side, and `burst` only caps floods.
]]

local Players = game:GetService("Players")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local Notify = Packet("Notify")

local FAILED_TEXT = "Something went wrong - please try again"
-- One "something went wrong" toast per player this often at most, however many handlers fail.
local FAILED_NOTICE_GAP = 10

local PacketGuard = {}

local log = Log.new("PacketGuard")

-- [player][key] = os.clock() of the last ACCEPTED call.
local lastAccepted: { [Player]: { [string]: number } } = {}

-- [player][key] = the token bucket guarding an action packet (PacketGuard.burst).
local buckets: { [Player]: { [string]: { tokens: number, at: number } } } = {}

-- Keyed by the Player instance, so an entry left behind after a leave pins the whole
-- Player object for the life of the server. Clear on the way out.
Players.PlayerRemoving:Connect(function(player)
	lastAccepted[player] = nil
	buckets[player] = nil
end)

--[[
	Returns true and records the time, or false if `player` is already inside their
	window for `key`. A nil/departed player is always rejected.
]]
function PacketGuard.allow(player: Player?, key: string, minGap: number): boolean
	if not player or not player.Parent then return false end
	local p = player :: Player

	local now = os.clock()
	local forPlayer = lastAccepted[p]
	if not forPlayer then
		forPlayer = {}
		lastAccepted[p] = forPlayer
	end

	local last = forPlayer[key]
	if last ~= nil and now - last < minGap then
		return false
	end
	forPlayer[key] = now
	return true
end

--[[
	For ACTION packets (join, claim, toggle): a token bucket that lets a real player click as fast as they like in
	short bursts (`capacity` calls) and refills at `perSecond`, but stops a modified client firing thousands of packets
	a frame (the Packet library caps bytes, not packets) from making the server do that work. A legitimate player never
	empties it; the handler must still validate state itself.
]]
function PacketGuard.burst(player: Player?, key: string, capacity: number, perSecond: number): boolean
	if not player or not player.Parent then return false end
	local p = player :: Player
	local now = os.clock()
	local forPlayer = buckets[p]
	if not forPlayer then
		forPlayer = {}
		buckets[p] = forPlayer
	end
	local bucket = forPlayer[key]
	if not bucket then
		bucket = { tokens = capacity, at = now }
		forPlayer[key] = bucket
	end
	bucket.tokens = math.min(capacity, bucket.tokens + (now - bucket.at) * perSecond)
	bucket.at = now
	if bucket.tokens < 1 then
		return false
	end
	bucket.tokens -= 1
	return true
end

--[[
	Connect `handler` to `packet`, dropping any call from a player who is inside their
	`minGap` window for `key`. The handler receives (player, ...) exactly as a plain
	OnServerEvent handler would.

	The handler is pcall'd, so one bad payload can never kill the connection and take
	the endpoint down for the rest of the server's life.
]]
function PacketGuard.connect(packet: any, key: string, minGap: number, handler: (Player, ...any) -> ()): RBXScriptConnection
	return packet.OnServerEvent:Connect(function(player: Player, ...)
		if not PacketGuard.allow(player, key, minGap) then return end
		local args = table.pack(...)
		local ok, err = pcall(function()
			handler(player, table.unpack(args, 1, args.n))
		end)
		if not ok then
			log:Error("%s handler threw: %s; the player is told to try again", key, tostring(err))
			-- The player pressed something and nothing happened: say so instead of leaving them guessing.
			if PacketGuard.allow(player, "FailedNotice", FAILED_NOTICE_GAP) then
				Notify:FireClient(player, { text = FAILED_TEXT, kind = "error" })
			end
		end
	end)
end

return PacketGuard
