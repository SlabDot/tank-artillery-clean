--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)

local TurnState = Packet("TurnState")
local FireShot = Packet("FireShot")
local ShotFiredPacket = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local ShotResult = Packet("ShotResult")

local TICK_SECONDS = 0.25
-- Damage falls off linearly to this fraction at the edge of a blast.
local EDGE_DAMAGE_FRACTION = 0.3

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

local function raiseMound(cx: number, radius: number): (number?, number?, { number })
	local ArenaService = Loader.ArenaService
	local heights = ArenaService:Heights()
	local first: number?
	local last: number?
	for column = Terrain.ColumnOf(cx - radius), Terrain.ColumnOf(cx + radius) do
		local dx = Terrain.ColumnCenter(column) - cx
		if math.abs(dx) < radius then
			local height = heights[column]
			local raised = height + math.sqrt(radius * radius - dx * dx)
			raised = math.clamp(raised, ArenaConfig.MinHeight, ArenaConfig.MaxHeight)
			if raised ~= height then
				heights[column] = raised
				first = first or column
				last = column
			end
		end
	end
	local slice = {}
	if first and last then
		table.move(heights, first, last, 1, slice)
		for _, tank in ArenaService:Tanks() do
			if tank.alive then
				tank.y = Terrain.HeightAt(heights, tank.x)
			end
		end
	end
	return first, last, slice
end

local function simulateBounces(
	heights: Terrain.Heights,
	weapon: WeaponConfig.Weapon,
	first: Ballistics.Shot,
	angle: number,
	power: number,
	targets: { Ballistics.Target },
	shooterId: number
): Ballistics.Shot
	local bounces = weapon.bounces or 0
	if bounces <= 0 or first.kind ~= "Terrain" then
		return first
	end

	local samples = table.clone(first.samples)
	local leg = first
	local speedScale = ArenaConfig.SpeedPerPower * weapon.speedMul
	local reach = TankConfig.BarrelLength + TankConfig.MuzzleClearance
	local keep = weapon.bounceKeep or 0.5
	local slopeRun = ArenaConfig.ColumnWidth
	for _ = 1, bounces do
		if leg.kind ~= "Terrain" then
			break
		end
		-- Semi-implicit Euler adds a * dt every step, so the landing velocity is exact from flight time.
		local radians = math.rad(angle)
		local vx = math.cos(radians) * power * speedScale + wind * ArenaConfig.WindAcceleration * leg.flightSeconds
		local vy = math.sin(radians) * power * speedScale - ArenaConfig.Gravity * leg.flightSeconds

		local x = leg.impactX
		local slope = (Terrain.HeightAt(heights, x + slopeRun) - Terrain.HeightAt(heights, x - slopeRun)) / (slopeRun * 2)
		local length = math.sqrt(slope * slope + 1)
		local nx, ny = -slope / length, 1 / length
		local along = vx * nx + vy * ny
		vx = (vx - 2 * along * nx) * keep
		vy = (vy - 2 * along * ny) * keep
		local speed = math.sqrt(vx * vx + vy * vy)
		if speed < WeaponConfig.BounceMinSpeed then
			break
		end

		angle = math.deg(math.atan2(vy, vx))
		power = speed / speedScale
		radians = math.rad(angle)
		local startY = math.max(leg.impactY, Terrain.HeightAt(heights, x)) + WeaponConfig.BounceLift
		local nextLeg = Ballistics.Simulate(
			heights,
			x - math.cos(radians) * reach,
			startY - math.sin(radians) * reach,
			angle,
			power,
			weapon.speedMul,
			wind,
			targets,
			shooterId
		)
		table.move(nextLeg.samples, 2, #nextLeg.samples, #samples + 1, samples)
		leg = nextLeg
	end
	if leg == first then
		return first
	end

	return {
		samples = samples,
		impactX = leg.impactX,
		impactY = leg.impactY,
		-- Clients play samples at a fixed rate, so the joined path is timed by its sample count.
		flightSeconds = (#samples - 1) * ArenaConfig.SimStep * ArenaConfig.SampleEvery,
		kind = leg.kind,
		hitId = leg.hitId,
	}
end

local function resolveBlast(
	shooter: Player,
	weapon: WeaponConfig.Weapon,
	shot: Ballistics.Shot,
	blastMul: number,
	damageMul: number,
	shotToken: number
)
	if shotToken ~= token or not active then
		return
	end

	local ArenaService = Loader.ArenaService
	local crater = weapon.crater * blastMul
	local radius = weapon.radius * blastMul
	local first: number?, last: number?, slice: { number }
	if weapon.effect == "Mound" then
		first, last, slice = raiseMound(shot.impactX, crater)
	else
		first, last, slice = ArenaService:Carve(shot.impactX, shot.impactY, crater)
	end

	local hits = {}
	for _, tank in ArenaService:Tanks() do
		if tank.alive then
			local dx = tank.x - shot.impactX
			local dy = tank.y - shot.impactY
			local distance = math.sqrt(dx * dx + dy * dy)
			if distance <= radius then
				local falloff = 1 - (1 - EDGE_DAMAGE_FRACTION) * (distance / radius)
				local amount = math.max(1, math.floor(weapon.damage * damageMul * falloff + 0.5))
				amount = math.min(amount, tank.health)
				tank.health -= amount
				local friendly = tank.player == shooter or Loader.RoundService:AreTeammates(tank.player, shooter)
				local killer = if friendly then nil else shooter
				table.insert(hits, { userId = tank.userId, damage = amount, health = tank.health })
				GameEvents.TankDamaged:Fire(tank.player, shooter, amount)
				if tank.health <= 0 then
					tank.alive = false
					GameEvents.TankDestroyed:Fire(tank.player, killer)
				end
			end
		end
	end

	BlastResolved:Fire({
		x = shot.impactX,
		y = shot.impactY,
		crater = crater,
		radius = radius,
		first = first,
		last = last,
		slice = slice,
		hits = hits,
		tanks = ArenaService:Views(),
	})

	task.delay(RoundConfig.Turn.ResolveSeconds, function()
		if shotToken ~= token or not active then
			return
		end
		resolving = false
		beginTurn()
	end)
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
	if not weapon then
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

	local targets: { Ballistics.Target } = {}
	for _, other in ArenaService:Tanks() do
		if other.alive then
			table.insert(targets, { id = other.userId, x = other.x, y = other.y + TankConfig.BodySize.Y / 2 })
		end
	end
	local heights = ArenaService:Heights()
	local firstLeg = Ballistics.Simulate(
		heights,
		tank.x,
		-- Fire from the turret, where clients draw the barrel, not from the ground under the tracks.
		tank.y + TankConfig.BodySize.Y,
		tank.angle,
		tank.power,
		weapon.speedMul,
		wind,
		targets,
		tank.userId
	)
	local shot = simulateBounces(heights, weapon, firstLeg, tank.angle, tank.power, targets, tank.userId)

	resolving = true
	idleTurns[player] = 0
	turnTimer = TimerKit.Start(0)
	ArenaService:SetActive(nil)
	ShotResult:FireClient(player, { ok = true })
	ShotFiredPacket:Fire({
		userId = tank.userId,
		weaponId = weapon.id,
		angle = tank.angle,
		power = tank.power,
		samples = shot.samples,
		flightSeconds = shot.flightSeconds,
		impact = { x = shot.impactX, y = shot.impactY },
		ammo = tank.ammo,
	})
	GameEvents.ShotFired:Fire(player, weapon.id)

	local shotToken = token
	local blastMul, damageMul = tank.blastMul, tank.damageMul
	task.delay(shot.flightSeconds, resolveBlast, player, weapon, shot, blastMul, damageMul, shotToken)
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
