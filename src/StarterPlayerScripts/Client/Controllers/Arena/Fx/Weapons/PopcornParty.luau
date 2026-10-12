--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxKitArt = require(script.Parent.Parent:WaitForChild("FxKitArt"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local POPCORN = { Color3.fromRGB(255, 252, 240), Color3.fromRGB(255, 246, 220), Color3.fromRGB(255, 255, 250) }
local HULLS = { Color3.fromRGB(240, 190, 70), Color3.fromRGB(214, 150, 50) }
local GOLD = Color3.fromRGB(255, 205, 80)
local PUFFS = 6
local PUFF_SECONDS = 0.8
local POP_PITCH_STEP = 0.06

local Kit: FxKitTypes.Kit = {}

function Kit.Look(): FxKitTypes.Look?
	return { tint = GOLD }
end

-- The shot's own fire sound covers the first kernel; each later one gets its own little launch.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if type(info.variant) ~= "number" or info.variant <= 1 then
		return nil
	end
	local launched = false
	return {
		Step = function(_elapsed: number, position: Vector3)
			if not launched then
				launched = true
				FxSound.Cue(info.weaponId, "Launch", position)
			end
		end,
	}
end

-- An oversized popped kernel: a lumpy cluster of white puffs bigger than the hole it chips.
function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local rng = FxArena.rng
	local center = FxDraw.At(x, y + radius * 0.5)
	local index = if type(data.index) == "number" then data.index else 1
	FxSound.Cue(data.weaponId, "Pop", center, 1 + (index - 1) * POP_PITCH_STEP)
	for _ = 1, FxArena.Count(PUFFS) do
		local offset = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.6, 1), 0) * radius * 0.6
		local full = Vector3.new(1, rng:NextNumber(0.8, 1.1), 1) * radius * rng:NextNumber(0.8, 1.1)
		local puff = FxKitArt.Piece("Popcorn", full * 0.15, FxArena.Pick(POPCORN), CFrame.new(center + offset), PUFF_SECONDS)
		if puff then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = puff
			FxArena.Tween(puff, PUFF_SECONDS * 0.25, { Size = full }, Enum.EasingStyle.Back)
			FxArena.Tween(puff, PUFF_SECONDS * 0.5, { Transparency = 1, Size = full * 0.7 }, nil, nil, PUFF_SECONDS * 0.5)
		end
	end
	FxDraw.Spray(center, 6, HULLS, radius * 2.5, false, 1)
end

return Kit
