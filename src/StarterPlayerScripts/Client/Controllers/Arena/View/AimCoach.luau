--!strict
-- An aim that lands on the opponent this turn, found by flying the same shot the server will (wind and ground
-- included), and whether the player's own aim lands there yet. The first match shows it as a ring to drag to.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Ballistics = require(ReplicatedStorage.Shared.Util.Match.Ballistics)
local TankConfig = require(ReplicatedStorage.Shared.Config.Match.TankConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local AimGuide = require(script.Parent:WaitForChild("AimGuide"))
local ArenaContext = require(script.Parent:WaitForChild("ArenaContext"))

-- Tried in order, as degrees above the ground toward the opponent: a comfortable lob first.
local LEANS = { 50, 45, 55, 40, 60, 35, 65, 30, 70 }
local POWER_STEP = 2
-- A search flies hundreds of shots, so it waits until the tank has stopped: while it rolls the last answer stands.
local SETTLE_STUDS = 0.25

export type Aim = { angle: number, power: number }

local AimCoach = {}

local cachedKey: string? = nil
local cachedAim: Aim? = nil

local function opponent(): ArenaContext.TankView?
	local mine = ArenaContext.MyTank()
	for _, tank in ArenaContext.tankOrder do
		if tank ~= mine and tank.alive then
			return tank
		end
	end
	return nil
end

local function targets(): { Ballistics.Target }
	local list = {}
	for _, tank in ArenaContext.tankOrder do
		if tank.alive then
			table.insert(list, { id = tank.userId, x = tank.x, y = tank.y + TankConfig.BodySize.Y / 2 })
		end
	end
	return list
end

local function lands(mine: ArenaContext.TankView, enemy: ArenaContext.TankView, weaponId: string, angle: number, power: number): boolean
	local weapon = WeaponConfig.Weapons[weaponId]
	local turn = ArenaContext.turn
	local shot = Ballistics.Simulate(
		ArenaContext.heights,
		mine.x,
		mine.y + TankConfig.BodySize.Y,
		angle,
		power,
		if weapon then weapon.speedMul else 1,
		if turn then turn.wind else 0,
		targets(),
		mine.userId
	)
	return shot.hitId == enemy.userId
end

-- The middle of the band of powers that hit at `angle`, so a slightly-off drag still lands.
local function powerFor(mine: ArenaContext.TankView, enemy: ArenaContext.TankView, weaponId: string, angle: number): number?
	for power = TankConfig.PowerMin, TankConfig.PowerMax, POWER_STEP do
		if lands(mine, enemy, weaponId, angle, power) then
			local low, high = power, power
			while low > TankConfig.PowerMin and lands(mine, enemy, weaponId, angle, low - 1) do
				low -= 1
			end
			while high < TankConfig.PowerMax and lands(mine, enemy, weaponId, angle, high + 1) do
				high += 1
			end
			return math.floor((low + high) / 2 + 0.5)
		end
	end
	return nil
end

-- An aim that hits the opponent with `weaponId` this turn, or nil when none does (a hill in the way).
function AimCoach.Solve(weaponId: string): Aim?
	local mine, enemy, turn = ArenaContext.MyTank(), opponent(), ArenaContext.turn
	if not mine or not enemy or not turn then
		return nil
	end
	local key = `{math.floor(mine.x * 2)}|{math.floor(enemy.x * 2)}|{turn.wind}|{weaponId}|{ArenaContext.shotId}`
	if key == cachedKey then
		return cachedAim
	end
	local rolling = ArenaContext.held.move ~= 0 or math.abs(mine.displayX - mine.x) > SETTLE_STUDS
	if rolling and cachedKey ~= nil then
		return cachedAim
	end
	cachedKey, cachedAim = key, nil
	local right = enemy.x >= mine.x
	for _, lean in LEANS do
		local angle = if right then lean else 180 - lean
		local power = powerFor(mine, enemy, weaponId, angle)
		if power then
			cachedAim = { angle = angle, power = power }
			break
		end
	end
	return cachedAim
end

-- True when the player's current aim, with the weapon they hold, would hit the opponent.
function AimCoach.OnTarget(): boolean
	local mine, enemy = ArenaContext.MyTank(), opponent()
	if not mine or not enemy or not ArenaContext.turn then
		return false
	end
	return lands(mine, enemy, ArenaContext.weaponId, ArenaContext.angle, ArenaContext.power)
end

-- Where on screen the aim's own point sits for `aim`; a drag moves it there.
function AimCoach.DragPoint(aim: Aim): Vector2?
	return AimGuide.HandleOnScreen(aim.angle, aim.power)
end

-- The opponent's health, for telling a hit from a miss.
function AimCoach.OpponentHealth(): number?
	local enemy = opponent()
	return if enemy then enemy.health + enemy.armor else nil
end

function AimCoach.Reset()
	cachedKey, cachedAim = nil, nil
end

return AimCoach
