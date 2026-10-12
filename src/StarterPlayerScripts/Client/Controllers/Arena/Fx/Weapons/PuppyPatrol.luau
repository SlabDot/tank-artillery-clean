--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local SceneryParts = require(script.Parent.Parent:WaitForChild("SceneryParts"))
local FxKitArt = require(script.Parent.Parent:WaitForChild("FxKitArt"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local ORANGE = Color3.fromRGB(255, 146, 56)
local CREAM = Color3.fromRGB(255, 232, 196)
local NOSE_BLUE = Color3.fromRGB(90, 190, 255)
local PUFF_EVERY = 0.16
local NOSE_SIZE = 0.9
local NOSE_AHEAD = 1.6
local EAR_SIZE = Vector3.new(0.5, 1.1, 0.4)
local EAR_UP = 1.4
local EAR_SPREAD = 0.7
local SNIFF_GAP = 0.12
local SNIFF_RISE = 1.15

local Kit: FxKitTypes.Kit = {}

type Perk = { nose: Part, ears: { Part } }

local function perkUp(position: Vector3): Perk?
	local folder = FxDraw.Folder()
	if not folder then
		return nil
	end
	local nose = SceneryParts.Ball("Nose", NOSE_SIZE, NOSE_BLUE, position, folder, { material = Enum.Material.Neon })
	if not FxArena.quality.low then
		local light = Instance.new("PointLight")
		light.Color = NOSE_BLUE
		light.Range = 10
		light.Brightness = 3
		light.Parent = nose
	end
	local ears = {}
	for _ = 1, 2 do
		table.insert(ears, SceneryParts.Part("Ear", EAR_SIZE, ORANGE, CFrame.new(position), folder))
	end
	FxDraw.Ring(position.X - FxArena.origin.X, position.Y - FxArena.origin.Y, 1, 6, 0.4, NOSE_BLUE)
	return { nose = nose, ears = ears }
end

local function follow(perk: Perk, position: Vector3, heading: Vector3)
	perk.nose.CFrame = CFrame.new(position + heading * NOSE_AHEAD + Vector3.new(0, 0, FxDraw.FrontZ))
	for index, ear in perk.ears do
		local side = if index == 1 then -1 else 1
		local spot = position + Vector3.new(side * EAR_SPREAD, EAR_UP, FxDraw.FrontZ * 0.5)
		ear.CFrame = CFrame.new(spot) * CFrame.Angles(0, 0, -side * 0.25)
	end
end

function Kit.Look(): FxKitTypes.Look?
	return { spin = 0 }
end

-- The server sends the sample where the puppy sniffs an enemy as its variant: from there it perks up and turns.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	local turnAt = info.variant
	local perk: Perk? = nil
	local last: Vector3? = nil
	local puffs = FxKitArt.Every(PUFF_EVERY, function(position: Vector3)
		FxKitArt.Paw(position + Vector3.new(0, 0, -1), CREAM, 0.5, 0.5, false)
	end)
	return FxKitArt.Combine(puffs, {
		Step = function(elapsed: number, position: Vector3)
			local previous = last or position
			last = position
			local heading = if (position - previous).Magnitude > 1e-3 then (position - previous).Unit else Vector3.zero
			if turnAt and not perk and FxKitArt.SampleAt(elapsed) >= turnAt then
				perk = perkUp(position)
				FxSound.Cue(info.weaponId, "Sniff", position)
				FxDraw.Later(SNIFF_GAP, function()
					FxSound.Cue(info.weaponId, "Sniff", position, SNIFF_RISE)
				end)
			end
			if perk then
				follow(perk, position, heading)
			end
		end,
		Finish = function()
			if perk then
				perk.nose:Destroy()
				for _, ear in perk.ears do
					ear:Destroy()
				end
			end
		end,
	})
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	FxKitArt.Paw(FxDraw.At(x, y + radius * 0.3), ORANGE, radius * 0.45, 0.8, true)
end

return Kit
