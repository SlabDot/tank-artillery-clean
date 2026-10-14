--!strict

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local FxArena = require("./FxArena")
local FxBlasts = require("./FxBlasts")
local FxCamera = require("./FxCamera")
local FxLabels = require("./FxLabels")

local FX = SceneryConfig.Fx
local HITS = FX.Hits
local HULL_LIFT = 1.5 * TankConfig.Scale
local POP_HEIGHT = 8 * TankConfig.Scale
local WORD_HEIGHT = 13 * TankConfig.Scale
local MISS_HEIGHT = 6
local LABEL_Z = 2
local BURST_Z = 3

export type HitRow = { userId: number, spot: FxArena.TankSpot, damage: number, lethal: boolean }

local FxHits = {}

local function distanceToHull(spot: FxArena.TankSpot, x: number, y: number): number
	local dx, dy = spot.x - x, spot.y + HULL_LIFT - y
	return math.sqrt(dx * dx + dy * dy)
end

-- Multi-blast weapons land several blasts per shot, so the perfect shot is claimed once per shot and then rests.
local perfectTaken = false
local perfectReadyAt = 0

function FxHits.NewShot()
	perfectTaken = false
end

-- The perfect-shot crosshair's spot on a tank.
function FxHits.PerfectPosition(spot: FxArena.TankSpot): Vector3
	return FxArena.World(spot.x, spot.y + HULL_LIFT, BURST_Z + 1)
end

-- Also returns the enemy tank this blast landed a perfect shot on, if it is the shot's first and the cooldown is over.
function FxHits.Read(hits: any, x: number, y: number): ({ HitRow }, { [number]: boolean }, boolean, FxArena.TankSpot?)
	local rows: { HitRow } = {}
	local hitIds: { [number]: boolean } = {}
	local direct = false
	local perfect: FxArena.TankSpot? = nil
	local closest = HITS.PerfectStuds * TankConfig.Scale
	if type(hits) ~= "table" then
		return rows, hitIds, direct, perfect
	end
	for _, hit in hits do
		local valid = type(hit) == "table" and type(hit.userId) == "number"
		local spot = if valid then FxArena.tankSpots[hit.userId] else nil
		if spot and type(hit.damage) == "number" then
			local lethal = type(hit.health) == "number" and hit.health <= 0
			table.insert(rows, { userId = hit.userId, spot = spot, damage = hit.damage, lethal = lethal })
			hitIds[hit.userId] = true
			local distance = distanceToHull(spot, x, y)
			direct = direct or distance <= HITS.DirectStuds * TankConfig.Scale
			if hit.userId ~= FxArena.lastShooter and hit.damage > 0 and distance <= closest then
				perfect, closest = spot, distance
			end
		end
	end
	if perfect and (perfectTaken or os.clock() < perfectReadyAt) then
		perfect = nil
	elseif perfect then
		perfectTaken = true
		perfectReadyAt = os.clock() + HITS.PerfectCooldown
	end
	return rows, hitIds, direct, perfect
end

-- The perfect-shot moment on a tank, for previewing it (the admin /perfect command).
function FxHits.PreviewPerfect(spot: FxArena.TankSpot)
	FxLabels.Word(FxArena.World(spot.x, spot.y + WORD_HEIGHT, LABEL_Z), "Direct", true)
	FxLabels.StarBurst(FxArena.World(spot.x, spot.y + HULL_LIFT, BURST_Z))
	FxLabels.Perfect(FxHits.PerfectPosition(spot))
end

function FxHits.CloseCalls(x: number, y: number, radius: number, hitIds: { [number]: boolean }): { FxArena.TankSpot }
	local list = {}
	for userId, spot in FxArena.tankSpots do
		if spot.alive and not hitIds[userId] and distanceToHull(spot, x, y) <= radius + HITS.CloseStuds then
			table.insert(list, spot)
		end
	end
	return list
end

local function wordKind(rows: { HitRow }, direct: boolean): (string, boolean)
	local killed, big, selfOnly = false, false, true
	for _, row in rows do
		killed = killed or row.lethal
		big = big or row.damage >= FX.Damage.Big
		selfOnly = selfOnly and row.userId == FxArena.lastShooter
	end
	if killed then
		return "Kill", true
	elseif selfOnly then
		return "Self", false
	elseif direct then
		return "Direct", true
	elseif big then
		return "Big", true
	end
	return "Small", false
end

local function scheduleKillBoom(spot: FxArena.TankSpot)
	local killerId = FxArena.lastShooter
	task.delay(FX.Kill.BoomDelay, function()
		if FxArena.active then
			FxBlasts.KillBoom(spot, killerId)
		end
	end)
end

-- `radius` is the drawn blast's, so the words float above the explosion instead of over it.
function FxHits.Feedback(
	x: number,
	y: number,
	rows: { HitRow },
	closeSpots: { FxArena.TankSpot },
	direct: boolean,
	radius: number,
	perfect: FxArena.TankSpot?
)
	if not FxArena.active then
		return
	end
	local lift = radius * FX.Comic.BlastLift
	local worst: HitRow? = nil
	for _, row in rows do
		FxLabels.Damage(FxArena.World(row.spot.x, row.spot.y + POP_HEIGHT + lift, LABEL_Z), row.damage, row.lethal)
		if not worst or row.damage > worst.damage then
			worst = row
		end
		if row.lethal then
			scheduleKillBoom(row.spot)
		end
	end

	for _, spot in closeSpots do
		FxLabels.Word(FxArena.World(spot.x, spot.y + POP_HEIGHT, LABEL_Z), "Close", false)
	end

	if worst then
		local kind, big = wordKind(rows, direct)
		local spot = worst.spot
		-- A kill gets the K.O. splash (QuipController) in place of a comic word.
		if kind ~= "Kill" then
			FxLabels.Word(FxArena.World(spot.x, spot.y + WORD_HEIGHT + lift, LABEL_Z), kind, big)
		end
		if big and kind ~= "Kill" then
			FxLabels.StarBurst(FxArena.World(spot.x, spot.y + HULL_LIFT, BURST_Z))
		end
		if perfect then
			FxLabels.Perfect(FxHits.PerfectPosition(perfect))
		end
		if kind == "Kill" then
			FxCamera.Flash()
			FxCamera.Punch(FX.Camera.PunchStuds)
		end
	elseif #closeSpots == 0 and FxArena.rng:NextNumber() < HITS.MissWordChance then
		FxLabels.Word(FxArena.World(x, y + MISS_HEIGHT + lift, LABEL_Z), "Miss", false)
	end
end

return FxHits
