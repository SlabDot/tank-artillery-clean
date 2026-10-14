--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local BlastOps = require("@game/ServerScriptService/Modules/Weapons/BlastOps")
local PlanCore = require("@game/ServerScriptService/Modules/Weapons/PlanCore")
local ShotPlan = require("@game/ServerScriptService/Modules/Weapons/ShotPlan")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local WeaponRangeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponRangeConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")

local RequestWeaponPreview = Packet("RequestWeaponPreview")
local WeaponPreview = Packet("WeaponPreview")

local RANGE = WeaponRangeConfig

type Timeline = { [string]: any }

local WeaponPreviewService = {}

local log = Log.new("WeaponPreviewService")
local cache: { [string]: Timeline } = {}
-- A Variety preview is one timeline per look (`variant` 0 the party pack, then each ball), all sent for one request, so
-- the range fires the volley and then each ball in turn.
local VARIETY_LOOKS = 4
local waiting: { [string]: { Player } } = {}
local rangeHeights: Terrain.Heights? = nil
local plansSinceYield = 0

local function buildHeights(): Terrain.Heights
	local heights = table.create(ArenaConfig.Columns, RANGE.GroundHeight)
	for column = 1, ArenaConfig.Columns do
		local x = Terrain.ColumnCenter(column)
		for _, bump in RANGE.Bumps do
			local t = math.abs(x - bump.x) / bump.halfWidth
			if t < 1 then
				heights[column] += bump.height * (0.5 + 0.5 * math.cos(t * math.pi))
			end
		end
	end
	return heights
end

local function heightsOnce(): Terrain.Heights
	local heights = rangeHeights or buildHeights()
	rangeHeights = heights
	return heights
end

local function newTank(userId: number, x: number, heights: Terrain.Heights): PlanCore.SimTank
	return {
		userId = userId,
		team = if userId == RANGE.ShooterId then 1 else 2,
		x = x,
		y = Terrain.HeightAt(heights, x),
		health = TankConfig.MaxHealth,
		armor = TankConfig.MaxArmor,
		alive = true,
	}
end

local function targetX(weaponId: string): number
	local setup = RANGE.Setups[weaponId]
	return if setup and setup.targetX then setup.targetX else RANGE.TargetX
end

-- The dummy, plus any further dummies the weapon needs to show its trick (ids count down from TargetId).
local function freshTanks(heights: Terrain.Heights, weaponId: string): { PlanCore.SimTank }
	local tanks = {
		newTank(RANGE.ShooterId, RANGE.ShooterX, heights),
		newTank(RANGE.TargetId, targetX(weaponId), heights),
	}
	local setup = RANGE.Setups[weaponId]
	for index, x in if setup and setup.extras then setup.extras else {} do
		table.insert(tanks, newTank(RANGE.TargetId - index, x, heights))
	end
	return tanks
end

local function view(tank: PlanCore.SimTank): { [string]: any }
	return {
		userId = tank.userId,
		x = tank.x,
		y = tank.y,
		health = tank.health,
		maxHealth = TankConfig.MaxHealth,
		armor = tank.armor,
		maxArmor = TankConfig.MaxArmor,
		alive = tank.alive,
	}
end

local function views(tanks: { PlanCore.SimTank }): { { [string]: any } }
	local list = {}
	for _, tank in tanks do
		table.insert(list, view(tank))
	end
	return list
end

local function planInput(
	weapon: WeaponConfig.Weapon,
	level: number,
	angle: number,
	power: number,
	variant: number?
): PlanCore.Input
	local heights = heightsOnce()
	local leveled, damageMul, blastMul = WeaponLevel.Apply(weapon, level)
	return {
		weapon = leveled,
		heights = heights,
		tanks = freshTanks(heights, weapon.id),
		wind = RANGE.Wind,
		shooterId = RANGE.ShooterId,
		shooterTeam = 1,
		teams = false,
		angle = angle,
		power = power,
		originX = RANGE.ShooterX,
		originY = Terrain.HeightAt(heights, RANGE.ShooterX) + TankConfig.BodySize.Y,
		blastMul = blastMul,
		damageMul = damageMul,
		field = nil,
		variant = variant,
		level = level,
	}
end

-- Replays the plan's ops on throwaway copies, exactly as TurnService does on the real arena, and records what
-- clients would have been sent at each moment.
local function replay(input: PlanCore.Input, plan: PlanCore.Plan): ({ Timeline }, number, number)
	local heights = table.clone(input.heights)
	local tanks = freshTanks(heights, input.weapon.id)
	local blastTotal = 0
	for _, op in plan.ops do
		if op.blast then
			blastTotal += 1
		end
	end
	local events: { Timeline } = {}
	local dealt, selfHurt, index = 0, 0, 0
	for _, op in plan.ops do
		local pull, source = op.pull, op.blast
		if pull then
			BlastOps.ApplyPull(heights, tanks :: any, pull)
			table.insert(events, { at = op.at, tanks = views(tanks) })
		elseif source then
			index += 1
			local blast = table.clone(source)
			local first, last, hits = BlastOps.Apply(heights, tanks :: any, blast, input.damageMul)
			local slice = {}
			if first and last then
				table.move(heights, first, last, 1, slice)
			end
			local rows = {}
			for _, hit in hits do
				local tank = hit.tank
				table.insert(rows, { userId = tank.userId, damage = hit.damage, health = tank.health })
				if tank.userId ~= RANGE.ShooterId then
					dealt += hit.damage
				else
					selfHurt += hit.damage
				end
			end
			table.insert(events, {
				at = op.at,
				blast = {
					x = blast.x,
					y = blast.y,
					crater = blast.crater,
					radius = blast.radius,
					first = first,
					last = last,
					slice = slice,
					hits = rows,
					tanks = views(tanks),
					userId = input.shooterId,
					weaponId = input.weapon.id,
					index = index,
					count = blastTotal,
					final = index >= blastTotal,
					shape = blast.shape,
					mound = blast.effect == "Mound" or nil,
					fx = blast.fx,
				},
			})
		end
	end
	return events, dealt, selfHurt
end

local function closest(plan: PlanCore.Plan, x: number): number
	local aimY = Terrain.HeightAt(heightsOnce(), x) + TankConfig.BodySize.Y / 2
	local best = math.huge
	for _, op in plan.ops do
		local blast = op.blast
		if blast then
			best = math.min(best, math.sqrt((blast.x - x) ^ 2 + (blast.y - aimY) ^ 2))
		end
	end
	return best
end

-- Times a shell bottomed out on the ground and flew on: a bounce.
local function touches(samples: { { number } }): number
	local heights = heightsOnce()
	local count = 0
	for index = 2, #samples - 1 do
		local before, here, after = samples[index - 1][2], samples[index][2], samples[index + 1][2]
		local near = here - Terrain.HeightAt(heights, samples[index][1]) <= RANGE.TouchStuds
		if near and before > here and after > here then
			count += 1
		end
	end
	return count
end

-- How much of the weapon's trick the shot shows: every projectile after the first (rolls, splits, drops, wheels), every
-- bounce and every real blast. Without this the search always picks a plain direct hit.
local function stages(plan: PlanCore.Plan): number
	local count = math.max(0, #plan.projectiles - 1)
	local lead = plan.projectiles[1]
	if lead then
		count += touches(lead.samples)
	end
	for _, op in plan.ops do
		if op.blast and op.blast.radius > 0 then
			count += 1
		end
	end
	return count
end

-- Studs the shot spends past the ends of the drawn strip, where nobody can see it.
local function offStrip(plan: PlanCore.Plan): number
	local worst = 0
	for _, projectile in plan.projectiles do
		for _, sample in projectile.samples do
			worst = math.max(worst, RANGE.DrawFrom - sample[1], sample[1] - RANGE.DrawTo)
		end
	end
	return worst
end

local function peak(plan: PlanCore.Plan): number
	local top = RANGE.GroundHeight
	for _, projectile in plan.projectiles do
		for _, sample in projectile.samples do
			top = math.max(top, sample[2])
		end
	end
	return top - RANGE.GroundHeight
end

local function simulate(
	weapon: WeaponConfig.Weapon,
	level: number,
	angle: number,
	power: number,
	variant: number?
): (number, PlanCore.Input, PlanCore.Plan, { Timeline })
	plansSinceYield += 1
	if plansSinceYield >= RANGE.PlansPerFrame then
		plansSinceYield = 0
		task.wait()
	end
	local input = planInput(weapon, level, angle, power, variant)
	local plan = ShotPlan.Build(input)
	local events, dealt, selfHurt = replay(input, plan)
	local setup = RANGE.Setups[weapon.id]
	local stageWeight = if setup and setup.stageWeight then setup.stageWeight else RANGE.StageWeight
	local score = dealt * RANGE.DamageWeight
		- selfHurt * RANGE.SelfHitWeight
		- closest(plan, targetX(weapon.id))
		- peak(plan) * RANGE.HeightWeight
		+ math.min(stages(plan), RANGE.MaxStages) * stageWeight
		- offStrip(plan) * RANGE.OffStripWeight
	return score, input, plan, events
end

local function search(weapon: WeaponConfig.Weapon, level: number, variant: number?): (number, number)
	local angleStep = (RANGE.AngleHigh - RANGE.AngleLow) / math.max(1, RANGE.AngleSteps - 1)
	local powerStep = (TankConfig.PowerMax - TankConfig.PowerMin) / math.max(1, RANGE.PowerSteps - 1)
	local bestAngle, bestPower, bestScore = TankConfig.AngleStart, TankConfig.PowerStart, -math.huge
	local function try(angle: number, power: number)
		angle = math.clamp(angle, RANGE.AngleLow, RANGE.AngleHigh)
		power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
		local ok, score = pcall(function(): number
			return (simulate(weapon, level, angle, power, variant))
		end)
		if not ok then
			log:WarnOnce(weapon.id, "simulating %s failed: %s", weapon.id, tostring(score))
		elseif score > bestScore then
			bestAngle, bestPower, bestScore = angle, power, score
		end
	end
	for angleIndex = 0, RANGE.AngleSteps - 1 do
		for powerIndex = 0, RANGE.PowerSteps - 1 do
			try(RANGE.AngleLow + angleIndex * angleStep, TankConfig.PowerMin + powerIndex * powerStep)
		end
	end
	local coarseAngle, coarsePower = bestAngle, bestPower
	for dAngle = -1, 1 do
		for dPower = -1, 1 do
			try(coarseAngle + dAngle * angleStep / 2, coarsePower + dPower * powerStep / 2)
		end
	end
	return bestAngle, bestPower
end

local function projectiles(plan: PlanCore.Plan): { { [string]: any } }
	local list = {}
	for _, projectile in plan.projectiles do
		table.insert(list, {
			samples = projectile.samples,
			flightSeconds = projectile.flightSeconds,
			delay = projectile.delay,
			kind = projectile.kind,
			variant = projectile.variant,
		})
	end
	return list
end

local function build(weapon: WeaponConfig.Weapon, level: number, variant: number?): Timeline
	local angle, power = search(weapon, level, variant)
	local _, input, plan, events = simulate(weapon, level, angle, power, variant)
	local lead = plan.projectiles[1]
	local leadSamples = if lead then lead.samples else {}
	local leadEnd = leadSamples[#leadSamples]
	return {
		weaponId = weapon.id,
		level = level,
		variant = variant,
		shooterId = RANGE.ShooterId,
		targetId = RANGE.TargetId,
		heights = input.heights,
		tanks = views(input.tanks),
		duration = plan.duration,
		shot = {
			userId = RANGE.ShooterId,
			weaponId = weapon.id,
			weaponLevel = level,
			angle = angle,
			power = power,
			samples = leadSamples,
			flightSeconds = if lead then lead.flightSeconds else 0,
			impact = if leadEnd then { x = leadEnd[1], y = leadEnd[2] } else nil,
			projectiles = projectiles(plan),
			duration = plan.duration,
			blasts = #events,
		},
		events = events,
	}
end

local function savedLevel(player: Player, weaponId: string): number
	local DataManager = Loader.DataManager
	local ok, saved = pcall(function()
		return DataManager:GetValue(player, `WeaponLevels.{weaponId}`)
	end)
	local level = if ok and type(saved) == "number" then saved else 1
	return math.clamp(math.floor(level), 1, WeaponUpgradeConfig.MaxLevel)
end

local function deliver(key: string, weaponId: string, timeline: Timeline?)
	local players: { Player } = waiting[key] or {}
	waiting[key] = nil
	for _, player in players do
		if player.Parent then
			WeaponPreview:FireClient(player, timeline or { weaponId = weaponId, failed = true })
		end
	end
end

local serve: (player: Player, weapon: WeaponConfig.Weapon, level: number, variant: number?) -> ()

-- Locked weapons can be previewed too: the panels show every weapon as a showcase, and nothing here is granted.
local function onRequest(player: Player, data: any)
	if type(data) ~= "table" or type(data.weaponId) ~= "string" then
		return
	end
	local weapon = WeaponConfig.Weapons[data.weaponId]
	if not weapon then
		return
	end
	local level = savedLevel(player, weapon.id)
	-- At its party level every Variety shot is all four balls at once, so that preview is a single timeline.
	if weapon.behavior ~= "Variety" or level >= (weapon.tune.partyLevel or math.huge) then
		serve(player, weapon, level, nil)
		return
	end
	for variant = 0, VARIETY_LOOKS do
		serve(player, weapon, level, variant)
	end
end

function serve(player: Player, weapon: WeaponConfig.Weapon, level: number, variant: number?)
	local key = if variant then `{weapon.id}:{level}:{variant}` else `{weapon.id}:{level}`
	local cached = cache[key]
	if cached then
		WeaponPreview:FireClient(player, cached)
		return
	end
	local queue = waiting[key]
	if queue then
		if not table.find(queue, player) then
			table.insert(queue, player)
		end
		return
	end
	waiting[key] = { player }
	local ok, result = pcall(build, weapon, level, variant)
	if ok then
		cache[key] = result
		deliver(key, weapon.id, result)
	else
		log:Error("preview for %s failed: %s", key, tostring(result))
		deliver(key, weapon.id, nil)
	end
end

function WeaponPreviewService:Init() end

-- Builds every weapon's level 1 preview ahead of any request, one at a time, so the first pick is instant.
local function warm()
	for _, weaponId in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[weaponId]
		local key = `{weaponId}:1`
		if weapon and weapon.behavior ~= "Variety" and not cache[key] and not waiting[key] then
			waiting[key] = {}
			local ok, result = pcall(build, weapon, 1)
			if ok then
				cache[key] = result
				deliver(key, weaponId, result)
			else
				log:Error("warming %s failed: %s", key, tostring(result))
				deliver(key, weaponId, nil)
			end
			task.wait(RANGE.WarmGap)
		end
	end
end

local function checkWeapons()
	local listed: { [string]: boolean } = {}
	for _, weaponId in WeaponConfig.Order do
		listed[weaponId] = true
		if not WeaponConfig.Weapons[weaponId] then
			log:Error("WeaponConfig.Order names unknown weapon %s", weaponId)
		end
	end
	for weaponId in WeaponConfig.Weapons do
		if not listed[weaponId] then
			log:Error("weapon %s is missing from WeaponConfig.Order", weaponId)
		end
		if not ImagesConfig.Weapons[weaponId] then
			log:Error("weapon %s has no ImagesConfig.Weapons art", weaponId)
		end
	end
end

function WeaponPreviewService:Start()
	checkWeapons()
	-- The weapon range lives in the lobby; a match server warming every preview would spend seconds of server time
	-- just as its players arrive.
	if ServerRole.IsMatchServer() then
		return
	end
	PacketGuard.connect(RequestWeaponPreview, "RequestWeaponPreview", RANGE.RequestGap, onRequest)
	task.delay(RANGE.WarmDelay, warm)
end

return WeaponPreviewService
