--!strict
-- Client pull that re-asks until the reply arrives, so one dropped packet can't leave a panel empty all session.
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local DEFAULT_TRIES = 5
-- Above the server's PacketGuard gap on request endpoints, so retries aren't spent on dropped packets.
local DEFAULT_GAP = 6
local POLL_SECONDS = 0.5

local PullRetry = {}

local log = Log.new("PullRetry")

function PullRetry.Run(packet: any, isDone: () -> boolean, label: string, tries: number?, gap: number?)
	local attempts = tries or DEFAULT_TRIES
	local wait = gap or DEFAULT_GAP
	task.spawn(function()
		for _ = 1, attempts do
			if isDone() then
				return
			end
			pcall(function()
				packet:Fire({})
			end)
			local waited = 0
			while waited < wait and not isDone() do
				task.wait(POLL_SECONDS)
				waited += POLL_SECONDS
			end
		end
		if not isDone() then
			log:Warn("%s got no reply after %d requests; giving up, so what it asked for stays empty this session", label, attempts)
		end
	end)
end

return PullRetry
