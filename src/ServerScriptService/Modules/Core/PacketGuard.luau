--!strict
--[[
	PacketGuard — per-player rate limiting for client→server packets.

	WHY THIS EXISTS.

	Every `Request*` packet in this game is a PULL endpoint: the client's controller
	asks once, when its listener comes up (and sometimes again when a panel opens),
	and the server answers with a snapshot. A legitimate client fires each of them a
	handful of times per session.

	Nothing enforced that. `OnServerEvent` fires as fast as the client sends, so a
	modified client could hold any of these endpoints down and make the SERVER do the
	work — for everyone in the server, not just itself. The two that actually hurt:

	  * `RequestFriendBoostData` → a full friend recount (FriendBoostService now only re-sends the count), once an
	    O(players²) sweep of `Player:IsFriendsWith` WEB CALLS across every player on
	    the server. At 20 players that is ~380 web calls per packet. Held down, it
	    trips Roblox's engine-wide throttle on the friends API, every IsFriendsWith
	    starts failing, and EVERY player's friend boost silently reads zero.

	Both also `task.spawn` a fresh thread per packet, so the spam accumulates live
	threads (FriendBoost's can each sit in a 30s DataLoaded wait) on top of the calls.

	HOW TO USE IT.

		local PacketGuard = require(ServerScriptService.Modules.Core.PacketGuard)

		PacketGuard.connect(RequestFooData, "RequestFooData", 2, function(player)
			self:SendFoo(player)
		end)

	`minGap` is the minimum seconds between ACCEPTED calls from one player. Pick it
	from what a legitimate client does, with headroom: a join-time pull that also
	refreshes on panel-open wants ~1-2s; something backed by a web call wants more.
	Extra packets inside the window are DROPPED, not queued — a pull endpoint answers
	with a snapshot, so the reply the client already got (or is about to get) is the
	same reply, and a legitimate client never notices.

	⚠️ This is for IDEMPOTENT READ endpoints. Do NOT put it in front of an action
	packet (buy / place / claim) as its only defence: dropping one of those silently
	loses a player's input. Those must validate state server-side instead — which the
	action packets in this game already do (single-payout records, cash checks,
	ownership checks). Use this to stop the SERVER being made to do free work.
]]

local Players = game:GetService("Players")

local PacketGuard = {}

-- [player][key] = os.clock() of the last ACCEPTED call.
local lastAccepted: { [Player]: { [string]: number } } = {}

-- Keyed by the Player instance, so an entry left behind after a leave pins the whole
-- Player object for the life of the server. Clear on the way out.
-- [player][key] = the token bucket guarding an action packet (PacketGuard.burst).
local buckets: { [Player]: { [string]: { tokens: number, at: number } } } = {}

Players.PlayerRemoving:Connect(function(player)
	lastAccepted[player] = nil
	buckets[player] = nil
end)

--[[
	Should this call from `player` be allowed through?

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
			warn(("[PacketGuard] %s handler errored for %s: %s")
				:format(key, player and player.Name or "?", tostring(err)))
		end
	end)
end

return PacketGuard
