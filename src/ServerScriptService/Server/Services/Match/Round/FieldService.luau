--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local AirdropConfig = require("@game/ReplicatedStorage/Shared/Config/Match/AirdropConfig")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local Airdrop = require("@game/ReplicatedStorage/Shared/Util/Match/Airdrop")
local Field = require("@game/ReplicatedStorage/Shared/Util/Match/Field")
local FieldConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FieldConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local FieldState = Packet("FieldState")
local AirdropCollected = Packet("AirdropCollected")

local GROUND_SAMPLES = 5
local AIRDROP = "AirdropCrate"
-- A crate's centre rests this share of its radius over the ground under it.
local CRATE_REST = 0.5
local VOID = ArenaConfig.MinHeight + TankConfig.Fall.OutStuds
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

local function isAirdrop(object: Field.Object): boolean
	return object.kind == AIRDROP
end

local function countOf(field: MatchField, airdrops: boolean): number
	local count = 0
	for _, object in field.objects do
		if isAirdrop(object) == airdrops then
			count += 1
		end
	end
	return count
end

local function crateY(heights: Terrain.Heights, x: number, from: number): number
	return Terrain.GroundBelow(heights, x, from) + AirdropConfig.Radius * CRATE_REST
end

-- A spot on solid ground clear of the map edges, the tanks and the other objects, or nil when there is none.
local function crateSpot(field: MatchField): number?
	local heights = Loader.ArenaService:Heights(field.matchId)
	local width = Terrain.Width(heights)
	local taken = points(field)
	for _ = 1, FieldConfig.Placement.Attempts do
		local x = rng:NextNumber(AirdropConfig.EdgeMargin, width - AirdropConfig.EdgeMargin)
		local ground = Terrain.HeightAt(heights, x)
		local open = ground > VOID
		for _, tank in Loader.ArenaService:Tanks(field.matchId) do
			if tank.alive and math.abs(tank.x - x) < AirdropConfig.TankClearance then
				open = false
			end
		end
		for _, point in taken do
			local gap = point.extent + AirdropConfig.Radius + FieldConfig.Placement.Gap
			if distance(x - point.x, ground - point.y) < gap then
				open = false
			end
		end
		if open then
			return x
		end
	end
	return nil
end

local function pickContents(): AirdropConfig.Contents
	local total = 0
	for _, contents in AirdropConfig.Order do
		total += AirdropConfig.Weights[contents] or 0
	end
	local roll = rng:NextNumber() * total
	for _, contents in AirdropConfig.Order do
		roll -= AirdropConfig.Weights[contents] or 0
		if roll <= 0 then
			return contents
		end
	end
	return AirdropConfig.Order[1]
end

local function droppable(id: string): boolean
	local weapon = WeaponConfig.Weapons[id]
	return weapon ~= nil and weapon.ammo ~= nil and (AirdropConfig.IncludePaid or not weapon.paid)
end

-- A limited weapon `tank` has no shots of: a rarity picked by its weight among those that have one, then one of its
-- weapons. Nil when it has them all.
local function pickWeapon(tank: any): string?
	local byRarity: { [string]: { string } } = {}
	-- A spent card of the current hand is taken back at the next deal, and the crate's shot with it.
	local dealt = Loader.DraftService:Granted(tank)
	for id, weapon in WeaponConfig.Weapons do
		local open = (tank.ammo[id] or 0) <= 0 and not table.find(dealt, id)
		if droppable(id) and open and (AirdropConfig.RarityWeights[weapon.rarity] or 0) > 0 then
			byRarity[weapon.rarity] = byRarity[weapon.rarity] or {}
			table.insert(byRarity[weapon.rarity], id)
		end
	end
	local rarities: { string } = {}
	local total = 0
	for _, info in WeaponConfig.Rarities do
		if byRarity[info.id] then
			table.insert(rarities, info.id)
			total += AirdropConfig.RarityWeights[info.id]
		end
	end
	local roll = rng:NextNumber() * total
	for _, rarity in rarities do
		roll -= AirdropConfig.RarityWeights[rarity]
		if roll <= 0 or rarity == rarities[#rarities] then
			local ids = byRarity[rarity]
			return ids[rng:NextInteger(1, #ids)]
		end
	end
	return nil
end

-- Gives `tank` the crate's contents; what it got, for the clients' pickup popup. In Sudden Death armor stays gone, so
-- an Armor crate repairs instead.
local function grant(object: Field.Object, tank: any): { [string]: any }
	local contents = object.contents
	if contents == "Armor" and Loader.TurnService:IsSuddenDeath(tank.matchId) then
		contents = "Health"
	end
	if contents == "Weapon" then
		local forced = object.weaponId
		local id = if forced and droppable(forced) then forced else pickWeapon(tank)
		if id then
			tank.unlocked[id] = true
			tank.ammo[id] = (tank.ammo[id] or 0) + AirdropConfig.WeaponUses
			return { contents = "Weapon", weaponId = id, amount = AirdropConfig.WeaponUses }
		end
		-- It already holds every weapon a crate could give, so it gets a repair instead.
		contents = "Health"
	end
	if contents == "Armor" and tank.maxArmor > 0 then
		local before = tank.armor
		tank.armor = math.min(tank.maxArmor, tank.armor + math.ceil(tank.maxArmor * AirdropConfig.ArmorFraction))
		if AirdropConfig.ArmorRefuels then
			tank.fuel = tank.maxFuel
		end
		return { contents = "Armor", amount = tank.armor - before }
	end
	local before = tank.health
	tank.health = math.min(tank.maxHealth, tank.health + math.ceil(tank.maxHealth * AirdropConfig.HealFraction))
	return { contents = "Health", amount = tank.health - before }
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

local function countKind(field: MatchField, kind: FieldConfig.Kind): number
	local count = 0
	for _, object in field.objects do
		if object.kind == kind then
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
		local blocked = (spec.damageMul ~= nil and damageBubbles(field) >= FieldConfig.MaxDamageBubbles)
			or (kind == "WarpGates" and countKind(field, kind) >= FieldConfig.MaxWarpGates)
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
			contents = object.contents,
			droppedAt = object.droppedAt,
			paused = object.paused,
		})
	end
	Loader.RoundService:Fire(matchId, FieldState, { round = round, objects = list })
end

-- Called by TurnService before the first turn of every round of match `matchId`, so nothing appears or vanishes
-- mid-shot. With `drops`, an airdrop may come; returns how long that turn should wait: an airdrop dropped now holds it
-- until the crate has landed.
function FieldService:BeginRound(matchId: number, number: number, drops: boolean): number
	local field = fieldOf(matchId)
	field.round = number
	local objects = field.objects
	for index = #objects, 1, -1 do
		if objects[index].untilRound < number then
			table.remove(objects, index)
		end
	end
	local roomy = countOf(field, false) < FieldConfig.MaxActive
	if number >= FieldConfig.FirstRound and roomy and rng:NextNumber() < FieldConfig.SpawnChance then
		local kind = pickKind(field)
		local object = if kind then spawn(field, kind) else nil
		if object then
			log:Debug("match %d round %d: spawned %s", matchId, number, object.kind)
		end
	end
	local hold = 0
	local practice = Loader.RoundService:PracticeKind(matchId)
	local allowed = drops and practice ~= "First" and not Loader.RoundService:IsTestRange(matchId)
	local room = countOf(field, true) < AirdropConfig.MaxActive
	if allowed and number >= AirdropConfig.FirstRound and room and rng:NextNumber() < AirdropConfig.Chance then
		local crate = self:DropAirdrop(matchId, nil, nil, true)
		if crate then
			crate.paused = true
			local timeline = Airdrop.Timeline(Loader.ArenaService:Heights(matchId), crate.y)
			hold = timeline.settledAt + AirdropConfig.PausePad
		end
	end
	self:Settle(matchId, true)
	self:Broadcast(matchId)
	return hold
end

-- Removes collected object `id`; an airdrop crate gives `collector` (the tank that shot or drove into it) its
-- contents. Returns the object, or nil when it was already gone.
function FieldService:Collect(matchId: number, id: number, collector: any?): Field.Object?
	local field = fields[matchId]
	if not field then
		return nil
	end
	for index, object in field.objects do
		if object.id == id then
			table.remove(field.objects, index)
			if isAirdrop(object) and collector and collector.alive then
				local got = grant(object, collector)
				Loader.ArenaService:SendTank(collector)
				got.id, got.x, got.y, got.userId = object.id, object.x, object.y, collector.userId
				Loader.RoundService:Fire(matchId, AirdropCollected, got)
				log:Info("match %d: %s collected an airdrop (%s)", matchId, tostring(collector.name), got.contents)
			end
			self:Broadcast(matchId)
			return object
		end
	end
	return nil
end

-- Drops a crate (random contents unless given; `weaponId` forces a Weapon crate's weapon) on open ground. Broadcasts
-- unless `quiet`. Returns the crate, or nil when there is no room.
function FieldService:DropAirdrop(
	matchId: number,
	contents: AirdropConfig.Contents?,
	weaponId: string?,
	quiet: boolean?
): Field.Object?
	local field = fieldOf(matchId)
	local x = crateSpot(field)
	if not x then
		return nil
	end
	local heights = Loader.ArenaService:Heights(matchId)
	nextId += 1
	local object: Field.Object = {
		id = nextId,
		kind = AIRDROP,
		x = x,
		y = crateY(heights, x, ArenaConfig.MaxHeight),
		untilRound = field.round + AirdropConfig.Lifetime - 1,
		contents = contents or pickContents(),
		weaponId = weaponId,
		droppedAt = workspace:GetServerTimeNow(),
	}
	table.insert(field.objects, object)
	log:Debug("match %d round %d: airdrop %s at x %.0f", matchId, field.round, tostring(object.contents), x)
	if not quiet then
		self:Broadcast(matchId)
	end
	return object
end

-- Crates rest on the ground: after blasts they drop onto whatever is left under them, and one over the void is lost.
function FieldService:Settle(matchId: number, quiet: boolean?)
	local field = fields[matchId]
	if not field then
		return
	end
	local heights = Loader.ArenaService:Heights(matchId)
	local changed = false
	for index = #field.objects, 1, -1 do
		local object = field.objects[index]
		if isAirdrop(object) then
			local y = crateY(heights, object.x, object.y)
			if y - AirdropConfig.Radius * CRATE_REST <= VOID then
				table.remove(field.objects, index)
				changed = true
			elseif math.abs(y - object.y) > 0.05 then
				object.y = y
				changed = true
			end
		end
	end
	if changed and not quiet then
		self:Broadcast(matchId)
	end
end

-- A tank driving into a crate collects it.
function FieldService:DriveOver(matchId: number, tank: any)
	local field = fields[matchId]
	if not field or not tank.alive then
		return
	end
	local reach = AirdropConfig.Reach
	for _, object in table.clone(field.objects) do
		if isAirdrop(object) and math.abs(object.x - tank.x) <= reach and math.abs(object.y - tank.y) <= reach * 2 then
			self:Collect(matchId, object.id, tank)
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
