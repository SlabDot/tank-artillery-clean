--!strict
-- An aim that lands on the opponent this turn, and whether the player's own aim matches it yet. The server plans it
-- like a real shot (BotService:CoachAim), so every weapon's own flight counts; the first match shows it as a ring.

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local AimGuide = require("./AimGuide")
local ArenaContext = require("./ArenaContext")

local AimHint = Packet("AimHint")

-- A search flies dozens of shots on the server, so it waits until the tank has stopped: while it rolls the last
-- answer stands.
local SETTLE_STUDS = 0.25
-- An unanswered ask (dropped by the rate limit) is asked again after this long.
local ASK_AGAIN_SECONDS = 1
-- How close the player's aim must be to the hinted one to count as on target.
local ANGLE_SLACK = 1
local POWER_SLACK = 1

export type Aim = { angle: number, power: number }

local AimCoach = {}

local listening = false
local answeredKey: string? = nil
local answeredAim: Aim? = nil
local askedKey: string? = nil
local askedAt = 0

local function opponent(): ArenaContext.TankView?
	local mine = ArenaContext.MyTank()
	for _, tank in ArenaContext.tankOrder do
		if tank ~= mine and tank.alive then
			return tank
		end
	end
	return nil
end

local function listen()
	if listening then
		return
	end
	listening = true
	AimHint.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.key ~= askedKey then
			return
		end
		answeredKey = askedKey
		answeredAim = if type(data.angle) == "number" and type(data.power) == "number"
			then { angle = data.angle, power = data.power }
			else nil
	end)
end

local function keyFor(weaponId: string): string?
	local mine, enemy, turn = ArenaContext.MyTank(), opponent(), ArenaContext.turn
	if not mine or not enemy or not turn then
		return nil
	end
	return `{math.floor(mine.x * 2)}|{math.floor(enemy.x * 2)}|{turn.wind}|{weaponId}|{ArenaContext.shotId}`
end

-- An aim that hits the opponent with `weaponId` this turn, or nil when none does (a hill in the way) or the answer
-- is still on its way (see Known).
function AimCoach.Solve(weaponId: string): Aim?
	listen()
	local mine = ArenaContext.MyTank()
	local key = keyFor(weaponId)
	if not mine or not key then
		return nil
	end
	if key == answeredKey then
		return answeredAim
	end
	local driving = ArenaContext.held.move ~= 0 and not ArenaContext.moveLock
	local rolling = driving or math.abs(mine.displayX - mine.x) > SETTLE_STUDS
	if rolling and answeredKey ~= nil then
		return answeredAim
	end
	if key ~= askedKey or os.clock() - askedAt >= ASK_AGAIN_SECONDS then
		askedKey, askedAt = key, os.clock()
		AimHint:Fire({ weaponId = weaponId, key = key })
	end
	return nil
end

-- Whether the server has answered for the current aim at least once, so a nil Solve means "no aim hits".
function AimCoach.Known(weaponId: string): boolean
	local key = keyFor(weaponId)
	return key ~= nil and key == answeredKey
end

-- True when the player's current aim matches the hinted one for the weapon they hold.
function AimCoach.OnTarget(): boolean
	local aim = AimCoach.Solve(ArenaContext.weaponId)
	if not aim then
		return false
	end
	return math.abs(ArenaContext.angle - aim.angle) <= ANGLE_SLACK
		and math.abs(ArenaContext.power - aim.power) <= POWER_SLACK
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
	answeredKey, answeredAim, askedKey = nil, nil, nil
end

return AimCoach
