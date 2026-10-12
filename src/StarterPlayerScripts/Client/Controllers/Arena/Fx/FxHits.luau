--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.Match.TankConfig)
local FxArena = require(script.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent:WaitForChild("FxBlasts"))
local FxCamera = require(script.Parent:WaitForChild("FxCamera"))
local FxLabels = require(script.Parent:WaitForChild("FxLabels"))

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

function FxHits.Read(hits: any, x: number, y: number): ({ HitRow }, { [number]: boolean }, boolean)
	local rows: { HitRow } = {}
	local hitIds: { [number]: boolean } = {}
	local direct = false
	if type(hits) ~= "table" then
		return rows, hitIds, direct
	end
	for _, hit in hits do
		local valid = type(hit) == "table" and type(hit.userId) == "number"
		local spot = if valid then FxArena.tankSpots[hit.userId] else nil
		if spot and type(hit.damage) == "number" then
			local lethal = type(hit.health) == "number" and hit.health <= 0
			table.insert(rows, { userId = hit.userId, spot = spot, damage = hit.damage, lethal = lethal })
			hitIds[hit.userId] = true
			direct = direct or distanceToHull(spot, x, y) <= HITS.DirectStuds * TankConfig.Scale
		end
	end
	return rows, hitIds, direct
end

-- The perfect-shot moment on a tank, for previewing it (the admin /perfect command).
function FxHits.PreviewPerfect(spot: FxArena.TankSpot)
	FxLabels.Word(FxArena.World(spot.x, spot.y + WORD_HEIGHT, LABEL_Z), "Direct", true)
	FxLabels.StarBurst(FxArena.World(spot.x, spot.y + HULL_LIFT, BURST_Z))
	FxLabels.Perfect(FxArena.World(spot.x, spot.y + HULL_LIFT, BURST_Z + 1))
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
	radius: number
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
		FxLabels.Word(FxArena.World(spot.x, spot.y + WORD_HEIGHT + lift, LABEL_Z), kind, big)
		if big then
			FxLabels.StarBurst(FxArena.World(spot.x, spot.y + HULL_LIFT, BURST_Z))
		end
		if direct then
			FxLabels.Perfect(FxArena.World(spot.x, spot.y + HULL_LIFT, BURST_Z + 1))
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
