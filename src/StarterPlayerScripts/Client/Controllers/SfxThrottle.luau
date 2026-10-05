--!strict
-- Per-name throttle: a restart inside GAP is dropped, MAX_LIVE caps simultaneous copies, and each copy
-- already sounding ducks the next by DUCK[n] so a burst stacks toward one sound instead of phasing.
local DEFAULT_GAP = 0.06
local GAP: { [string]: number } = {
	MoneyLand = 0.13,
	Chaching = 0.12,
	Notification = 0.25,
	-- Short on purpose: one click per input, and swallowing one makes the input feel dropped.
	ButtonClick = 0.04,
	-- Spaced into a ratchet tick while the aim sweeps.
	Angle_Adjust = 0.08,
}

local DEFAULT_MAX_LIVE = 4
local MAX_LIVE: { [string]: number } = {
	MoneyLand = 3,
	Chaching = 2,
}

local DUCK = { 1, 0.7, 0.5, 0.4 }

local SfxThrottle = {}

local lastPlayed: { [string]: number } = {}
local liveCount: { [string]: number } = {}

-- Returns (false, 0) when the play should be dropped, else the volume multiplier for this copy.
function SfxThrottle.Gate(name: string): (boolean, number)
	local now = os.clock()
	local gap = GAP[name] or DEFAULT_GAP
	local last = lastPlayed[name]
	if last and now - last < gap then
		return false, 0
	end

	local live = liveCount[name] or 0
	if live >= (MAX_LIVE[name] or DEFAULT_MAX_LIVE) then
		return false, 0
	end

	lastPlayed[name] = now
	return true, DUCK[math.min(live + 1, #DUCK)]
end

function SfxThrottle.Acquire(name: string)
	liveCount[name] = (liveCount[name] or 0) + 1
end

function SfxThrottle.Release(name: string)
	liveCount[name] = math.max((liveCount[name] or 1) - 1, 0)
end

return SfxThrottle
