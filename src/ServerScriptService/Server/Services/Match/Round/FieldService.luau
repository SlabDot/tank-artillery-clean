--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local AirdropConfig = require("@game/ReplicatedStorage/Shared/Config/Match/AirdropConfig")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local Airdrop = require("@game/ReplicatedStorage/Shared/Util/Match/Airdrop")
local Field = require("@game/ReplicatedStorage/Shared/Util/Match/Field")
local FieldConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FieldConfig")
local MatchOffersConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/MatchOffersConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local FieldState = Packet("FieldState")
local AirdropCollected = Packet("AirdropCollected")
local Notify = Packet("Notify")
local CallAirdrop = Packet("CallAirdrop")

local AIRDROP = "AirdropCrate"
-- A crate's centre rests this share of its radius over the ground under it.
local CRATE_REST = 0.5
local VOID = ArenaConfig.MinHeight + TankConfig.Fall.OutStuds
local TUNNEL_DIRECTIONS = { { 0, 1 }, { 1, 0 }, { -1, 0 } }
local CALL_GAP = 0.5
-- Set on a destroyed player while they may buy an airdrop call (MatchOffersConfig.SpectatorAirdrop); HudSpectate
-- reads it.
local CALL_READY_ATTRIBUTE = "AirdropCallReady"
local CALLED_TEXT = "%s called in an airdrop!"
local CALL_NO_ROOM_TEXT = "No open ground for a crate right now. Your Medals are back."
local CALL_NOT_NOW_TEXT = "You can call an airdrop while you spectate."
local CALL_NO_DROPS_TEXT = "No airdrops in this match now."
local CALL_WAIT_TEXT = "Your last airdrop hasn't landed yet."
local CALL_FULL_TEXT = "Too many crates are down. Try again later."
local CALL_MEDALS_TEXT = "You need %d Medals to call an airdrop"
local CALL_LOST_TEXT = "Your airdrop could not land: +%d Medals back"

export type Payment = "Robux" | "Medals"
type Point = { x: number, y: number, extent: number }
type Call = { player: Player, paid: Payment }
-- One match's field objects; every match in this server has its own. `pending` holds the spectators' paid calls
-- landing next round, `landsAt` when each caller's last crate lands (math.huge while it is still pending), `flagged`
-- who has CALL_READY_ATTRIBUTE.
type MatchField = {
	matchId: number,
	objects: { Field.Object },
	round: number,
	pending: { Call },
	landsAt: { [Player]: number },
	flagged: { [Player]: boolean },
}

local FieldService = {}

local log = Log.new("FieldService")
local rng = Random.new()
local fields: { [number]: MatchField } = {}
local nextId = 0

local function fieldOf(matchId: number): MatchField
	local field = fields[matchId]
	if not field then
		field = { matchId = matchId, objects = {}, round = 0, pending = {}, landsAt = {}, flagged = {} }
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

-- The highest ground under the span, every column of it, so a thin ridge between samples is never missed.
local function skyline(heights: Terrain.Heights, from: number, to: number): number
	local top = ArenaConfig.MinHeight
	for column = Terrain.ColumnOf(heights, from), Terrain.ColumnOf(heights, to) do
		top = math.max(top, heights[column])
	end
	return top
end

-- Where the shots fly: from the leftmost to the rightmost living tank (at least MinLane apart), plus LaneOverhang.
local function laneOf(field: MatchField, width: number): (number, number)
	local placement = FieldConfig.Placement
	local lo, hi = math.huge, -math.huge
	for _, tank in Loader.ArenaService:Tanks(field.matchId) do
		if tank.alive then
			lo, hi = math.min(lo, tank.x), math.max(hi, tank.x)
		end
	end
	if lo > hi then
		lo, hi = width / 2, width / 2
	end
	local reach = placement.LaneOverhang + math.max(0, placement.MinLane - (hi - lo)) / 2
	return math.max(placement.EdgeMargin, lo - reach), math.min(width - placement.EdgeMargin, hi + reach)
end

local function sidewaysGap(x: number, taken: { Point }): number
	local nearest = math.huge
	for _, point in taken do
		nearest = math.min(nearest, math.abs(x - point.x))
	end
	return nearest
end

-- An open-air spot in the shot lane for something `extent` wide, the farthest sideways from the other objects of the
-- few tried, or nil when the field has no room.
local function findSpot(
	field: MatchField,
	extent: number,
	taken: { Point },
	awayFromX: number?,
	minGap: number?
): (number?, number?)
	local placement = FieldConfig.Placement
	local heights = Loader.ArenaService:Heights(field.matchId)
	local left, right = laneOf(field, Terrain.Width(heights))
	local bestX: number?, bestY: number? = nil, nil
	local bestGap = -1
	local found = 0
	for _ = 1, placement.Attempts do
		local x = rng:NextNumber(left, right)
		if awayFromX and minGap and math.abs(x - awayFromX) < minGap then
			continue
		end
		local y = skyline(heights, x - extent, x + extent) + extent + rng:NextNumber(placement.MinAir, placement.MaxAir)
		if y + extent <= ArenaConfig.MaxHeight and clear(field, x, y, extent, taken) then
			local gap = sidewaysGap(x, taken)
			if gap > bestGap then
				bestX, bestY, bestGap = x, y, gap
			end
			found += 1
			if found >= placement.Candidates then
				break
			end
		end
	end
	return bestX, bestY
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

local function crateOpen(field: MatchField, heights: Terrain.Heights, taken: { Point }, x: number): boolean
	local ground = Terrain.HeightAt(heights, x)
	if ground <= VOID then
		return false
	end
	for _, tank in Loader.ArenaService:Tanks(field.matchId) do
		if tank.alive and math.abs(tank.x - x) < AirdropConfig.TankClearance then
			return false
		end
	end
	for _, point in taken do
		local gap = point.extent + AirdropConfig.Radius + FieldConfig.Placement.Gap
		if distance(x - point.x, ground - point.y) < gap then
			return false
		end
	end
	return true
end

-- A random spot on solid ground clear of the map edges, the tanks and the other objects, or nil when there is none.
local function crateSpot(field: MatchField): number?
	local heights = Loader.ArenaService:Heights(field.matchId)
	local width = Terrain.Width(heights)
	local taken = points(field)
	for _ = 1, FieldConfig.Placement.Attempts do
		local x = rng:NextNumber(AirdropConfig.EdgeMargin, width - AirdropConfig.EdgeMargin)
		if crateOpen(field, heights, taken, x) then
			return x
		end
	end
	return nil
end

local function dropsAllowed(matchId: number): boolean
	return Loader.RoundService:PracticeKind(matchId) ~= "First" and not Loader.RoundService:IsTestRange(matchId)
end

-- Why `player` may not call in an airdrop in `field`'s match now, or nil when they may.
local function callBlocked(field: MatchField, player: Player): string?
	local matchId = field.matchId
	local match = Loader.RoundService:MatchOf(player)
	if not match or match.id ~= matchId or match.phase ~= "Active" or Loader.RoundService:IsDecided(matchId) then
		return CALL_NOT_NOW_TEXT
	end
	if Loader.RoundService:GetStatus(player, matchId) ~= "Dead" then
		return CALL_NOT_NOW_TEXT
	end
	if not dropsAllowed(matchId) or Loader.TurnService:IsSuddenDeath(matchId) then
		return CALL_NO_DROPS_TEXT
	end
	if (field.landsAt[player] or 0) > workspace:GetServerTimeNow() then
		return CALL_WAIT_TEXT
	end
	if countOf(field, true) + #field.pending >= AirdropConfig.MaxActive then
		return CALL_FULL_TEXT
	end
	return nil
end

local function flagCaller(field: MatchField, player: Player, ready: boolean)
	if ready then
		field.flagged[player] = true
	else
		field.flagged[player] = nil
	end
	if player.Parent then
		player:SetAttribute(CALL_READY_ATTRIBUTE, if ready then true else nil)
	end
end

local function refreshCalls(field: MatchField)
	local seen: { [Player]: boolean } = {}
	for _, player in Loader.RoundService:GetPlayers(field.matchId) do
		seen[player] = true
		flagCaller(field, player, callBlocked(field, player) == nil)
	end
	for player in table.clone(field.flagged) do
		if not seen[player] then
			flagCaller(field, player, false)
		end
	end
end

-- A paid call whose crate could not land: its price comes back as Medals, a Robux one at its Robux amount.
local function refundCall(call: Call)
	local player = call.player
	if not player.Parent then
		log:Info("%s left before their %s airdrop call could be refunded; no refund", player.Name, tostring(call.paid))
		return
	end
	local offer = MatchOffersConfig.SpectatorAirdrop
	local robux = call.paid == "Robux"
	local medals = if robux then offer.Robux else offer.Medals
	local source = if robux then "RobuxRefund:SpectatorAirdrop" else "SpectatorAirdropRefund"
	Loader.CurrencyService:Grant(player, "Medals", medals, source)
	Notify:FireClient(player, { text = string.format(CALL_LOST_TEXT, medals), kind = "info" })
end

local function resetField(matchId: number)
	local field = fields[matchId]
	if field then
		for _, call in field.pending do
			refundCall(call)
		end
		table.clear(field.pending)
		for player in table.clone(field.flagged) do
			flagCaller(field, player, false)
		end
	end
	fields[matchId] = nil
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

-- A new crate at a random spot on open ground; nil when there is no room.
local function dropCrate(field: MatchField, contents: AirdropConfig.Contents?, weaponId: string?): Field.Object?
	local x = crateSpot(field)
	if not x then
		return nil
	end
	local heights = Loader.ArenaService:Heights(field.matchId)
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
	log:Debug("match %d round %d: airdrop %s at x %.0f", field.matchId, field.round, tostring(object.contents), x)
	return object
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

local function fieldPayload(field: MatchField): { [string]: any }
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
	return { round = round, objects = list }
end

function FieldService:Broadcast(matchId: number)
	local field = fieldOf(matchId)
	Loader.RoundService:Fire(matchId, FieldState, fieldPayload(field))
	refreshCalls(field)
end

-- Match `matchId`'s field as it stands, to one player who starts seeing it mid-match (a watcher).
function FieldService:SendState(player: Player, matchId: number)
	local field = fields[matchId]
	if field then
		FieldState:FireClient(player, fieldPayload(field))
	end
end

-- The crates spectators paid for land now; a call with no room or no ground is refunded.
local function landCalls(field: MatchField, open: boolean): ({ Field.Object }, { [Player]: Field.Object })
	local crates: { Field.Object } = {}
	local called: { [Player]: Field.Object } = {}
	for _, call in field.pending do
		local room = countOf(field, true) < AirdropConfig.MaxActive
		local crate = if open and room then dropCrate(field, nil, nil) else nil
		if crate then
			table.insert(crates, crate)
			called[call.player] = crate
		else
			field.landsAt[call.player] = nil
			refundCall(call)
		end
	end
	table.clear(field.pending)
	return crates, called
end

-- Starts `crates` falling and returns how long the next turn waits for them to land.
local function arrive(field: MatchField, crates: { Field.Object }, called: { [Player]: Field.Object }): number
	local matchId = field.matchId
	local hold = 0
	local heights = Loader.ArenaService:Heights(matchId)
	for _, crate in crates do
		crate.paused = true
		hold = math.max(hold, Airdrop.Timeline(heights, crate.y).settledAt + AirdropConfig.PausePad)
	end
	local now = workspace:GetServerTimeNow()
	for player, crate in called do
		field.landsAt[player] = now + Airdrop.Timeline(heights, crate.y).settledAt
	end
	if next(called) then
		task.delay(hold, function()
			if fields[matchId] == field then
				refreshCalls(field)
			end
		end)
	end
	return hold
end

-- Called by TurnService before the first turn of every round of match `matchId`, so nothing appears or vanishes
-- mid-shot. With `drops`, the crates spectators called in land, or else one may come by chance; returns how long that
-- turn should wait: an airdrop dropped now holds it until the crate has landed.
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
	-- The first match teaches aiming alone, so its ground never grows gates and orbs (nor crates: dropsAllowed).
	local allowed = dropsAllowed(matchId) and number >= FieldConfig.FirstRound
	if allowed and roomy and rng:NextNumber() < FieldConfig.SpawnChance then
		local kind = pickKind(field)
		local object = if kind then spawn(field, kind) else nil
		if object then
			log:Debug("match %d round %d: spawned %s", matchId, number, object.kind)
		end
	end
	local open = drops and dropsAllowed(matchId)
	local crates, called = landCalls(field, open)
	local room = countOf(field, true) < AirdropConfig.MaxActive
	local roll = number >= AirdropConfig.FirstRound and rng:NextNumber() < AirdropConfig.Chance
	if open and #crates == 0 and room and roll then
		local crate = dropCrate(field, nil, nil)
		if crate then
			table.insert(crates, crate)
		end
	end
	local hold = arrive(field, crates, called)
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
	local crate = dropCrate(fieldOf(matchId), contents, weaponId)
	if crate and not quiet then
		self:Broadcast(matchId)
	end
	return crate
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

-- Why `player` may not buy a spectator airdrop now (MatchOffersConfig.SpectatorAirdrop), or nil when they may.
function FieldService:AirdropCallRefusal(player: Player): string?
	local match = Loader.RoundService:MatchOf(player)
	local field = if match then fields[match.id] else nil
	if not field then
		return CALL_NOT_NOW_TEXT
	end
	return callBlocked(field, player)
end

-- A paid spectator airdrop: a crate appears at once at a random spot, with no jet or parachute. False, with nothing
-- dropped, when `player` may not call one now or there is no open ground; whoever took the payment refunds it then.
function FieldService:CallAirdrop(player: Player, paid: Payment): boolean
	local match = Loader.RoundService:MatchOf(player)
	local field = if match then fields[match.id] else nil
	if not match or not field or callBlocked(field, player) then
		return false
	end
	local crate = dropCrate(field, nil, nil)
	if not crate then
		return false
	end
	crate.droppedAt = nil
	Loader.RoundService:Fire(match.id, Notify, { text = string.format(CALLED_TEXT, player.DisplayName), kind = "info" })
	log:Info("match %d round %d: %s called an airdrop with %s", match.id, field.round, player.Name, paid)
	self:Broadcast(match.id)
	refreshCalls(field)
	return true
end

-- The Medal price of a spectator airdrop: paid first, refunded if the call was refused by then.
local function onCallAirdrop(player: Player)
	if not PacketGuard.allow(player, "CallAirdrop", CALL_GAP) then
		return
	end
	local refusal = FieldService:AirdropCallRefusal(player)
	if refusal then
		Notify:FireClient(player, { text = refusal, kind = "error" })
		return
	end
	local price = MatchOffersConfig.SpectatorAirdrop.Medals
	local Currency = Loader.CurrencyService
	if not Currency:Spend(player, "Medals", price, "SpectatorAirdrop") then
		Notify:FireClient(player, { text = string.format(CALL_MEDALS_TEXT, price), kind = "warn" })
		return
	end
	if not FieldService:CallAirdrop(player, "Medals") then
		Currency:Grant(player, "Medals", price, "SpectatorAirdropRefund")
		Notify:FireClient(player, { text = CALL_NO_ROOM_TEXT, kind = "warn" })
	end
end

function FieldService:Init() end

function FieldService:Start()
	GameEvents.RoundStarted:Connect(function(matchId: number)
		resetField(matchId)
		self:Broadcast(matchId)
	end)
	GameEvents.RoundEnded:Connect(function(matchId: number)
		resetField(matchId)
		self:Broadcast(matchId)
		resetField(matchId)
	end)
	GameEvents.MatchClosed:Connect(function(matchId: number)
		resetField(matchId)
	end)
	-- Deferred: RoundService marks the victim Dead in its own handler of the same event.
	GameEvents.TankDestroyed:Connect(function(victim: any)
		if typeof(victim) ~= "Instance" or not victim:IsA("Player") then
			return
		end
		task.defer(function()
			local match = Loader.RoundService:MatchOf(victim)
			local field = if match then fields[match.id] else nil
			if field then
				refreshCalls(field)
			end
		end)
	end)
	CallAirdrop.OnServerEvent:Connect(onCallAirdrop)
	Players.PlayerRemoving:Connect(function(player)
		for _, field in fields do
			field.landsAt[player] = nil
			field.flagged[player] = nil
		end
	end)
end

return FieldService
