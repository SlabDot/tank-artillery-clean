--!strict
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local TankViewConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankViewConfig")

local MOTION = TankViewConfig.Motion
local SAMPLES = 8

type Sample = { t: number, a: number, b: number }
-- A short history of what the server sent, drawn a little in the past so the view slides between the sends.
type Track = { samples: { Sample }, count: number }
type Tilt = { left: number, right: number }

local TankMotion = {}

local moves: { [number]: Track } = {}
local aims: { [number]: Track } = {}
local weapons: { [number]: string } = {}
local tilts: { [number]: Tilt } = {}

local function trackOf(tracks: { [number]: Track }, userId: number): Track
	local track = tracks[userId]
	if track then
		return track
	end
	local samples = table.create(SAMPLES)
	for index = 1, SAMPLES do
		samples[index] = { t = 0, a = 0, b = 0 }
	end
	local made = { samples = samples, count = 0 }
	tracks[userId] = made
	return made
end

-- Keeps only the newest sample, stamped `span` ago, so the next slide starts from where the tank stands now.
local function restart(track: Track, now: number, span: number)
	local samples = track.samples
	local newest = samples[track.count]
	samples[track.count] = samples[1]
	samples[1] = newest
	track.count = 1
	newest.t = now - span
end

-- No `span`: the track was just restarted and must not be again.
local function record(track: Track, now: number, a: number, b: number, span: number?)
	local samples = track.samples
	if track.count > 0 then
		if span and now - samples[track.count].t > MOTION.Restart then
			restart(track, now, span)
		end
		local newest = samples[track.count]
		if now <= newest.t then
			newest.a, newest.b = a, b
			return
		end
	end
	if track.count == SAMPLES then
		table.insert(samples, table.remove(samples, 1) :: Sample)
		track.count -= 1
	end
	track.count += 1
	local sample = samples[track.count]
	sample.t, sample.a, sample.b = now, a, b
end

local function sample(track: Track, at: number): (number, number)
	local samples, count = track.samples, track.count
	local newest = samples[count]
	if at >= newest.t then
		local before = if count > 1 then samples[count - 1] else nil
		local span = if before then newest.t - before.t else 0
		if not before or span <= 0 or span > MOTION.Restart then
			return newest.a, newest.b
		end
		local ahead = math.min(at - newest.t, MOTION.Extrapolate) / span
		return newest.a + (newest.a - before.a) * ahead, newest.b + (newest.b - before.b) * ahead
	end
	for index = count, 2, -1 do
		local from = samples[index - 1]
		if at >= from.t then
			local to = samples[index]
			local along = (at - from.t) / (to.t - from.t)
			return from.a + (to.a - from.a) * along, from.b + (to.b - from.b) * along
		end
	end
	return samples[1].a, samples[1].b
end

function TankMotion.Moved(userId: number, x: number, y: number)
	local track = trackOf(moves, userId)
	local now = os.clock()
	if track.count > 0 then
		local newest = track.samples[track.count]
		local sideways = math.abs(x - newest.a)
		if sideways > MOTION.SnapStuds then
			track.count = 0
		elseif newest.b - y > MOTION.FallStuds and sideways < MOTION.FallStuds then
			-- The landing is stamped ahead of now: the view runs behind by at least Step, so a fall starts in full
			-- instead of half-way down.
			restart(track, now, MOTION.Step)
			record(track, now - MOTION.Step + MOTION.FallSeconds, x, y, nil)
			return
		end
	end
	record(track, now, x, y, MOTION.Step)
end

-- Where to draw the tank now, `delay` seconds behind the server; nil before its first position.
function TankMotion.Position(userId: number, delay: number): (number?, number?)
	local track = moves[userId]
	if not track or track.count == 0 then
		return nil, nil
	end
	return sample(track, os.clock() - delay)
end

function TankMotion.Aimed(userId: number, angle: number, power: number, weaponId: string?)
	record(trackOf(aims, userId), os.clock(), angle, power, TankConfig.AimSendGap)
	if weaponId then
		weapons[userId] = weaponId
	end
end

-- The relayed aim, drawn TankViewConfig.Aim.SmoothSeconds late so it glides between relays.
function TankMotion.Aim(userId: number): (number?, number?)
	local track = aims[userId]
	if not track or track.count == 0 then
		return nil, nil
	end
	local angle, power = sample(track, os.clock() - TankViewConfig.Aim.SmoothSeconds)
	return math.clamp(angle, TankConfig.AngleMin, TankConfig.AngleMax),
		math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
end

function TankMotion.Weapon(userId: number): string?
	return weapons[userId]
end

-- The ground under each track end, eased so the hull leans into a slope instead of snapping; no `dt` sets it.
function TankMotion.Tilt(userId: number, left: number, right: number, dt: number?): (number, number)
	local tilt = tilts[userId]
	if not tilt then
		tilts[userId] = { left = left, right = right }
		return left, right
	end
	if not dt then
		tilt.left, tilt.right = left, right
		return left, right
	end
	local ease = 1 - math.exp(-MOTION.TiltResponse * dt)
	tilt.left += (left - tilt.left) * ease
	tilt.right += (right - tilt.right) * ease
	return tilt.left, tilt.right
end

function TankMotion.Reset()
	table.clear(moves)
	table.clear(aims)
	table.clear(weapons)
	table.clear(tilts)
end

return TankMotion
