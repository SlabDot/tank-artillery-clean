--!strict
-- Game-agnostic timers stored as plain data (start + duration), so they survive saves and rejoins and read the
-- same on server and client.
local Workspace = game:GetService("Workspace")

export type Timer = {
	startedAt: number,
	duration: number,
}

local TimerKit = {}

function TimerKit.Now(): number
	return Workspace:GetServerTimeNow()
end

function TimerKit.Start(duration: number, now: number?): Timer
	return { startedAt = now or TimerKit.Now(), duration = math.max(0, duration) }
end

function TimerKit.Elapsed(timer: Timer, now: number?): number
	return math.max(0, (now or TimerKit.Now()) - timer.startedAt)
end

function TimerKit.Remaining(timer: Timer, now: number?): number
	return math.max(0, timer.duration - TimerKit.Elapsed(timer, now))
end

function TimerKit.EndsAt(timer: Timer): number
	return timer.startedAt + timer.duration
end

function TimerKit.Progress(timer: Timer, now: number?): number
	if timer.duration <= 0 then
		return 1
	end
	return math.clamp(TimerKit.Elapsed(timer, now) / timer.duration, 0, 1)
end

function TimerKit.IsDone(timer: Timer, now: number?): boolean
	return TimerKit.Remaining(timer, now) <= 0
end

-- 1-based stage out of `stages`; the last stage is only reached once the timer is done.
function TimerKit.Stage(timer: Timer, stages: number, now: number?): number
	local count = math.max(1, math.floor(stages))
	if TimerKit.IsDone(timer, now) then
		return count
	end
	return math.min(count - 1, math.floor(TimerKit.Progress(timer, now) * (count - 1))) + 1
end

return TimerKit
