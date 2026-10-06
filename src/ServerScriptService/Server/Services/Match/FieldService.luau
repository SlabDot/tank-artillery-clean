--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local Field = require(ReplicatedStorage.Shared.Util.Field)
local FieldConfig = require(ReplicatedStorage.Shared.Config.FieldConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)

local FieldState = Packet("FieldState")

local GROUND_SAMPLES = 5
local TUNNEL_DIRECTIONS = { { 0, 1 }, { 1, 0 }, { -1, 0 } }

type Point = { x: number, y: number, extent: number }

local FieldService = {}

local log = Log.new("FieldService")
local rng = Random.new()
local objects: { Field.Object } = {}
local nextId = 0
local round = 0

local function distance(dx: number, dy: number): number
	return math.sqrt(dx * dx + dy * dy)
end

local function extentOf(kind: FieldConfig.Kind): number
	local spec = FieldConfig.Objects[kind]
	return spec.radius or math.max(spec.halfWidth or 0, spec.halfHeight or 0)
end

local function points(): { Point }
	local list = {}
	for _, object in objects do
		local extent = extentOf(object.kind)
		table.insert(list, { x = object.x, y = object.y, extent = extent })
		if object.x2 and object.y2 then
			table.insert(list, { x = object.x2, y = object.y2, extent = extent })
		end
	end
	return list
end

local function clear(x: number, y: number, extent: number, taken: { Point }): boolean
	local placement = FieldConfig.Placement
	for _, tank in Loader.ArenaService:Tanks() do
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
local function findSpot(extent: number, taken: { Point }, awayFromX: number?, minGap: number?): (number?, number?)
	local placement = FieldConfig.Placement
	local heights = Loader.ArenaService:Heights()
	local width = Terrain.Width()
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
		if y + extent <= ArenaConfig.MaxHeight and clear(x, y, extent, taken) then
			return x, y
		end
	end
	return nil, nil
end

local function damageBubbles(): number
	local count = 0
	for _, object in objects do
		if FieldConfig.Objects[object.kind].damageMul then
			count += 1
		end
	end
	return count
end

local function pickKind(): FieldConfig.Kind?
	local eligible: { FieldConfig.Kind } = {}
	local total = 0
	for _, kind in FieldConfig.Order do
		local spec = FieldConfig.Objects[kind]
		local blocked = spec.damageMul ~= nil and damageBubbles() >= FieldConfig.MaxDamageBubbles
		if round >= spec.earliest and spec.weight > 0 and not blocked then
			table.insert(eligible, kind)
			total += spec.weight
		end
	end
	local roll = rng:NextNumber() * total
	for _, kind in eligible do
		roll -= FieldConfig.Objects[kind].weight
		if roll <= 0 then
			return kind
		end
	end
	return eligible[#eligible]
end

local function spawn(kind: FieldConfig.Kind): Field.Object?
	local extent = extentOf(kind)
	local taken = points()
	local x, y = findSpot(extent, taken)
	if not x or not y then
		return nil
	end
	nextId += 1
	local object: Field.Object = { id = nextId, kind = kind, x = x, y = y, untilRound = round + FieldConfig.Lifetime - 1 }
	if kind == "WarpGates" then
		table.insert(taken, { x = x, y = y, extent = extent })
		local x2, y2 = findSpot(extent, taken, x, FieldConfig.Objects["WarpGates"].minGap)
		if not x2 or not y2 then
			return nil
		end
		object.x2, object.y2 = x2, y2
	elseif kind == "WindTunnel" then
		local direction = TUNNEL_DIRECTIONS[rng:NextInteger(1, #TUNNEL_DIRECTIONS)]
		object.dirX, object.dirY = direction[1], direction[2]
	end
	table.insert(objects, object)
	return object
end

function FieldService:Objects(): { Field.Object }
	return objects
end

function FieldService:Broadcast()
	local list = {}
	for _, object in objects do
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
	FieldState:Fire({ round = round, objects = list })
end

-- Called by TurnService before the first turn of every round, so nothing appears or vanishes mid-shot.
function FieldService:BeginRound(number: number)
	round = number
	for index = #objects, 1, -1 do
		if objects[index].untilRound < round then
			table.remove(objects, index)
		end
	end
	local roomy = #objects < FieldConfig.MaxActive
	if round >= FieldConfig.FirstRound and roomy and rng:NextNumber() < FieldConfig.SpawnChance then
		local kind = pickKind()
		local object = if kind then spawn(kind) else nil
		if object then
			log:Debug("round %d: spawned %s", round, object.kind)
		end
	end
	self:Broadcast()
end

function FieldService:Collect(id: number)
	for index, object in objects do
		if object.id == id then
			table.remove(objects, index)
			self:Broadcast()
			return
		end
	end
end

function FieldService:Init() end

function FieldService:Start()
	GameEvents.RoundStarted:Connect(function()
		table.clear(objects)
		round = 0
		self:Broadcast()
	end)
	GameEvents.RoundEnded:Connect(function()
		table.clear(objects)
		round = 0
		self:Broadcast()
	end)
end

return FieldService
