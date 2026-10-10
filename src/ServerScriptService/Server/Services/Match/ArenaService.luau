--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local GameModes = require(ReplicatedStorage.Shared.Util.GameModes)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local Arsenal = require(ServerScriptService.Modules.Weapons.Arsenal)
local BotIdentity = require(ReplicatedStorage.Shared.Util.BotIdentity)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local PlayerProfile = require(ServerScriptService.Modules.PlayerProfile)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)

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
	alive: boolean,
	ammo: { [string]: number },
	unlocked: { [string]: boolean },
	-- Every weapon the account level unlocks; DraftService deals hands from its limited ones.
	arsenal: { string },
	ammoAdd: number,
	moveDir: number,
	moveUntil: number,
}

local ArenaService = {}

local log = Log.new("ArenaService")
local heights: Terrain.Heights = {}
local tanks: { Tank } = {}
local tankOf: { [Player]: Tank } = {}
local origin = DEFAULT_ORIGIN
local seed = 0
local pinnedMap: string? = nil
local mode: RoundConfig.ModeId = RoundConfig.DefaultMode
local built = false
local activeTank: Tank? = nil
local freeMove = false
local lastMoveBroadcast = 0
local lastAim: { [Player]: number } = {}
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
		ammo = tank.ammo,
	}
end

local function views(): { { [string]: any } }
	local list = {}
	for _, tank in tanks do
		table.insert(list, view(tank))
	end
	return list
end

local function snapshot(matchId: number): { [string]: any }
	return {
		matchId = matchId,
		mode = mode,
		seed = seed,
		heights = heights,
		origin = origin,
		tanks = views(),
	}
end

local function shuffle<T>(list: { T })
	for index = #list, 2, -1 do
		local swap = math.random(index)
		list[index], list[swap] = list[swap], list[index]
	end
end

local function teamSeating(seats: { Seat }): { Seat }
	local sides: { { Seat } } = { {}, {} }
	for _, seat in seats do
		table.insert(sides[if seat.team == 2 then 2 else 1], seat)
	end
	shuffle(sides[1])
	shuffle(sides[2])
	local seating = {}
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

local function baseFuel(level: number): number
	local fuel = TankConfig.Fuel
	for _, bonus in TankConfig.FuelBonuses do
		if level >= bonus.level then
			fuel += bonus.fuel
		end
	end
	return fuel
end

local function newTank(seat: Seat, x: number): Tank
	local player, bot = seat.player, seat.bot
	local ClassService = if player then Loader.ClassService else nil
	local perk = function(name: string): number
		return if ClassService then ClassService:Perk(player, name) else (if string.sub(name, -3) == "Mul" then 1 else 0)
	end

	local maxHealth = math.floor(TankConfig.MaxHealth * perk("HealthMul"))
	local level = if player then Arsenal.Level(player) elseif bot then bot.level else 1
	local skinId = if player then player:GetAttribute("SkinId") elseif bot then bot.skinId else nil
	local explosionId = if player then player:GetAttribute("ExplosionId") elseif bot then bot.explosionId else nil
	local maxFuel = baseFuel(level) * perk("FuelMul")
	local arsenal: { string } = if player then Arsenal.ForPlayer(player) else Arsenal.Unlocked(level)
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
		y = Terrain.HeightAt(heights, x),
		angle = if x < Terrain.Width() / 2 then TankConfig.AngleStart else TankConfig.AngleMax - TankConfig.AngleStart,
		power = TankConfig.PowerStart,
		health = maxHealth,
		maxHealth = maxHealth,
		armor = TankConfig.MaxArmor,
		maxArmor = TankConfig.MaxArmor,
		fuel = maxFuel,
		maxFuel = maxFuel,
		moveSpeed = TankConfig.MoveSpeed * perk("MoveSpeedMul"),
		studsPerFuel = TankConfig.StudsPerFuel,
		damageMul = perk("DamageMul"),
		blastMul = perk("BlastRadiusMul"),
		weaponLevels = if player then savedWeaponLevels(player) else {},
		alive = true,
		ammo = {},
		unlocked = unlocked,
		arsenal = arsenal,
		ammoAdd = perk("AmmoAdd"),
		moveDir = 0,
		moveUntil = 0,
	}
end

local function sendArsenal(player: Player)
	if player.Parent == nil then
		return
	end
	local snapshot = Arsenal.Snapshot(player)
	sentLevel[player] = snapshot.level
	ArsenalSnapshot:FireClient(player, snapshot)
end

local function tryMove(tank: Tank, dt: number)
	if tank.moveDir == 0 or os.clock() > tank.moveUntil or tank.fuel <= 0 then
		return false
	end

	local step = math.min(tank.moveSpeed * dt, tank.fuel * tank.studsPerFuel)
	local target = math.clamp(tank.x + tank.moveDir * step, EDGE_MARGIN, Terrain.Width() - EDGE_MARGIN)
	local ahead = math.clamp(tank.x + tank.moveDir * SLOPE_LOOKAHEAD, 0, Terrain.Width())
	local rise = Terrain.HeightAt(heights, ahead) - Terrain.HeightAt(heights, tank.x)
	if rise / SLOPE_LOOKAHEAD > TankConfig.MaxSlope then
		return false
	end

	local moved = math.abs(target - tank.x)
	if moved < 1e-4 then
		return false
	end
	tank.fuel = math.max(0, tank.fuel - moved / tank.studsPerFuel)
	tank.x = target
	tank.y = Terrain.HeightAt(heights, tank.x)
	return true
end

function ArenaService:IsBuilt(): boolean
	return built
end

function ArenaService:Heights(): Terrain.Heights
	return heights
end

function ArenaService:Tanks(): { Tank }
	return tanks
end

function ArenaService:TankOf(player: Player): Tank?
	return tankOf[player]
end

-- Relays a tank's aim to every client the way a player's own aim is relayed, so a bot's barrel sweeps smoothly.
function ArenaService:BroadcastAim(tank: Tank)
	AimUpdate:Fire({ userId = tank.userId, angle = tank.angle, power = tank.power })
end

function ArenaService:TankById(userId: number): Tank?
	for _, tank in tanks do
		if tank.userId == userId then
			return tank
		end
	end
	return nil
end

function ArenaService:Views(): { { [string]: any } }
	return views()
end

function ArenaService:View(tank: Tank): { [string]: any }
	return view(tank)
end

function ArenaService:Mode(): RoundConfig.ModeId
	return mode
end

-- Clients pick the map from the seed, so pinning a map means nudging the seed until it lands on it.
local function seedFor(base: number): number
	if not pinnedMap then
		return base
	end
	for step = 0, #SceneryConfig.Themes do
		if SceneryConfig.MapForSeed(base + step).name == pinnedMap then
			return base + step
		end
	end
	return base
end

-- Mid-round the seed only picks the look (the ground lives in `heights`), so moving it and resending the state
-- swaps the map in place through the clients' normal resync, craters and all.
function ArenaService:PinMap(name: string?)
	pinnedMap = name
	if not built or not name then
		return
	end
	local moved = seedFor(seed)
	if moved ~= seed then
		seed = moved
		ArenaState:Fire(snapshot(Loader.RoundService:GetMatchId()))
	end
end

function ArenaService:PinnedMap(): string?
	return pinnedMap
end

function ArenaService:Build(seats: { Seat }, matchId: number, buildMode: RoundConfig.ModeId?): boolean
	self:Teardown()
	if #seats < 1 then
		return false
	end
	local tankCount = #seats

	seed = seedFor(math.random(1, 2 ^ 30))
	heights = Terrain.Generate(seed, tankCount)
	origin = Maps.Origin("Arena") or DEFAULT_ORIGIN

	mode = buildMode or RoundConfig.DefaultMode
	local teamMode = GameModes.IsTeams(mode)
	local seating: { Seat } = if teamMode then teamSeating(seats) else seats
	local slots = spawnPositions(tankCount, not teamMode)
	for index, seat in seating do
		local tank = newTank(seat, slots[index])
		table.insert(tanks, tank)
		if seat.player then
			tankOf[seat.player] = tank
		end
	end
	built = true

	ArenaState:Fire(snapshot(matchId))
	log:Info("arena built: seed %d, %d tank(s)", seed, #tanks)
	return true
end

function ArenaService:Teardown()
	table.clear(tanks)
	table.clear(tankOf)
	table.clear(lastAim)
	heights = {}
	activeTank = nil
	freeMove = false
	built = false
	mode = RoundConfig.DefaultMode
end

function ArenaService:SetActive(tank: Tank?)
	if activeTank then
		activeTank.moveDir = 0
	end
	activeTank = if tank and tank.alive then tank else nil
	if activeTank then
		activeTank.fuel = activeTank.maxFuel
		activeTank.studsPerFuel = TankConfig.StudsPerFuel * (activeTank.frostMul or 1)
		activeTank.frostMul = nil
		TankUpdate:Fire(view(activeTank))
	end
end

-- While on, every living tank may drive (the pre-game). Fuel is topped up both ways; a turn refills it anyway.
function ArenaService:SetFreeMove(on: boolean)
	freeMove = on
	for _, tank in tanks do
		tank.moveDir = 0
		if tank.alive then
			tank.fuel = tank.maxFuel
			TankUpdate:Fire(view(tank))
		end
	end
end

function ArenaService:SendTank(tank: Tank)
	TankUpdate:Fire(view(tank))
end

function ArenaService:Remove(player: Player)
	local tank = tankOf[player]
	if not tank or not tank.alive then
		return
	end
	tank.alive = false
	tank.moveDir = 0
	if activeTank == tank then
		activeTank = nil
	end
	TankUpdate:Fire(view(tank))
end

function ArenaService:Init() end

function ArenaService:Start()
	PacketGuard.connect(RequestArenaState, "RequestArenaState", 1, function(player)
		if built then
			ArenaState:FireClient(player, snapshot(Loader.RoundService:GetMatchId()))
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

	AimUpdate.OnServerEvent:Connect(function(player: Player, data: any)
		local tank = tankOf[player]
		if type(data) ~= "table" or tank == nil or tank ~= activeTank or type(data.angle) ~= "number" then
			return
		end
		local now = os.clock()
		if now - (lastAim[player] or 0) < TankConfig.AimSendGap then
			return
		end
		lastAim[player] = now

		local power = if type(data.power) == "number" then data.power else tank.power
		if data.angle ~= data.angle or power ~= power then
			return
		end
		tank.angle = math.clamp(data.angle, TankConfig.AngleMin, TankConfig.AngleMax)
		tank.power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
		AimUpdate:Fire({ userId = tank.userId, angle = tank.angle, power = tank.power })
	end)

	MoveIntent.OnServerEvent:Connect(function(player: Player, data: any)
		local tank = tankOf[player]
		if type(data) ~= "table" or tank == nil or not tank.alive or (tank ~= activeTank and not freeMove) then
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
		local broadcast = now - lastMoveBroadcast >= MOVE_BROADCAST_GAP
		local sent = false
		for _, tank in tanks do
			if not tank.alive or (tank ~= activeTank and not freeMove) then
				continue
			end
			local moved = tryMove(tank, dt)
			if moved and broadcast then
				sent = true
				TankUpdate:Fire(view(tank))
			elseif not moved and tank.moveDir ~= 0 then
				tank.moveDir = 0
				TankUpdate:Fire(view(tank))
			end
		end
		if sent then
			lastMoveBroadcast = now
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastAim[player] = nil
		sentLevel[player] = nil
	end)
end

return ArenaService
