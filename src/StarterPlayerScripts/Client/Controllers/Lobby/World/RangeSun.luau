--!strict
local Lighting = game:GetService("Lighting")

local COARSE_HOURS = 0.25
local COARSE_DEGREES = 5
local FINE_HOURS = 0.02
local FINE_DEGREES = 0.5

local RangeSun = {}

export type Home = { clockTime: number, latitude: number }

local function yawOf(look: Vector3): number
	return math.atan2(-look.Z, look.X)
end

-- Lighting has no sun azimuth, so the clock and latitude that put the sun nearest `target` are searched for.
local function search(
	target: Vector3,
	clocks: { number },
	lats: { number },
	best: number,
	clock: number,
	lat: number
): (number, number, number)
	for c = clocks[1], clocks[2], clocks[3] do
		for g = lats[1], lats[2], lats[3] do
			Lighting.ClockTime = c
			Lighting.GeographicLatitude = g
			local score = Lighting:GetSunDirection():Dot(target)
			if score > best then
				best, clock, lat = score, c, g
			end
		end
	end
	return best, clock, lat
end

-- Turns the sun about the vertical by the yaw from the `home` camera to the `away` camera, so a tank framed by `away`
-- is lit from the same side as one framed by `home`. Returns what to put back with Restore.
function RangeSun.Match(home: CFrame, away: CFrame): Home
	local saved = { clockTime = Lighting.ClockTime, latitude = Lighting.GeographicLatitude }
	local turn = yawOf(away.LookVector) - yawOf(home.LookVector)
	local target = CFrame.Angles(0, turn, 0) * Lighting:GetSunDirection()
	local best, clock, lat =
		search(target, { 0, 24, COARSE_HOURS }, { -90, 90, COARSE_DEGREES }, -2, saved.clockTime, saved.latitude)
	local clocks = { clock - COARSE_HOURS, clock + COARSE_HOURS, FINE_HOURS }
	local lats = { lat - COARSE_DEGREES, lat + COARSE_DEGREES, FINE_DEGREES }
	best, clock, lat = search(target, clocks, lats, best, clock, lat)
	Lighting.ClockTime = clock
	Lighting.GeographicLatitude = lat
	return saved
end

function RangeSun.Restore(saved: Home)
	Lighting.ClockTime = saved.clockTime
	Lighting.GeographicLatitude = saved.latitude
end

return RangeSun
