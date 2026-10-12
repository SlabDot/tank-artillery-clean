--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WeaponConfig = require(ReplicatedStorage.Shared.Config.Weapons.WeaponConfig)
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxBlasts = require(script.Parent.Parent:WaitForChild("FxBlasts"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxKitArt = require(script.Parent.Parent:WaitForChild("FxKitArt"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local CHAIN_SECONDS = WeaponConfig.Visuals.ChainSeconds
local CYAN = Color3.fromRGB(110, 235, 255)
local BLUE = Color3.fromRGB(70, 140, 255)
local WHITE = Color3.new(1, 1, 1)
local FIZZLE_SMOKE = Color3.fromRGB(120, 120, 130)
local ARC_WIDTH = 1.2
local FLICKERS = 4
local SPARK_SIZE = 4
local HULL_LIFT = 1.5
local CRACKLE_DELAY = 0.12

local Kit: FxKitTypes.Kit = {}

function Kit.Quiet(): boolean
	return true
end

-- Missing a tank, the bug just sputters out where it lands.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if FxKitArt.EndedOnTank(info.samples) then
		return nil
	end
	return {
		Finish = function(position: Vector3)
			FxDraw.Spray(position, 6, { CYAN, WHITE }, 8, true, 0.4)
			FxKitArt.Puff(position, 4, FIZZLE_SMOKE, 0.5)
			FxSound.Cue(info.weaponId, "Fizzle", position)
		end,
	}
end

local function spark(position: Vector3)
	local flash = FxBlasts.GlowBall(position, SPARK_SIZE * 0.4, CYAN, 0.35)
	if flash then
		FxArena.Tween(flash, 0.25, { Size = Vector3.one * SPARK_SIZE, Transparency = 1 })
	end
	local rng = FxArena.rng
	for _ = 1, 3 do
		local theta = rng:NextNumber(0, math.pi * 2)
		local tip = position + Vector3.new(math.cos(theta), math.sin(theta), 0) * SPARK_SIZE
		FxDraw.Bolt(position, tip, BLUE, 0.25, 0.3)
	end
	FxDraw.Spray(position, 8, { CYAN, WHITE, BLUE }, 22, true, 0.5)
end

-- One thick arc, redrawn with fresh jitter a few times so it flickers.
local function arc(weaponId: any, from: Vector3, to: Vector3)
	FxSound.Cue(weaponId, "Chain", to)
	local each = CHAIN_SECONDS / FLICKERS
	for index = 0, FLICKERS - 1 do
		FxDraw.Later(index * each, function()
			FxDraw.Bolt(from, to, CYAN, each * 1.3, ARC_WIDTH)
		end)
	end
	FxDraw.Later(CHAIN_SECONDS * 0.5, function()
		spark(to)
		FxSound.Cue(weaponId, "Crackle", to)
	end)
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	if type(fx) ~= "table" then
		return
	end
	local hit = fx.zap
	if type(hit) == "table" then
		local x, y = FxDraw.Number(hit[1]), FxDraw.Number(hit[2])
		if x and y then
			local position = FxDraw.At(x, y)
			spark(position)
			FxDraw.Later(CRACKLE_DELAY, function()
				FxSound.Cue(data.weaponId, "Crackle", position)
			end)
		end
	end
	local chain = fx.chain
	if type(chain) == "table" then
		local x1, y1 = FxDraw.Number(chain[1]), FxDraw.Number(chain[2])
		local x2, y2 = FxDraw.Number(chain[3]), FxDraw.Number(chain[4])
		if x1 and y1 and x2 and y2 then
			arc(data.weaponId, FxDraw.At(x1, y1 + HULL_LIFT), FxDraw.At(x2, y2 + HULL_LIFT))
		end
	end
end

return Kit
