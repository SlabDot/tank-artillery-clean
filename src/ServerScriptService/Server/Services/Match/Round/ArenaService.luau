--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local Maps = require("@game/ReplicatedStorage/Shared/Util/Match/Maps")
local Arsenal = require("@game/ServerScriptService/Modules/Weapons/Arsenal")
local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StageConfig = require("@game/ReplicatedStorage/Shared/Config/Match/StageConfig")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")

local ArenaState = Packet("ArenaState")
local RequestArenaState = Packet("RequestArenaState")
local TankUpdate = Packet("TankUpdate")
local AimUpdate = Packet("AimUpdate")
local MoveIntent = Packet("MoveIntent")
local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")

local DEFAULT_ORIGIN = Vector3.new(0, 300, 0)
local MOVE_BROADCAST_GAP = 0.1
local SLOPE_LOOKAHEAD = 2
local EDGE_MARGIN = 6
local MAX_WEAPON_STARS = 3
local MAX_TANK_SCALE = 3

-- Who sits in a tank: a player or a bot, on `team` (0 outside team modes).
export type Seat = { player: Player?, bot: BotIdentity.Identity?, team: number }

export type Tank = {
	player: Player?,
	bot: boolean,
	name: string,
	userId: number,
	team: number,
	classId: string,
	-- Shown on name cards and plates the same way for players and bots, so nothing tells them apart.
	level: number,
	skinId: string,
	explosionId: string?,
	look: BotIdentity.Look?,
	-- A stage bot's StageConfig skill, which picks how well it aims.
	skill: string?,
	-- A boss (ChallengeConfig) is drawn this many times a normal tank's size, and its hitbox grows by hitPad studs.
	scale: number?,
	hitPad: number?,
	x: number,
	y: number,
	angle: number,
	power: number,
	health: number,
	maxHealth: number,
	armor: number,
	maxArmor: number,
	fuel: number,
	maxFuel: number,
	moveSpeed: number,
	studsPerFuel: number,
	-- Set by a Frost Bubble blast: distance per fuel on this tank's next turn only.
	frostMul: number?,
	damageMul: number,
	blastMul: number,
	weaponLevels: { [string]: number },
	weaponStars: { [string]: number },
	alive: boolean,
	-- Its player left and nobody drives it: it is off the field rather than destroyed.
	left: boolean?,
	ammo: { [string]: number },
	unlocked: { [string]: boolean },
	-- Every weapon the account level unlocks; DraftService deals hands from its limited ones.
	arsenal: { string },
	ammoAdd: number,
	moveDir: number,
	moveUntil: number,
	matchId: number,
}

-- One match's ground and tanks. Every match in this server has its own; nothing is shared between them.
type Arena = {
	matchId: number,
	heights: Terrain.Heights,
	tanks: { Tank },
	origin: Vector3,
	seed: number,
	mode: RoundConfig.ModeId,
	activeTank: Tank?,
	-- A team turn: every tank on the side may drive and aim until it locks in its shot.
	squad: { [Tank]: boolean },
	freeMove: boolean,
	lastMoveBroadcast: number,
	-- Every tank fights at weapon level 1 (RoundConfig.WeaponLevelCapBelowLevel).
	baseWeapons: boolean,
}

local ArenaService = {}

local log = Log.new("ArenaService")
local arenas: { [number]: Arena } = {}
local tankOf: { [Player]: Tank } = {}
local tankById: { [number]: Tank } = {}
local pinnedMap: string? = nil
local lastAim: { [Player]: number } = {}
-- The newest aim that arrived inside the send gap, relayed once the gap ends so a drag's final aim always lands.
local heldAim: { [Player]: { angle: number, power: number, weaponId: string? } } = {}
-- Tanks that moved since their last broadcast; told once more when they stop, so no client keeps a stale spot.
local unsentMove: { [Tank]: true } = setmetatable({}, { __mode = "k" }) :: any
local sentLevel: { [Player]: number } = {}

local function view(tank: Tank): { [string]: any }
	return {
		userId = tank.userId,
		team = tank.team,
		name = tank.name,
		classId = tank.classId,
		level = tank.level,
		skinId = tank.skinId,
		explosionId = tank.explosionId,
		look = tank.look,
		scale = tank.scale,
		x = tank.x,
		y = tank.y,
		angle = tank.angle,
		power = tank.power,
		health = tank.health,
		maxHealth = tank.maxHealth,
		armor = tank.armor,
		maxArmor = tank.maxArmor,
		fuel = tank.fuel,
		maxFuel = tank.maxFuel,
		alive = tank.alive,
		left = tank.left,
		ammo = tank.ammo,
	}
end

-- What driving changes. Every client merges tank rows, so a move only needs these fields, not the whole view.
local function moveView(tank: Tank): { [string]: any }
	return { userId = tank.userId, x = tank.x, y = tank.y, fuel = tank.fuel }
end

local function views(arena: Arena): { { [string]: any } }
	local list = {}
	for _, tank in arena.tanks do
		table.insert(list, view(tank))
	end
	return list
end

local function snapshot(arena: Arena): { [string]: any }
	return {
		matchId = arena.matchId,
		mode = arena.mode,
		seed = arena.seed,
		heights = arena.heights,
		land = Terrain.LandOf(arena.heights),
		origin = arena.origin,
		tanks = views(arena),
		baseWeapons = arena.baseWeapons,
	}
end

-- Sends a match's packet to that match's players only.
local function fireArena(arena: Arena, packet: any, data: any)
	Loader.RoundService:Fire(arena.matchId, packet, data)
end

local function sendView(tank: Tank)
	local arena = arenas[tank.matchId]
	if arena then
		fireArena(arena, TankUpdate, view(tank))
	end
end

local function shuffle<T>(list: { T })
	for index = #list, 2, -1 do
		local swap = math.random(index)
		list[index], list[swap] = list[swap], list[index]
	end
end

-- Uneven teams: each tank on a smaller side starts with more armor (and a higher max) for every tank it is short.
local function giveHeroArmor(arena: Arena)
	local sizes: { [number]: number } = {}
	local biggest = 0
	for _, tank in arena.tanks do
		if tank.team ~= 0 then
			sizes[tank.team] = (sizes[tank.team] or 0) + 1
			biggest = math.max(biggest, sizes[tank.team])
		end
	end
	for _, tank in arena.tanks do
		local short = if tank.team ~= 0 then biggest - sizes[tank.team] else 0
		if short > 0 and tank.maxArmor > 0 then
			tank.maxArmor += TankConfig.HeroArmorPerExtra * short
			tank.armor = tank.maxArmor
		end
	end
end

-- The drawn tutorial ground puts the player on the left slot and the bot on the right.
local function playerFirst(seats: { Seat }): { Seat }
	local ordered = table.clone(seats)
	table.sort(ordered, function(a, b)
		return a.player ~= nil and b.player == nil
	end)
	return ordered
end

-- Spawn slots run left to right, so a grouped seating is team 2's tanks then team 1's.
local function teamSeating(seats: { Seat }): { Seat }
	local sides: { { Seat } } = { {}, {} }
	for _, seat in seats do
		table.insert(sides[if seat.team == 2 then 2 else 1], seat)
	end
	shuffle(sides[1])
	shuffle(sides[2])
	local seating = {}
	if math.random() < ArenaConfig.TeamSideBySideChance then
		table.move(sides[2], 1, #sides[2], 1, seating)
		table.move(sides[1], 1, #sides[1], #seating + 1, seating)
		return seating
	end
	for index = 1, math.max(#sides[1], #sides[2]) do
		for _, side in sides do
			if side[index] then
				table.insert(seating, side[index])
			end
		end
	end
	return seating
end

local function spawnPositions(count: number, shuffled: boolean): { number }
	local slots = Terrain.SpawnSlots(count)
	if shuffled then
		shuffle(slots)
	end
	return slots
end

local function savedWeaponLevels(player: Player): { [string]: number }
	local saved = Loader.DataManager:GetValue(player, "WeaponLevels")
	local levels = {}
	if type(saved) == "table" then
		for id, level in saved do
			if type(id) == "string" and type(level) == "number" then
				levels[id] = math.clamp(math.floor(level), 1, WeaponUpgradeConfig.MaxLevel)
			end
		end
	end
	return levels
end

-- Stars a weapon has earned (weapon progression), read for the shot's trail only.
local function savedWeaponStars(player: Player): { [string]: number }
	local saved = Loader.DataManager:GetValue(player, "WeaponStars")
	local stars = {}
	if type(saved) == "table" then
		for id, count in saved do
			if type(id) == "string" and WeaponConfig.Weapons[id] and type(count) == "number" then
				stars[id] = math.clamp(math.floor(count), 0, MAX_WEAPON_STARS)
			end
		end
	end
	return stars
end

local function baseFuel(level: number): number
	local fuel = TankConfig.Fuel
	for _, bonus in TankConfig.FuelBonuses do
		if level >= bonus.level then
			fuel += bonus.fuel
		end
	end
	return fuel
end

local function newTank(seat: Seat, x: number, arena: Arena): Tank
	local player, bot = seat.player, seat.bot
	local ClassService = if player then Loader.ClassService else nil
	local perk = function(name: string): number
		return if ClassService then ClassService:Perk(player, name) else (if string.sub(name, -3) == "Mul" then 1 else 0)
	end

	local rookie = bot ~= nil and Loader.RoundService:PracticeKind(arena.matchId) == "First"
	local stage = Loader.RoundService:Stage(arena.matchId)
	local maxHealth = if rookie then FirstMatchConfig.Bot.Health
		elseif bot and type((bot :: any).health) == "number" then (bot :: any).health
		elseif player and stage then math.floor(TankConfig.MaxHealth * perk("HealthMul") * StageConfig.PlayerHealthMul)
		else math.floor(TankConfig.MaxHealth * perk("HealthMul"))
	-- A stage's twists only ever handicap the player: a start on part health, a smaller fuel tank.
	local health = if player and stage and stage.startHealth
		then math.max(1, math.floor(maxHealth * stage.startHealth))
		else maxHealth
	local botScale = if bot then (bot :: any).scale else nil
	local scale = if type(botScale) == "number" then math.clamp(botScale, 1, MAX_TANK_SCALE) else 1
	local maxArmor = if rookie then FirstMatchConfig.Bot.Armor else TankConfig.MaxArmor
	local level = if player then Arsenal.Level(player) elseif bot then bot.level else 1
	local skinId = if player then player:GetAttribute("SkinId") elseif bot then bot.skinId else nil
	local explosionId = if player then player:GetAttribute("ExplosionId") elseif bot then bot.explosionId else nil
	local maxFuel = baseFuel(level)
		* perk("FuelMul")
		* Terrain.FuelMul(arena.heights)
		* (if player and stage and stage.fuel then stage.fuel else 1)
	-- A boss fights with its signature weapons only, so every hand it is dealt is a strong one.
	local signatureOnly = bot ~= nil and (bot :: any).signatureOnly == true
	local arsenal: { string } = if player then Arsenal.ForPlayer(player)
		elseif signatureOnly then { WeaponConfig.Default }
		else Arsenal.Unlocked(level)
	-- A bot's crate weapons (its identity's or a stage's signature ones) join what its level unlocks.
	local extra = if bot then (bot :: any).weapons else nil
	if type(extra) == "table" then
		for _, id in extra do
			if WeaponConfig.Weapons[id] and not table.find(arsenal, id) then
				table.insert(arsenal, id)
			end
		end
	end
	local unlocked: { [string]: boolean } = {}
	for _, id in arsenal do
		if WeaponConfig.Weapons[id].ammo == nil then
			unlocked[id] = true
		end
	end

	return {
		player = player,
		bot = player == nil,
		name = if player then player.DisplayName elseif bot then bot.displayName else "?",
		userId = if player then player.UserId elseif bot then bot.userId else 0,
		team = seat.team,
		classId = if ClassService then ClassService:Equipped(player) elseif bot then bot.classId else "Standard",
		level = level,
		skinId = if type(skinId) == "string" and SkinConfig.Exists(skinId) then skinId else SkinConfig.Default,
		explosionId = if type(explosionId) == "string" then explosionId else nil,
		look = if bot then bot.look else nil,
		x = x,
		y = Terrain.HeightAt(arena.heights, x),
		angle = if x < Terrain.Width(arena.heights) / 2 then TankConfig.AngleStart else 180 - TankConfig.AngleStart,
		power = TankConfig.PowerStart,
		health = health,
		maxHealth = maxHealth,
		skill = if bot then (bot :: any).skill else nil,
		scale = if scale > 1 then scale else nil,
		hitPad = if scale > 1 then (scale - 1) * TankConfig.Hitbox.HalfWidth else nil,
		armor = maxArmor,
		maxArmor = maxArmor,
		fuel = maxFuel,
		maxFuel = maxFuel,
		moveSpeed = TankConfig.MoveSpeed * perk("MoveSpeedMul"),
		studsPerFuel = TankConfig.StudsPerFuel,
		damageMul = perk("DamageMul"),
		blastMul = perk("BlastRadiusMul"),
		weaponLevels = if player and not arena.baseWeapons then savedWeaponLevels(player) else {},
		weaponStars = if player then savedWeaponStars(player) else {},
		alive = true,
		ammo = {},
		unlocked = unlocked,
		arsenal = arsenal,
		ammoAdd = perk("AmmoAdd"),
		moveDir = 0,
		moveUntil = 0,
		matchId = arena.matchId,
	}
end

local function sendArsenal(player: Player)
	if player.Parent == nil then
		return
	end
	local arsenalSnapshot = Arsenal.Snapshot(player)
	sentLevel[player] = arsenalSnapshot.level
	ArsenalSnapshot:FireClient(player, arsenalSnapshot)
end

local function tryMove(tank: Tank, dt: number, heights: Terrain.Heights)
	if tank.moveDir == 0 or os.clock() > tank.moveUntil or tank.fuel <= 0 then
		return false
	end

	local step = math.min(tank.moveSpeed * dt, tank.fuel * tank.studsPerFuel)
	local target = math.clamp(tank.x + tank.moveDir * step, EDGE_MARGIN, Terrain.Width(heights) - EDGE_MARGIN)
	local ahead = math.clamp(tank.x + tank.moveDir * SLOPE_LOOKAHEAD, 0, Terrain.Width(heights))
	local climb = TankConfig.MaxSlope * SLOPE_LOOKAHEAD
	local headroom = TankConfig.BodySize.Y
	if not Terrain.Reach(heights, ahead, tank.y, climb, headroom) then
		return false
	end
	local ground = Terrain.Reach(heights, target, tank.y, climb, headroom)
	-- The void is a hole through the map: a tank stops at its lip rather than driving in.
	if not ground or ground <= ArenaConfig.MinHeight + TankConfig.Fall.OutStuds then
		return false
	end

	local moved = math.abs(target - tank.x)
	if moved < 1e-4 then
		return false
	end
	tank.fuel = math.max(0, tank.fuel - moved / tank.studsPerFuel)
	tank.x = target
	tank.y = ground
	return true
end

local function isActive(arena: Arena, tank: Tank): boolean
	return tank == arena.activeTank or arena.squad[tank] == true
end

local function mayDrive(tank: Tank): boolean
	local arena = arenas[tank.matchId]
	return arena ~= nil and tank.alive and (isActive(arena, tank) or arena.freeMove)
end

function ArenaService:Heights(matchId: number): Terrain.Heights
	local arena = arenas[matchId]
	return if arena then arena.heights else {}
end

function ArenaService:Tanks(matchId: number): { Tank }
	local arena = arenas[matchId]
	return if arena then arena.tanks else {}
end

function ArenaService:TankOf(player: Player): Tank?
	return tankOf[player]
end

-- Relays a tank's aim to its match the way a player's own aim is relayed, so a bot's barrel sweeps smoothly.
function ArenaService:BroadcastAim(tank: Tank, weaponId: string?)
	local arena = arenas[tank.matchId]
	if arena then
		fireArena(arena, AimUpdate, { userId = tank.userId, angle = tank.angle, power = tank.power, weaponId = weaponId })
	end
end

-- Player and bot ids are unique across every match in the server.
function ArenaService:TankById(userId: number): Tank?
	return tankById[userId]
end

function ArenaService:Views(matchId: number): { { [string]: any } }
	local arena = arenas[matchId]
	return if arena then views(arena) else {}
end

function ArenaService:View(tank: Tank): { [string]: any }
	return view(tank)
end

function ArenaService:Mode(matchId: number): RoundConfig.ModeId
	local arena = arenas[matchId]
	return if arena then arena.mode else RoundConfig.DefaultMode
end

-- Clients pick the map from the seed, so pinning a map means nudging the seed until it lands on it.
local function seedFor(base: number, map: string?): number
	local wanted = map or pinnedMap
	if not wanted then
		return base
	end
	for step = 0, #SceneryConfig.Themes do
		if SceneryConfig.MapForSeed(base + step).name == wanted then
			return base + step
		end
	end
	return base
end

-- Pins the map of every arena built from now on. Mid-round the seed only picks the look (the ground lives in
-- `heights`), so moving match `matchId`'s seed and resending its state swaps its map in place, craters and all.
function ArenaService:PinMap(name: string?, matchId: number?)
	pinnedMap = name
	local arena = if matchId then arenas[matchId] else nil
	if not arena or not name then
		return
	end
	local moved = seedFor(arena.seed)
	if moved ~= arena.seed then
		arena.seed = moved
		fireArena(arena, ArenaState, snapshot(arena))
	end
end

function ArenaService:PinnedMap(): string?
	return pinnedMap
end

-- Builds match `matchId`'s arena beside any others; its players must already be seated in RoundService.
function ArenaService:Build(seats: { Seat }, matchId: number, buildMode: RoundConfig.ModeId?): boolean
	self:Teardown(matchId)
	if #seats < 1 then
		return false
	end
	local tankCount = #seats
	local stage = Loader.RoundService:Stage(matchId)
	local seed = seedFor(math.random(1, 2 ^ 30), if stage then stage.map else nil)
	-- The first match is played on a drawn ground: the new player starts behind a hill and drives up it to shoot.
	local tutorial = Loader.RoundService:PracticeKind(matchId) == "First"
	local arenaMode: RoundConfig.ModeId = buildMode or RoundConfig.DefaultMode :: RoundConfig.ModeId
	-- Clients draw only their own match's arena, so every arena can share the one origin without meeting another.
	local arena: Arena = {
		matchId = matchId,
		heights = if tutorial then Terrain.FromPoints(FirstMatchConfig.Ground) else Terrain.Generate(seed, tankCount, Loader.RoundService:MapStyle(matchId)),
		tanks = {},
		origin = Maps.Origin("Arena") or DEFAULT_ORIGIN,
		seed = seed,
		mode = arenaMode,
		activeTank = nil,
		squad = {},
		freeMove = false,
		lastMoveBroadcast = 0,
		baseWeapons = arenaMode == "Beginner",
	}
	for _, seat in seats do
		if seat.player and Arsenal.Level(seat.player) < RoundConfig.WeaponLevelCapBelowLevel then
			arena.baseWeapons = true
		end
	end
	local teamMode = GameModes.IsTeams(arenaMode)
	local seating: { Seat } = if teamMode then teamSeating(seats) elseif tutorial then playerFirst(seats) else seats
	local slots = spawnPositions(tankCount, not teamMode and not tutorial)
	for index, seat in seating do
		local tank = newTank(seat, slots[index], arena)
		table.insert(arena.tanks, tank)
		tankById[tank.userId] = tank
		if seat.player then
			tankOf[seat.player] = tank
		end
	end
	giveHeroArmor(arena)
	arenas[matchId] = arena

	fireArena(arena, ArenaState, snapshot(arena))
	log:Info("match %d arena built: seed %d, %d tank(s)", matchId, seed, #arena.tanks)
	return true
end

function ArenaService:Teardown(matchId: number)
	local arena = arenas[matchId]
	if not arena then
		return
	end
	arenas[matchId] = nil
	for _, tank in arena.tanks do
		if tankById[tank.userId] == tank then
			tankById[tank.userId] = nil
		end
		local player: Player? = tank.player
		if player and tankOf[player] == tank then
			tankOf[player] = nil
			lastAim[player] = nil
			heldAim[player] = nil
		end
	end
end

-- A turn starts: a full tank of fuel, and a Frost Bubble's slow (if it was hit by one) spent on this turn.
local function startTurn(arena: Arena, tank: Tank)
	tank.fuel = tank.maxFuel
	tank.studsPerFuel = TankConfig.StudsPerFuel * (tank.frostMul or 1)
	tank.frostMul = nil
	fireArena(arena, TankUpdate, view(tank))
end

local function clearTurn(arena: Arena)
	local previous = arena.activeTank
	if previous then
		previous.moveDir = 0
	end
	for tank in arena.squad do
		tank.moveDir = 0
	end
	arena.activeTank = nil
	table.clear(arena.squad)
end

-- The tank whose turn it is in match `matchId` (nil between turns).
function ArenaService:SetActive(matchId: number, tank: Tank?)
	local arena = arenas[matchId]
	if not arena then
		return
	end
	clearTurn(arena)
	if tank and tank.alive then
		arena.activeTank = tank
		startTurn(arena, tank)
	end
end

-- A team turn in match `matchId`: every living tank in `tanks` may drive and aim at once.
function ArenaService:SetSquad(matchId: number, tanks: { Tank })
	local arena = arenas[matchId]
	if not arena then
		return
	end
	clearTurn(arena)
	for _, tank in tanks do
		if tank.alive then
			arena.squad[tank] = true
			startTurn(arena, tank)
		end
	end
end

-- A squad tank that locked in its shot stops where it is for the rest of the team turn.
function ArenaService:Release(tank: Tank)
	local arena = arenas[tank.matchId]
	if not arena or not arena.squad[tank] then
		return
	end
	arena.squad[tank] = nil
	tank.moveDir = 0
	fireArena(arena, TankUpdate, view(tank))
end

-- While on, every living tank in match `matchId` may drive (the pre-game). Fuel is topped up both ways; a turn
-- refills it anyway.
function ArenaService:SetFreeMove(matchId: number, on: boolean)
	local arena = arenas[matchId]
	if not arena then
		return
	end
	arena.freeMove = on
	for _, tank in arena.tanks do
		tank.moveDir = 0
		if tank.alive then
			tank.fuel = tank.maxFuel
			fireArena(arena, TankUpdate, view(tank))
		end
	end
end

function ArenaService:SendTank(tank: Tank)
	sendView(tank)
end

-- Hands a bot's tank to `player` (a paid Bot Takeover): it keeps its id, place, health and weapons, but turns, aim
-- and input are the player's from now on.
function ArenaService:GiveControl(player: Player, tank: Tank)
	tank.player = player
	tank.bot = false
	tank.name = player.DisplayName
	tankOf[player] = tank
	sendView(tank)
end

-- Hands `player`'s tank to a bot called `botName` when they leave (a taken-over tank back to its bot, or their own to a
-- stand-in): it plays on for the team from its next turn.
function ArenaService:HandToBot(player: Player, botName: string)
	local tank = tankOf[player]
	if not tank then
		return
	end
	tankOf[player] = nil
	tank.player = nil
	tank.bot = true
	tank.name = botName
	tank.moveDir = 0
	local arena = arenas[tank.matchId]
	if arena and arena.activeTank == tank then
		arena.activeTank = nil
	end
	if arena then
		arena.squad[tank] = nil
	end
	sendView(tank)
end

-- Brings a destroyed tank back at full health, armor and fuel (a paid stage respawn). A tank that fell into the void
-- comes back on the nearest solid ground.
function ArenaService:Revive(tank: Tank)
	local heights = self:Heights(tank.matchId)
	local width = Terrain.Width(heights)
	local floor = ArenaConfig.MinHeight + TankConfig.Fall.OutStuds + 1
	local x = math.clamp(tank.x, EDGE_MARGIN, math.max(EDGE_MARGIN, width - EDGE_MARGIN))
	for step = 0, width, 2 do
		local found = false
		for _, candidate in { x + step, x - step } do
			if candidate > EDGE_MARGIN and candidate < width - EDGE_MARGIN and Terrain.HeightAt(heights, candidate) > floor then
				x = candidate
				found = true
				break
			end
		end
		if found then
			break
		end
	end
	tank.x = x
	tank.y = Terrain.HeightAt(heights, x)
	tank.alive = true
	tank.health = tank.maxHealth
	tank.armor = tank.maxArmor
	tank.fuel = tank.maxFuel
	tank.moveDir = 0
	sendView(tank)
end

function ArenaService:Remove(player: Player)
	local tank = tankOf[player]
	if not tank or not tank.alive then
		return
	end
	tank.alive = false
	tank.left = true
	tank.moveDir = 0
	local arena = arenas[tank.matchId]
	if arena and arena.activeTank == tank then
		arena.activeTank = nil
	end
	if arena then
		arena.squad[tank] = nil
	end
	sendView(tank)
end

-- Match `matchId`'s whole field, to one player who starts seeing it mid-match (a watcher).
function ArenaService:SendState(player: Player, matchId: number)
	local arena = arenas[matchId]
	if arena then
		ArenaState:FireClient(player, snapshot(arena))
	end
end

function ArenaService:Init() end

local function checkMapStyles()
	local landforms: { [string]: boolean } = {}
	for _, landform in ArenaConfig.Landforms do
		landforms[landform.id] = true
	end
	local seen: { [string]: boolean } = {}
	for _, style in ArenaConfig.MapStyles do
		if seen[style.id] then
			log:Error("MapStyles lists %s twice", style.id)
		end
		seen[style.id] = true
		for _, id in style.landforms or {} do
			if not landforms[id] then
				log:Error("MapStyle %s names unknown landform %s", style.id, id)
			end
		end
	end
end

function ArenaService:Start()
	checkMapStyles()
	PacketGuard.connect(RequestArenaState, "RequestArenaState", 1, function(player)
		local tank = tankOf[player]
		local arena = if tank then arenas[tank.matchId] else nil
		local match = Loader.RoundService:MatchOf(player)
		-- A player who left a round still in play keeps their wreck there, but no longer sees that arena.
		if arena and match and match.id == arena.matchId then
			ArenaState:FireClient(player, snapshot(arena))
			return
		end
		local watched = Loader.RoundService:WatchedMatch(player)
		if watched then
			self:SendState(player, watched.id)
		end
	end)
	PacketGuard.connect(RequestArsenal, "RequestArsenal", 1, sendArsenal)
	PlayerProfile.OnLoaded(sendArsenal)
	Loader.DataManager.Changed:Connect(function(player: Player, path: string)
		if sentLevel[player] == nil then
			return
		end
		local levelChanged = path == "Xp" and Arsenal.Level(player) ~= sentLevel[player]
		if levelChanged or string.sub(path, 1, 12) == "OwnedWeapons" then
			sendArsenal(player)
		end
	end)

	local function relayAim(player: Player, angle: number, power: number, weaponId: string?)
		local tank = tankOf[player]
		local arena = if tank then arenas[tank.matchId] else nil
		if not tank or not arena or not isActive(arena, tank) then
			return
		end
		lastAim[player] = os.clock()
		tank.angle = math.clamp(angle, TankConfig.AngleMin, TankConfig.AngleMax)
		tank.power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
		fireArena(arena, AimUpdate, { userId = tank.userId, angle = tank.angle, power = tank.power, weaponId = weaponId })
	end

	AimUpdate.OnServerEvent:Connect(function(player: Player, data: any)
		local tank = tankOf[player]
		if type(data) ~= "table" or not tank or type(data.angle) ~= "number" then
			return
		end
		local power = if type(data.power) == "number" then data.power else tank.power
		if data.angle ~= data.angle or power ~= power then
			return
		end
		-- Only shown to the aimer's teammates as their arc; never trusted for the shot itself.
		local weaponId = if type(data.weaponId) == "string" and WeaponConfig.Weapons[data.weaponId]
			then data.weaponId :: string
			else nil
		local wait = TankConfig.AimSendGap - (os.clock() - (lastAim[player] or 0))
		if wait <= 0 then
			relayAim(player, data.angle, power, weaponId)
			return
		end
		local waiting = heldAim[player] ~= nil
		heldAim[player] = { angle = data.angle, power = power, weaponId = weaponId }
		if waiting then
			return
		end
		task.delay(wait, function()
			local held = heldAim[player]
			heldAim[player] = nil
			if held and player.Parent then
				relayAim(player, held.angle, held.power, held.weaponId)
			end
		end)
	end)

	MoveIntent.OnServerEvent:Connect(function(player: Player, data: any)
		local tank = tankOf[player]
		if type(data) ~= "table" or tank == nil or not mayDrive(tank) then
			return
		end
		local dir = data.dir
		if dir ~= -1 and dir ~= 0 and dir ~= 1 then
			return
		end
		tank.moveDir = dir
		tank.moveUntil = os.clock() + TankConfig.MoveIntentTimeout
	end)

	RunService.Heartbeat:Connect(function(dt)
		local now = os.clock()
		for _, arena in arenas do
			local broadcast = now - arena.lastMoveBroadcast >= MOVE_BROADCAST_GAP
			local sent = false
			for _, tank in arena.tanks do
				if not tank.alive or (not isActive(arena, tank) and not arena.freeMove) then
					continue
				end
				local moved = tryMove(tank, dt, arena.heights)
				if moved then
					Loader.FieldService:DriveOver(arena.matchId, tank)
				end
				if moved and broadcast then
					sent = true
					unsentMove[tank] = nil
					fireArena(arena, TankUpdate, moveView(tank))
				elseif moved then
					unsentMove[tank] = true
				elseif tank.moveDir ~= 0 or unsentMove[tank] then
					tank.moveDir = 0
					unsentMove[tank] = nil
					fireArena(arena, TankUpdate, moveView(tank))
				end
			end
			if sent then
				arena.lastMoveBroadcast = now
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastAim[player] = nil
		heldAim[player] = nil
		sentLevel[player] = nil
	end)
end

return ArenaService
