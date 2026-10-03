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
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)

local TurnState = Packet("TurnState")
local FireShot = Packet("FireShot")
local ShotFiredPacket = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local ShotResult = Packet("ShotResult")

local TICK_SECONDS = 0.25

type ShotInfo = { userId: number, weaponId: string, damageMul: number, blasts: number }

local TurnService = {}

local log = Log.new("TurnService")
local order: { Player } = {}
local lastIndex = 0
local current: Player? = nil
local turnTimer: TimerKit.Timer = TimerKit.Start(0)
local turnNumber = 0
local wind = 0
local resolving = false
local active = false
local token = 0
local idleTurns: { [Player]: number } = {}

local function isAlive(player: Player?): boolean
	return player ~= nil and player.Parent ~= nil and Loader.RoundService:IsInRound(player)
end

local function nextPlayer(): Player?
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

local function healthLeader(): (Player?, boolean)
	local best: Player? = nil
	local bestHealth = -1
	local tied = false
	for _, tank in Loader.ArenaService:Tanks() do
		if tank.alive then
			if tank.health > bestHealth then
				best, bestHealth, tied = tank.player, tank.health, false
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
	if RoundService:GetMode() == "Teams" then
		local team, tied = teamHealthLeader()
		if team and not tied then
			RoundService:EndRound("Won", firstAliveOnTeam(team), team)
		else
			RoundService:EndRound("Draw", nil, nil)
		end
		return
	end
	local leader, tied = healthLeader()
	RoundService:EndRound(if leader and not tied then "Won" else "Draw", if tied then nil else leader)
end

local function beginTurn()
	if not active then
		return
	end
	local player = nextPlayer()
	if not player then
		return
	end

	if turnNumber >= RoundConfig.Turn.MaxRoundsPerPlayer * #order then
		endByHealth()
		return
	end

	turnNumber += 1
	current = player
	wind = math.random(-ArenaConfig.WindMax, ArenaConfig.WindMax)
	turnTimer = TimerKit.Start(RoundConfig.Turn.Seconds)
	Loader.ArenaService:SetActive(player)
	TurnState:Fire({
		userId = player.UserId,
		startedAt = turnTimer.startedAt,
		duration = turnTimer.duration,
		wind = wind,
		turnNumber = turnNumber,
	})
	GameEvents.TurnStarted:Fire(player, turnNumber)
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

local function applyBlast(shooter: Player, shot: ShotInfo, blast: BlastOps.Blast, index: number)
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
		local friendly = tank.player == shooter or Loader.RoundService:AreTeammates(tank.player, shooter)
		table.insert(rows, { userId = tank.userId, damage = hit.damage, health = tank.health })
		GameEvents.TankDamaged:Fire(tank.player, shooter, hit.damage)
		if hit.killed then
			GameEvents.TankDestroyed:Fire(tank.player, if friendly then nil else shooter)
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
local function replay(shooter: Player, shot: ShotInfo, plan: PlanCore.Plan, shotToken: number)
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

local function handleFire(player: Player, data: any)
	if type(data) ~= "table" then
		return
	end
	local ArenaService = Loader.ArenaService
	local tank = ArenaService:TankOf(player)
	if not active or resolving or player ~= current or not tank or not tank.alive then
		ShotResult:FireClient(player, { ok = false, reason = "NotYourTurn" })
		return
	end

	local angle, power, weaponId = data.angle, data.power, data.weaponId
	if type(angle) ~= "number" or type(power) ~= "number" or angle ~= angle or power ~= power then
		return
	end
	local weapon = if type(weaponId) == "string" then WeaponConfig.Weapons[weaponId] else nil
	if not weapon or not tank.unlocked[weapon.id] then
		ShotResult:FireClient(player, { ok = false, reason = "UnknownWeapon" })
		return
	end
	if weapon.ammo ~= nil and (tank.ammo[weapon.id] or 0) <= 0 then
		ShotResult:FireClient(player, { ok = false, reason = "OutOfAmmo" })
		return
	end

	tank.angle = math.clamp(angle, TankConfig.AngleMin, TankConfig.AngleMax)
	tank.power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
	tank.moveDir = 0
	if weapon.ammo ~= nil then
		tank.ammo[weapon.id] -= 1
	end

	local plan = ShotPlan.Build({
		weapon = weapon,
		heights = ArenaService:Heights(),
		tanks = simTanks(),
		wind = wind,
		shooterId = tank.userId,
		shooterTeam = tank.team,
		teams = Loader.RoundService:GetMode() == "Teams",
		angle = tank.angle,
		power = tank.power,
		originX = tank.x,
		-- Fire from the turret, where clients draw the barrel, not from the ground under the tracks.
		originY = tank.y + TankConfig.BodySize.Y,
		blastMul = tank.blastMul,
		damageMul = tank.damageMul,
	})
	local shot: ShotInfo = {
		userId = tank.userId,
		weaponId = weapon.id,
		damageMul = tank.damageMul,
		blasts = blastCount(plan),
	}

	resolving = true
	idleTurns[player] = 0
	turnTimer = TimerKit.Start(0)
	ArenaService:SetActive(nil)
	ShotResult:FireClient(player, { ok = true })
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
	GameEvents.ShotFired:Fire(player, weapon.id)

	task.spawn(replay, player, shot, plan, token)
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

	local player = current :: Player
	local idle = (idleTurns[player] or 0) + 1
	idleTurns[player] = idle
	Loader.ArenaService:SetActive(nil)
	if idle >= RoundConfig.Turn.MaxIdleTurns then
		log:Info("%s dropped after %d idle turns", player.Name, idle)
		Loader.RoundService:Drop(player)
	end
	current = nil
	beginTurn()
end

function TurnService:Wind(): number
	return wind
end

function TurnService:Current(): Player?
	return current
end

function TurnService:Init() end

function TurnService:Start()
	FireShot.OnServerEvent:Connect(handleFire)

	GameEvents.RoundStarted:Connect(function(_matchId: number, players: { Player })
		token += 1
		order = table.clone(players)
		if Loader.RoundService:GetMode() == "Teams" then
			table.sort(order, function(a: Player, b: Player): boolean
				local tankA, tankB = Loader.ArenaService:TankOf(a), Loader.ArenaService:TankOf(b)
				return (tankA and tankA.x or 0) < (tankB and tankB.x or 0)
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
