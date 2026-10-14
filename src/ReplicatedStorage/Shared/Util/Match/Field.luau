--!strict
-- Pure physics of the special objects on a shell's flight. The server owns the objects; Ballistics
-- steps each shell through them, so a shot plan already contains every pull, bounce and warp.

local FieldConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FieldConfig")

export type Object = {
	id: number,
	kind: FieldConfig.Kind,
	x: number,
	y: number,
	-- WarpGates: the exit gate.
	x2: number?,
	y2: number?,
	-- WindTunnel: unit push direction.
	dirX: number?,
	dirY: number?,
	-- The round after which the object is removed.
	untilRound: number,
	-- AirdropCrate: what is inside, the weapon it gives when forced (else one is picked for whoever collects it), and
	-- when it was dropped (server time).
	contents: string?,
	weaponId: string?,
	droppedAt: number?,
	-- Dropped between rounds, with the next turn held until it lands (so clients may frame it with the camera).
	paused: boolean?,
}

-- One shot's view of the field. `claimed` is shared by every shell of the shot, so a bubble is collected once.
export type Flight = {
	objects: { Object },
	claimed: { [number]: boolean },
	onPickup: ((object: Object, seconds: number) -> ())?,
	warpCooldown: number,
}

local WARP_COOLDOWN = 0.2
local EXIT_NUDGE = 0.5

local Field = {}

function Field.Spec(kind: FieldConfig.Kind): FieldConfig.Spec
	return FieldConfig.Objects[kind]
end

function Field.NewFlight(objects: { Object }, claimed: { [number]: boolean }): Flight
	return { objects = objects, claimed = claimed, onPickup = nil, warpCooldown = 0 }
end

local function insideTunnel(object: Object, spec: FieldConfig.Spec, x: number, y: number): boolean
	return math.abs(x - object.x) <= (spec.halfWidth or 0) and math.abs(y - object.y) <= (spec.halfHeight or 0)
end

-- Extra acceleration on a shell at (x, y) from orbs and tunnels.
function Field.Accel(flight: Flight, x: number, y: number): (number, number)
	local ax, ay = 0, 0
	for _, object in flight.objects do
		local spec = Field.Spec(object.kind)
		if object.kind == "GravityOrb" then
			local dx, dy = object.x - x, object.y - y
			local distance = math.sqrt(dx * dx + dy * dy)
			local radius = spec.radius or 0
			if distance <= radius and distance > 1e-3 then
				local strength = (spec.pull or 0) / math.max(distance, spec.core or 1)
				ax += dx / distance * strength
				ay += dy / distance * strength
			end
		elseif object.kind == "WindTunnel" and insideTunnel(object, spec, x, y) then
			ax += (object.dirX or 0) * (spec.push or 0)
			ay += (object.dirY or 0) * (spec.push or 0)
		end
	end
	return ax, ay
end

local function within(x: number, y: number, cx: number, cy: number, radius: number): boolean
	local dx, dy = x - cx, y - cy
	return dx * dx + dy * dy <= radius * radius
end

-- Applies contact with barriers, gates, bubbles and orb cores after a step. `seconds` is the flight time so far.
-- Returns the new position and velocity, and true when an orb core swallowed the shell.
function Field.Touch(
	flight: Flight,
	x: number,
	y: number,
	vx: number,
	vy: number,
	dt: number,
	seconds: number
): (number, number, number, number, boolean)
	flight.warpCooldown = math.max(0, flight.warpCooldown - dt)
	for _, object in flight.objects do
		local spec = Field.Spec(object.kind)
		local radius = spec.radius or 0
		if object.kind == "GravityOrb" then
			if within(x, y, object.x, object.y, spec.core or 0) then
				return object.x, object.y, 0, 0, true
			end
		elseif object.kind == "ReboundBarrier" then
			if within(x, y, object.x, object.y, radius) then
				local dx, dy = x - object.x, y - object.y
				local length = math.max(1e-3, math.sqrt(dx * dx + dy * dy))
				local nx, ny = dx / length, dy / length
				local along = vx * nx + vy * ny
				if along < 0 then
					vx, vy = vx - 2 * along * nx, vy - 2 * along * ny
				end
				x, y = object.x + nx * (radius + EXIT_NUDGE), object.y + ny * (radius + EXIT_NUDGE)
			end
		elseif object.kind == "WarpGates" then
			if flight.warpCooldown <= 0 and object.x2 and object.y2 then
				local fromX, fromY, toX, toY
				if within(x, y, object.x, object.y, radius) then
					fromX, fromY, toX, toY = object.x, object.y, object.x2, object.y2
				elseif within(x, y, object.x2, object.y2, radius) then
					fromX, fromY, toX, toY = object.x2, object.y2, object.x, object.y
				end
				-- Turned round sideways on the way out: a shell fired into a gate comes back out of the other one toward
				-- the side it came from, so a gate beyond an enemy hits them from behind their cover. It leaves from the
				-- edge it entered by, which now faces its way out, so it never crosses the exit gate again.
				if toX and toY and fromX and fromY then
					x, y = toX + (x - fromX), toY + (y - fromY)
					vx = -vx
					flight.warpCooldown = WARP_COOLDOWN
				end
			end
		elseif spec.collectible and not flight.claimed[object.id] and within(x, y, object.x, object.y, radius) then
			flight.claimed[object.id] = true
			if flight.onPickup then
				flight.onPickup(object, seconds)
			end
		end
	end
	return x, y, vx, vy, false
end

return Field
