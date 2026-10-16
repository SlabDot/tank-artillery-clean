--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

export type Shape = "Circle" | "Ring" | "Cone" | "Single"
export type Effect = "Carve" | "Mound" | "None"

export type Blast = {
	x: number,
	y: number,
	radius: number,
	crater: number,
	damage: number,
	maxDamage: number,
	effect: Effect,
	shape: Shape,
	directId: number?,
	targetId: number?,
	skip: { [number]: boolean }?,
	stickTo: number?,
	inner: number?,
	coneAngle: number?,
	coneHalf: number?,
	carves: { { number } }?,
	-- From a Frost Bubble: distance per fuel for enemies this blast damages, on their next turn.
	frost: number?,
	-- Team damage: each teammate's userId to the share of damage it takes, and the share the shooter takes instead.
	friendly: { [number]: number }?,
	reflect: number?,
	shooterId: number?,
	-- Drawing hints passed through to clients untouched.
	fx: { [string]: any }?,
}

export type Pull = { x: number, radius: number, distance: number }

-- Structural view of both ArenaService tanks and planner copies.
-- `hitPad` widens a bigger tank's (a boss's) hitbox by that many studs.
export type TankLike =
	{ userId: number, x: number, y: number, health: number, armor: number, alive: boolean, hitPad: number? }

export type Hit = { tank: TankLike, damage: number, killed: boolean }

-- A tank settles onto the rock at or just under its tracks, so one in a cave stays on the cave floor.
local SETTLE_LIFT = 0.5

local BlastOps = {}

local function widen(first: number?, last: number?, a: number?, b: number?): (number?, number?)
	if not a or not b then
		return first, last
	end
	return if first then math.min(first, a) else a, if last then math.max(last, b) else b
end

function BlastOps.Raise(heights: Terrain.Heights, cx: number, radius: number): (number?, number?)
	local first: number?
	local last: number?
	for column = Terrain.ColumnOf(heights, cx - radius), Terrain.ColumnOf(heights, cx + radius) do
		local dx = Terrain.ColumnCenter(column) - cx
		if math.abs(dx) < radius then
			local height = heights[column]
			local raised = height + math.sqrt(radius * radius - dx * dx)
			raised = math.clamp(raised, ArenaConfig.MinHeight, ArenaConfig.MaxHeight)
			if raised ~= height then
				heights[column] = raised
				first = first or column
				last = column
			end
		end
	end
	if first and last then
		Terrain.SyncTops(heights, first, last)
	end
	return first, last
end

function BlastOps.Settle(heights: Terrain.Heights, tanks: { TankLike })
	for _, tank in tanks do
		if tank.alive then
			tank.y = Terrain.GroundBelow(heights, tank.x, tank.y + SETTLE_LIFT)
		end
	end
end

function BlastOps.Find(tanks: { TankLike }, userId: number?): TankLike?
	if not userId then
		return nil
	end
	for _, tank in tanks do
		if tank.userId == userId and tank.alive then
			return tank
		end
	end
	return nil
end

-- Moves every tank inside the pull radius toward the centre, never past it. Returns the tanks that moved.
function BlastOps.ApplyPull(heights: Terrain.Heights, tanks: { TankLike }, pull: Pull): { TankLike }
	local moved = {}
	local margin = WeaponConfig.PullEdgeMargin
	for _, tank in tanks do
		local dx = pull.x - tank.x
		if tank.alive and math.abs(dx) <= pull.radius and math.abs(dx) > 1e-3 then
			local step = math.sign(dx) * math.min(math.abs(dx), pull.distance)
			tank.x = math.clamp(tank.x + step, margin, Terrain.Width(heights) - margin)
			tank.y = Terrain.GroundBelow(heights, tank.x, tank.y + SETTLE_LIFT)
			table.insert(moved, tank)
		end
	end
	return moved
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * math.clamp(t, 0, 1)
end

local function angleGap(a: number, b: number): number
	return math.abs((a - b + 180) % 360 - 180)
end

-- Peak damage for one tank before damageMul, or nil when the blast misses it.
local function peakFor(blast: Blast, tank: TankLike): number?
	if blast.skip and blast.skip[tank.userId] then
		return nil
	end
	if blast.shape == "Single" then
		return if blast.targetId == tank.userId then blast.damage else nil
	end
	if blast.directId == tank.userId and blast.shape == "Circle" then
		return blast.maxDamage
	end
	local dx = tank.x - blast.x
	-- Measured to the nearest point of the tank's hitbox, so a blast on the turret counts as a direct one.
	local distance =
		Ballistics.HitboxDistance({ id = tank.userId, x = tank.x, y = tank.y, pad = tank.hitPad }, blast.x, blast.y)
	if blast.shape == "Ring" then
		local inner = blast.inner or 0
		if distance < inner or distance > blast.radius then
			return nil
		end
		return lerp(blast.maxDamage, blast.damage, (distance - inner) / math.max(1e-3, blast.radius - inner))
	end
	if blast.shape == "Cone" then
		local cy = tank.y + TankConfig.BodySize.Y / 2 - blast.y
		local reach = math.sqrt(dx * dx + cy * cy)
		if reach > blast.radius + TankConfig.HitRadius then
			return nil
		end
		local bearing = math.deg(math.atan2(cy, dx))
		local slack = math.deg(math.atan2(TankConfig.HitRadius, math.max(reach, 1)))
		if angleGap(bearing, blast.coneAngle or 0) > (blast.coneHalf or 0) + slack then
			return nil
		end
		return lerp(blast.maxDamage, blast.damage, reach / blast.radius)
	end
	if distance > blast.radius then
		return nil
	end
	return blast.damage * (1 - (1 - WeaponConfig.EdgeDamageFraction) * (distance / blast.radius))
end

local function fallDamageFor(drop: number): number
	local fall = TankConfig.Fall
	local beyond = drop - fall.SafeStuds
	return if beyond > 0 then math.min(fall.MaxDamage, math.floor(beyond * fall.DamagePerStud + 0.5)) else 0
end

local function reshape(heights: Terrain.Heights, blast: Blast): (number?, number?)
	local first: number?, last: number?
	for _, circle in blast.carves or {} do
		first, last = widen(first, last, Terrain.Carve(heights, circle[1], circle[2], circle[3]))
	end
	if blast.crater > 0 and blast.effect == "Carve" then
		first, last = widen(first, last, Terrain.Carve(heights, blast.x, blast.y, blast.crater))
	elseif blast.crater > 0 and blast.effect == "Mound" then
		first, last = widen(first, last, BlastOps.Raise(heights, blast.x, blast.crater))
	end
	return first, last
end

-- Reshapes the ground, settles tanks (a long drop hurts, TankConfig.Fall), then damages them. Used unchanged by the planner and at runtime,
-- so the ground clients see after the last blast is exactly the ground the planner simulated.
function BlastOps.Apply(
	heights: Terrain.Heights,
	tanks: { TankLike },
	blast: Blast,
	damageMul: number
): (number?, number?, { Hit })
	local stuck = BlastOps.Find(tanks, blast.stickTo)
	if stuck then
		blast.x, blast.y = stuck.x, stuck.y
	end
	local before: { [TankLike]: number } = {}
	for _, tank in tanks do
		before[tank] = tank.y
	end
	local first, last = reshape(heights, blast)
	BlastOps.Settle(heights, tanks)

	local blastDamages: { [TankLike]: number } = {}
	local reflected = 0
	for _, tank in tanks do
		local peak = if tank.alive then peakFor(blast, tank) else nil
		local scaled = if peak and peak > 0 then peak * damageMul else 0
		local share = if blast.friendly then blast.friendly[tank.userId] else nil
		if share then
			reflected += scaled * (blast.reflect or 0)
			scaled *= share
		end
		blastDamages[tank] = if scaled > 0 then math.clamp(math.floor(scaled + 0.5), 1, WeaponConfig.MaxHitDamage) else 0
	end
	local shooter = if reflected > 0 then BlastOps.Find(tanks, blast.shooterId) else nil
	if shooter then
		blastDamages[shooter] += math.clamp(math.floor(reflected + 0.5), 1, WeaponConfig.MaxHitDamage)
	end

	local hits: { Hit } = {}
	for _, tank in tanks do
		local blastDamage = blastDamages[tank]
		local fallDamage = if tank.alive then fallDamageFor((before[tank] or tank.y) - tank.y) else 0
		if tank.alive and tank.y <= ArenaConfig.MinHeight + TankConfig.Fall.OutStuds then
			fallDamage = tank.armor + tank.health
		end
		if blastDamage + fallDamage > 0 then
			local amount = blastDamage + fallDamage
			local absorbed = math.min(amount, tank.armor)
			local wounds = math.min(amount - absorbed, tank.health)
			tank.armor -= absorbed
			tank.health -= wounds
			amount = absorbed + wounds
			local killed = tank.health <= 0
			if killed then
				tank.alive = false
			end
			table.insert(hits, { tank = tank, damage = amount, killed = killed })
		end
	end
	return first, last, hits
end

return BlastOps
