--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local BlastOps = require(ServerScriptService.Modules.Weapons.BlastOps)
local PlanCore = require(ServerScriptService.Modules.Weapons.PlanCore)
local ShotPlan = require(ServerScriptService.Modules.Weapons.ShotPlan)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local GameModes = require(ReplicatedStorage.Shared.Util.GameModes)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local WeaponUpgradeConfig = require(ReplicatedStorage.Shared.Config.WeaponUpgradeConfig)

local TurnState = Packet("TurnState")
local FireShot = Packet("FireShot")
local ShotFiredPacket = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local ShotResult = Packet("ShotResult")

local TICK_SECONDS = 0.25

type ShotInfo = { userId: number, weaponId: string, damageMul: number, blasts: number }
-- ArenaService.Tank; a bot's tank has no player.
type Tank = any

local TurnService = {}

local log = Log.new("TurnService")
local order: { Tank } = {}
local lastIndex = 0
local current: Tank? = nil
local turnTimer: TimerKit.Timer = TimerKit.Start(0)
local turnNumber = 0
local wind = 0
local resolving = false
local active = false
local token = 0
local idleTurns: { [Player]: number } = {}

local function isAlive(tank: Tank?): boolean
	if tank == nil or not tank.alive then
		return false
	end
	local player: Player? = tank.player
	if player == nil then
		return tank.bot == true
	end
	return player.Parent ~= nil and Loader.RoundService:IsInRound(player)
end

local function nextTank(): Tank?
	local count = #order
	for offset = 1, count do
		local index = (lastIndex + offset - 1) % count + 1
		local candidate = order[index]
		if isAlive(candidate) then
			lastIndex = index
			return candidate
		end
	end
	return nil
end

local function healthLeader(): (Tank?, boolean)
	local best: Tank? = nil
	local bestHealth = -1
	local tied = false
	for _, tank in Loader.ArenaService:Tanks() do
		if tank.alive then
			if tank.health > bestHealth then
				best, bestHealth, tied = tank, tank.health, false
			elseif tank.health == bestHealth then
				tied = true
			end
		end
	end
	return best, tied
end

local function teamHealthLeader(): (number?, boolean)
	local totals: { [number]: number } = {}
	for _, tank in Loader.ArenaService:Tanks() do
		if tank.alive then
			totals[tank.team] = (totals[tank.team] or 0) + tank.health
		end
	end
	local best: number? = nil
	local bestHealth = -1
	local tied = false
	for team, health in totals do
		if health > bestHealth then
			best, bestHealth, tied = team, health, false
		elseif health == bestHealth then
			tied = true
		end
	end
	return best, tied
end

local function firstAliveOnTeam(team: number): Player?
	for _, tank in Loader.ArenaService:Tanks() do
		if tank.alive and tank.team == team then
			return tank.player
		end
	end
	return nil
end

local function endByHealth()
	active = false
	local RoundService = Loader.RoundService
	if GameModes.IsTeams(RoundService:GetMode()) then
		local team, tied = teamHealthLeader()
		if team and not tied then
			RoundService:EndRound("Won", firstAliveOnTeam(team), team)
		else
			RoundService:EndRound("Draw", nil, nil)
		end
		return
	end
	local leader, tied = healthLeader()
	local won = leader ~= nil and not tied
	RoundService:EndRound(if won then "Won" else "Draw", if won then leader.player else nil)
end

local function beginTurn()
	if not active then
		return
	end
	local tank = nextTank()
	if not tank then
		return
	end

	if turnNumber >= RoundConfig.Turn.MaxRoundsPerPlayer * #order then
		endByHealth()
		return
	end

	turnNumber += 1
	current = tank
	wind = math.random(-ArenaConfig.WindMax, ArenaConfig.WindMax)
	turnTimer = TimerKit.Start(RoundConfig.Turn.Seconds)
	Loader.ArenaService:SetActive(tank)
	TurnState:Fire({
		userId = tank.userId,
		startedAt = turnTimer.startedAt,
		duration = turnTimer.duration,
		wind = wind,
		turnNumber = turnNumber,
	})
	if tank.player then
		GameEvents.TurnStarted:Fire(tank.player, turnNumber)
	elseif Loader.BotService then
		task.spawn(Loader.BotService.PlayTurn, Loader.BotService, tank, turnNumber)
	end
end

local function simTanks(): { PlanCore.SimTank }
	local list = {}
	for _, tank in Loader.ArenaService:Tanks() do
		table.insert(list, {
			userId = tank.userId,
			team = tank.team,
			x = tank.x,
			y = tank.y,
			health = tank.health,
			armor = tank.armor,
			alive = tank.alive,
		})
	end
	return list
end

local function blastCount(plan: PlanCore.Plan): number
	local count = 0
	for _, op in plan.ops do
		if op.blast then
			count += 1
		end
	end
	return count
end

local function applyPull(pull: BlastOps.Pull)
	local ArenaService = Loader.ArenaService
	for _, tank in BlastOps.ApplyPull(ArenaService:Heights(), ArenaService:Tanks() :: any, pull) do
		ArenaService:SendTank(tank :: any)
	end
end

local function applyBlast(shooter: Tank, shot: ShotInfo, blast: BlastOps.Blast, index: number)
	local ArenaService = Loader.ArenaService
	local heights = ArenaService:Heights()
	local first, last, hits = BlastOps.Apply(heights, ArenaService:Tanks() :: any, blast, shot.damageMul)
	local slice = {}
	if first and last then
		table.move(heights, first, last, 1, slice)
	end

	local rows = {}
	for _, hit in hits do
		local tank = hit.tank :: any
		table.insert(rows, { userId = tank.userId, damage = hit.damage, health = tank.health })
		-- Listeners treat both arguments as real Players, so the bot is never passed: to rewards,
		-- quests and stats it is neither a victim nor an attacker.
		local victim: Player?, attacker: Player? = tank.player, shooter.player
		if victim then
			local friendly = attacker ~= nil
				and (victim == attacker or Loader.RoundService:AreTeammates(victim, attacker))
			GameEvents.TankDamaged:Fire(victim, attacker, hit.damage)
			if hit.killed then
				GameEvents.TankDestroyed:Fire(victim, if friendly then nil else attacker)
			end
		end
	end

	BlastResolved:Fire({
		x = blast.x,
		y = blast.y,
		crater = blast.crater,
		radius = blast.radius,
		first = first,
		last = last,
		slice = slice,
		hits = rows,
		tanks = ArenaService:Views(),
		userId = shot.userId,
		weaponId = shot.weaponId,
		index = index,
		count = shot.blasts,
		final = index >= shot.blasts,
		shape = blast.shape,
		mound = blast.effect == "Mound" or nil,
		fx = blast.fx,
	})
end

local function finishTurn(shotToken: number)
	if shotToken ~= token or not active then
		return
	end
	resolving = false
	beginTurn()
end

-- Replays the planned timeline on the real arena. Errors are contained so a bad blast can never stall the round.
local function replay(shooter: Tank, shot: ShotInfo, plan: PlanCore.Plan, shotToken: number)
	local started = os.clock()
	local index = 0
	for _, op in plan.ops do
		local wait = op.at - (os.clock() - started)
		if wait > 0 then
			task.wait(wait)
		end
		if shotToken ~= token or not active then
			return
		end
		local ok, err = pcall(function()
			if op.pull then
				applyPull(op.pull)
			elseif op.blast then
				index += 1
				applyBlast(shooter, shot, op.blast, index)
			end
		end)
		if not ok then
			log:Error("shot step failed: %s", tostring(err))
		end
	end
	task.wait(RoundConfig.Turn.ResolveSeconds)
	finishTurn(shotToken)
end

local function projectilesPayload(plan: PlanCore.Plan): { { [string]: any } }
	local list = {}
	for _, projectile in plan.projectiles do
		table.insert(list, {
			samples = projectile.samples,
			flightSeconds = projectile.flightSeconds,
			delay = projectile.delay,
			kind = projectile.kind,
		})
	end
	return list
end

local function planInput(tank: Tank, weapon: WeaponConfig.Weapon, angle: number, power: number): PlanCore.Input
	local upgrade = WeaponUpgradeConfig.Levels[tank.weaponLevels[weapon.id] or 1] or WeaponUpgradeConfig.Levels[1]
	return {
		weapon = weapon,
		heights = Loader.ArenaService:Heights(),
		tanks = simTanks(),
		wind = wind,
		shooterId = tank.userId,
		shooterTeam = tank.team,
		teams = GameModes.IsTeams(Loader.RoundService:GetMode()),
		angle = angle,
		power = power,
		originX = tank.x,
		-- Fire from the turret, where clients draw the barrel, not from the ground under the tracks.
		originY = tank.y + TankConfig.BodySize.Y,
		blastMul = tank.blastMul * upgrade.blastMul,
		damageMul = tank.damageMul * upgrade.damageMul,
	}
end

local function handleFire(player: Player, data: any)
	if type(data) ~= "table" then
		return
	end
	local angle, power = data.angle, data.power
	if type(angle) ~= "number" or type(power) ~= "number" or angle ~= angle or power ~= power then
		return
	end
	local ok, reason = TurnService:Fire(Loader.ArenaService:TankOf(player), data.weaponId, angle, power)
	ShotResult:FireClient(player, if ok then { ok = true } else { ok = false, reason = reason })
end

local function tick()
	if not active or resolving then
		return
	end
	if not isAlive(current) then
		current = nil
		beginTurn()
		return
	end
	if not TimerKit.IsDone(turnTimer) then
		return
	end

	local player: Player? = (current :: Tank).player
	Loader.ArenaService:SetActive(nil)
	if player then
		local idle = (idleTurns[player] or 0) + 1
		idleTurns[player] = idle
		local studio = Loader.StudioTestService
		if idle >= RoundConfig.Turn.MaxIdleTurns and not (studio and studio:NeverDropIdle()) then
			log:Info("%s dropped after %d idle turns", player.Name, idle)
			Loader.RoundService:Drop(player)
		end
	end
	current = nil
	beginTurn()
end

function TurnService:Wind(): number
	return wind
end

function TurnService:Current(): Player?
	return if current then current.player else nil
end

function TurnService:CurrentTank(): Tank?
	return current
end

function TurnService:TurnNumber(): number
	return turnNumber
end

-- The exact input the real shot is simulated with, so the bot aims with the same physics.
function TurnService:PlanInput(tank: Tank, weapon: WeaponConfig.Weapon, angle: number, power: number): PlanCore.Input
	return planInput(tank, weapon, angle, power)
end

-- The one path a shot takes, from a player's FireShot or from the bot. Callers pass finite numbers.
function TurnService:Fire(tank: Tank?, weaponId: any, angle: number, power: number): (boolean, string?)
	if not active or resolving or tank == nil or tank ~= current or not tank.alive then
		return false, "NotYourTurn"
	end
	local weapon = if type(weaponId) == "string" then WeaponConfig.Weapons[weaponId] else nil
	if not weapon or not tank.unlocked[weapon.id] then
		return false, "UnknownWeapon"
	end
	if weapon.ammo ~= nil and (tank.ammo[weapon.id] or 0) <= 0 then
		return false, "OutOfAmmo"
	end

	tank.angle = math.clamp(angle, TankConfig.AngleMin, TankConfig.AngleMax)
	tank.power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
	tank.moveDir = 0
	if weapon.ammo ~= nil then
		tank.ammo[weapon.id] -= 1
	end

	local input = planInput(tank, weapon, tank.angle, tank.power)
	local plan = ShotPlan.Build(input)
	local shot: ShotInfo = {
		userId = tank.userId,
		weaponId = weapon.id,
		damageMul = input.damageMul,
		blasts = blastCount(plan),
	}

	resolving = true
	local player: Player? = tank.player
	if player then
		idleTurns[player] = 0
	end
	turnTimer = TimerKit.Start(0)
	Loader.ArenaService:SetActive(nil)
	local lead = plan.projectiles[1]
	local leadSamples = if lead then lead.samples else {}
	local leadEnd = leadSamples[#leadSamples]
	ShotFiredPacket:Fire({
		userId = tank.userId,
		weaponId = weapon.id,
		angle = tank.angle,
		power = tank.power,
		samples = leadSamples,
		flightSeconds = if lead then lead.flightSeconds else 0,
		impact = if leadEnd then { x = leadEnd[1], y = leadEnd[2] } else nil,
		projectiles = projectilesPayload(plan),
		duration = plan.duration,
		blasts = shot.blasts,
		ammo = tank.ammo,
	})
	if player then
		GameEvents.ShotFired:Fire(player, weapon.id)
	end

	task.spawn(replay, tank, shot, plan, token)
	return true, nil
end

function TurnService:Init() end

function TurnService:Start()
	FireShot.OnServerEvent:Connect(handleFire)

	GameEvents.RoundStarted:Connect(function()
		token += 1
		-- Taken from the arena rather than the event's player list, so the bot's tank gets turns too.
		order = table.clone(Loader.ArenaService:Tanks())
		if GameModes.IsTeams(Loader.RoundService:GetMode()) then
			table.sort(order, function(a: Tank, b: Tank): boolean
				return a.x < b.x
			end)
		end
		lastIndex = 0
		current = nil
		turnNumber = 0
		wind = 0
		resolving = false
		active = true
		table.clear(idleTurns)
	end)

	GameEvents.RoundEnded:Connect(function()
		token += 1
		active = false
		resolving = false
		current = nil
		Loader.ArenaService:SetActive(nil)
	end)

	Players.PlayerRemoving:Connect(function(player)
		idleTurns[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			local ok, err = pcall(tick)
			if not ok then
				log:Error("tick failed: %s", tostring(err))
			end
		end
	end)
end

return TurnService
