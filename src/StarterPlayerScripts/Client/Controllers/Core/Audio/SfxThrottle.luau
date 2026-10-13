--!strict
local SoundMixConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SoundMixConfig")

local THROTTLE = SoundMixConfig.Throttle

local SfxThrottle = {}

local lastPlayed: { [string]: number } = {}
local liveCount: { [string]: number } = {}
local liveTotal = 0

-- Returns (false, 0) when the play should be dropped, else the volume multiplier for this copy.
function SfxThrottle.Gate(name: string): (boolean, number)
	local now = os.clock()
	local gap = THROTTLE.Gap[name] or THROTTLE.DefaultGap
	local last = lastPlayed[name]
	if last and now - last < gap then
		return false, 0
	end

	local live = liveCount[name] or 0
	if live >= (THROTTLE.MaxLive[name] or THROTTLE.DefaultMaxLive) then
		return false, 0
	end

	lastPlayed[name] = now
	local crowd = if liveTotal >= THROTTLE.CrowdStart then THROTTLE.CrowdDuck else 1
	return true, THROTTLE.Duck[math.min(live + 1, #THROTTLE.Duck)] * crowd
end

function SfxThrottle.Acquire(name: string)
	liveCount[name] = (liveCount[name] or 0) + 1
	liveTotal += 1
end

function SfxThrottle.Release(name: string)
	liveCount[name] = math.max((liveCount[name] or 1) - 1, 0)
	liveTotal = math.max(liveTotal - 1, 0)
end

return SfxThrottle
