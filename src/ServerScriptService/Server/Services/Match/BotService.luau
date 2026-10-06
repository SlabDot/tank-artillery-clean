--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local BotConfig = require(ReplicatedStorage.Shared.Config.BotConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local ShotPlan = require(ServerScriptService.Modules.Weapons.ShotPlan)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)

local SELF_HIT_PENALTY = 1000

-- ArenaService.Tank; the bot's own tank has `bot = true` and no player.
type Tank = any

local BotService = {}

local log = Log.new("BotService")
local plansSinceYield = 0

local function stillTurn(tank: Tank, turn: number): boolean
	local TurnService = Loader.TurnService
	return tank.alive and TurnService:CurrentTank() == tank and TurnService:TurnNumber() == turn
end

local function pickTarget(tank: Tank): Tank?
	local best: Tank? = nil
	local bestGap = math.huge
	for _, other in Loader.ArenaService:Tanks() do
		local gap = math.abs(other.x - tank.x)
		if other ~= tank and other.alive and gap < bestGap then
			best, bestGap = other, gap
		end
	end
	return best
end

local function usable(tank: Tank, weapon: WeaponConfig.Weapon?): boolean
	return weapon ~= nil
		and weapon.damage > 0
		and tank.unlocked[weapon.id] == true
		and (weapon.ammo == nil or (tank.ammo[weapon.id] or 0) > 0)
end

local function pickWeapon(tank: Tank): WeaponConfig.Weapon?
	local default = WeaponConfig.Weapons[WeaponConfig.Default]
	local specials = {}
	local unlimited = {}
	for _, id in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[id]
		if usable(tank, weapon) then
			table.insert(if weapon.ammo == nil then unlimited else specials, weapon :: WeaponConfig.Weapon)
		end
	end
	if #specials > 0 and math.random() < BotConfig.SpecialChance then
		return specials[math.random(#specials)]
	end
	if usable(tank, default) then
		return default
	end
	return unlimited[1] or specials[1]
end

local function score(tank: Tank, target: Tank, weapon: WeaponConfig.Weapon, angle: number, power: number): number
	plansSinceYield += 1
	if plansSinceYield >= BotConfig.PlansPerFrame then
		plansSinceYield = 0
		task.wait()
	end

	local plan = ShotPlan.Build(Loader.TurnService:PlanInput(tank, weapon, angle, power))
	local aimY = target.y + TankConfig.BodySize.Y / 2
	local best = math.huge
	local selfHit = false
	for _, op in plan.ops do
		local blast = op.blast
		if blast then
			best = math.min(best, math.sqrt((blast.x - target.x) ^ 2 + (blast.y - aimY) ^ 2))
			selfHit = selfHit or math.abs(blast.x - tank.x) < blast.radius + TankConfig.HitRadius
		end
	end
	return if selfHit then best + SELF_HIT_PENALTY else best
end

local function aim(tank: Tank, target: Tank, weapon: WeaponConfig.Weapon): (number, number)
	local toward = function(elevation: number): number
		return if target.x >= tank.x then elevation else 180 - elevation
	end
	local angleStep = (BotConfig.AngleHigh - BotConfig.AngleLow) / math.max(1, BotConfig.AngleSteps - 1)
	local powerStep = (TankConfig.PowerMax - TankConfig.PowerMin) / math.max(1, BotConfig.PowerSteps - 1)

	local bestElevation, bestPower, bestScore = BotConfig.AngleLow, TankConfig.PowerStart, math.huge
	local function try(elevation: number, power: number)
		elevation = math.clamp(elevation, BotConfig.AngleLow, BotConfig.AngleHigh)
		power = math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
		local value = score(tank, target, weapon, toward(elevation), power)
		if value < bestScore then
			bestElevation, bestPower, bestScore = elevation, power, value
		end
	end

	for angleIndex = 0, BotConfig.AngleSteps - 1 do
		for powerIndex = 0, BotConfig.PowerSteps - 1 do
			try(BotConfig.AngleLow + angleIndex * angleStep, TankConfig.PowerMin + powerIndex * powerStep)
		end
	end
	local coarseElevation, coarsePower = bestElevation, bestPower
	for dAngle = -1, 1 do
		for dPower = -1, 1 do
			try(coarseElevation + dAngle * angleStep / 2, coarsePower + dPower * powerStep / 2)
		end
	end
	return toward(bestElevation), bestPower
end

local function jitter(amount: number): number
	return (math.random() * 2 - 1) * amount
end

function BotService:StartDuel(player: Player): boolean
	if player.Parent == nil then
		return false
	end
	local started = Loader.RoundService:StartRound({ player }, nil, BotConfig.Mode :: any, true)
	if started then
		log:Info("practice duel for %s", player.Name)
	end
	return started
end

function BotService:PlayTurn(tank: Tank, turn: number)
	task.wait(BotConfig.ThinkSeconds)
	if not stillTurn(tank, turn) then
		return
	end
	local target = pickTarget(tank)
	local weapon = pickWeapon(tank)
	if not target or not weapon then
		return
	end

	local angle, power = aim(tank, target, weapon)
	if not stillTurn(tank, turn) then
		return
	end
	tank.angle = math.clamp(angle + jitter(BotConfig.AngleJitter), TankConfig.AngleMin, TankConfig.AngleMax)
	tank.power = math.clamp(power + jitter(BotConfig.PowerJitter), TankConfig.PowerMin, TankConfig.PowerMax)
	Loader.ArenaService:SendTank(tank)

	task.wait(BotConfig.AimSeconds)
	if not stillTurn(tank, turn) then
		return
	end
	local ok, reason = Loader.TurnService:Fire(tank, weapon.id, tank.angle, tank.power)
	if not ok then
		log:Warn("bot shot refused: %s", tostring(reason))
	end
end

function BotService:Init() end

function BotService:Start() end

return BotService
