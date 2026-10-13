--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local Field = require("@game/ReplicatedStorage/Shared/Util/Match/Field")
local FieldConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FieldConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")

local FieldState = Packet("FieldState")

local GROUND_SAMPLES = 5
local TUNNEL_DIRECTIONS = { { 0, 1 }, { 1, 0 }, { -1, 0 } }

type Point = { x: number, y: number, extent: number }
-- One match's field objects; every match in this server has its own.
type MatchField = { matchId: number, objects: { Field.Object }, round: number }

local FieldService = {}

local log = Log.new("FieldService")
local rng = Random.new()
local fields: { [number]: MatchField } = {}
local nextId = 0

local function fieldOf(matchId: number): MatchField
	local field = fields[matchId]
	if not field then
		field = { matchId = matchId, objects = {}, round = 0 }
		fields[matchId] = field
	end
	return field
end

local function distance(dx: number, dy: number): number
	return math.sqrt(dx * dx + dy * dy)
end

local function extentOf(kind: FieldConfig.Kind): number
	local spec = FieldConfig.Objects[kind]
	return spec.radius or math.max(spec.halfWidth or 0, spec.halfHeight or 0)
end

local function points(field: MatchField): { Point }
	local list = {}
	for _, object in field.objects do
		local extent = extentOf(object.kind)
		table.insert(list, { x = object.x, y = object.y, extent = extent })
		if object.x2 and object.y2 then
			table.insert(list, { x = object.x2, y = object.y2, extent = extent })
		end
	end
	return list
end

local function clear(field: MatchField, x: number, y: number, extent: number, taken: { Point }): boolean
	local placement = FieldConfig.Placement
	for _, tank in Loader.ArenaService:Tanks(field.matchId) do
		if tank.alive then
			local bodyY = tank.y + TankConfig.BodySize.Y
			local muzzleX, muzzleY = Ballistics.Muzzle(tank.x, bodyY, tank.angle)
			if distance(x - tank.x, y - bodyY) < placement.TankClearance + extent then
				return false
			end
			if distance(x - muzzleX, y - muzzleY) < placement.MuzzleClearance + extent then
				return false
			end
		end
	end
	for _, point in taken do
		if distance(x - point.x, y - point.y) < point.extent + extent + placement.Gap then
			return false
		end
	end
	return true
end

-- A random open-air spot for something `extent` wide, or nil when the field has no room.
local function findSpot(
	field: MatchField,
	extent: number,
	taken: { Point },
	awayFromX: number?,
	minGap: number?
): (number?, number?)
	local placement = FieldConfig.Placement
	local heights = Loader.ArenaService:Heights(field.matchId)
	local width = Terrain.Width(heights)
	for _ = 1, placement.Attempts do
		local x = rng:NextNumber(placement.EdgeMargin, width - placement.EdgeMargin)
		if awayFromX and minGap and math.abs(x - awayFromX) < minGap then
			continue
		end
		local ground = 0
		for sample = 0, GROUND_SAMPLES - 1 do
			local at = x - extent + 2 * extent * sample / (GROUND_SAMPLES - 1)
			ground = math.max(ground, Terrain.HeightAt(heights, math.clamp(at, 0, width)))
		end
		local y = ground + extent + rng:NextNumber(placement.MinAir, placement.MaxAir)
		if y + extent <= ArenaConfig.MaxHeight and clear(field, x, y, extent, taken) then
			return x, y
		end
	end
	return nil, nil
end

local function damageBubbles(field: MatchField): number
	local count = 0
	for _, object in field.objects do
		if FieldConfig.Objects[object.kind].damageMul then
			count += 1
		end
	end
	return count
end

-- A stage can make Repair Orbs more common (its `repairOrbs` multiplier).
local function weightOf(field: MatchField, kind: FieldConfig.Kind): number
	local weight = FieldConfig.Objects[kind].weight
	local stage: any = Loader.RoundService:Stage(field.matchId)
	if kind == "RepairOrb" and stage and type(stage.repairOrbs) == "number" then
		weight *= stage.repairOrbs
	end
	return weight
end

local function pickKind(field: MatchField): FieldConfig.Kind?
	local eligible: { FieldConfig.Kind } = {}
	local total = 0
	for _, kind in FieldConfig.Order do
		local spec = FieldConfig.Objects[kind]
		local blocked = spec.damageMul ~= nil and damageBubbles(field) >= FieldConfig.MaxDamageBubbles
		local weight = weightOf(field, kind)
		if field.round >= spec.earliest and weight > 0 and not blocked then
			table.insert(eligible, kind)
			total += weight
		end
	end
	local roll = rng:NextNumber() * total
	for _, kind in eligible do
		roll -= weightOf(field, kind)
		if roll <= 0 then
			return kind
		end
	end
	return eligible[#eligible]
end

local function spawn(field: MatchField, kind: FieldConfig.Kind): Field.Object?
	local extent = extentOf(kind)
	local taken = points(field)
	local x, y = findSpot(field, extent, taken)
	if not x or not y then
		return nil
	end
	nextId += 1
	local object: Field.Object = { id = nextId, kind = kind, x = x, y = y, untilRound = field.round + FieldConfig.Lifetime - 1 }
	if kind == "WarpGates" then
		table.insert(taken, { x = x, y = y, extent = extent })
		local x2, y2 = findSpot(field, extent, taken, x, FieldConfig.Objects["WarpGates"].minGap)
		if not x2 or not y2 then
			return nil
		end
		object.x2, object.y2 = x2, y2
	elseif kind == "WindTunnel" then
		local direction = TUNNEL_DIRECTIONS[rng:NextInteger(1, #TUNNEL_DIRECTIONS)]
		object.dirX, object.dirY = direction[1], direction[2]
	end
	table.insert(field.objects, object)
	return object
end

function FieldService:Objects(matchId: number): { Field.Object }
	local field = fields[matchId]
	return if field then field.objects else {}
end

function FieldService:Broadcast(matchId: number)
	local field = fieldOf(matchId)
	local round = field.round
	local list = {}
	for _, object in field.objects do
		table.insert(list, {
			id = object.id,
			kind = object.kind,
			x = object.x,
			y = object.y,
			x2 = object.x2,
			y2 = object.y2,
			dirX = object.dirX,
			dirY = object.dirY,
			roundsLeft = object.untilRound - round + 1,
		})
	end
	Loader.RoundService:Fire(matchId, FieldState, { round = round, objects = list })
end

-- Called by TurnService before the first turn of every round of match `matchId`, so nothing appears or vanishes
-- mid-shot.
function FieldService:BeginRound(matchId: number, number: number)
	local field = fieldOf(matchId)
	field.round = number
	local objects = field.objects
	for index = #objects, 1, -1 do
		if objects[index].untilRound < number then
			table.remove(objects, index)
		end
	end
	local roomy = #objects < FieldConfig.MaxActive
	if number >= FieldConfig.FirstRound and roomy and rng:NextNumber() < FieldConfig.SpawnChance then
		local kind = pickKind(field)
		local object = if kind then spawn(field, kind) else nil
		if object then
			log:Debug("match %d round %d: spawned %s", matchId, number, object.kind)
		end
	end
	self:Broadcast(matchId)
end

function FieldService:Collect(matchId: number, id: number)
	local field = fields[matchId]
	if not field then
		return
	end
	for index, object in field.objects do
		if object.id == id then
			table.remove(field.objects, index)
			self:Broadcast(matchId)
			return
		end
	end
end

function FieldService:Init() end

function FieldService:Start()
	GameEvents.RoundStarted:Connect(function(matchId: number)
		fields[matchId] = nil
		self:Broadcast(matchId)
	end)
	GameEvents.RoundEnded:Connect(function(matchId: number)
		fields[matchId] = nil
		self:Broadcast(matchId)
		fields[matchId] = nil
	end)
	GameEvents.MatchClosed:Connect(function(matchId: number)
		fields[matchId] = nil
	end)
end

return FieldService
