--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxKitArt = require(script.Parent.Parent:WaitForChild("FxKitArt"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local GRAPHITE = Color3.fromRGB(62, 62, 70)
local WHITE = Color3.new(1, 1, 1)
local SHAVINGS = { Color3.fromRGB(255, 214, 60), Color3.fromRGB(236, 190, 120), Color3.fromRGB(255, 150, 170) }
local FLASH_SECONDS = 0.25
local DOT_SECONDS = 2.5
local THIN = 0.3

local Kit: FxKitTypes.Kit = {}

function Kit.Look(): FxKitTypes.Look?
	return { trail = false }
end

function Kit.Ride(): FxKitTypes.Rider?
	return FxKitArt.Streak({ color = GRAPHITE, width = 0.25, lifetime = 0.5 })
end

function Kit.Quiet(): boolean
	return true
end

local function cross(center: Vector3, length: number)
	for _, turn in { 0, math.pi / 2 } do
		local size = Vector3.new(length, length * 0.16, THIN)
		local bar = FxDraw.Neon("Cross", size * 0.4, WHITE, CFrame.new(center) * CFrame.Angles(0, 0, turn), FLASH_SECONDS)
		if bar then
			FxArena.Tween(bar, FLASH_SECONDS, { Size = size, Transparency = 1 })
		end
	end
end

-- No fireball: a white cross flash, a graphite dot left on the spot and a few shavings.
function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	cross(center, radius * 1.6)
	FxSound.Cue(data.weaponId, "Ding", center)
	FxSound.Cue(data.weaponId, "Scratch", center)
	local dotSize = Vector3.new(radius * 0.3, radius * 0.3, THIN)
	local dot = FxKitArt.Piece("Graphite", dotSize, GRAPHITE, CFrame.new(center), DOT_SECONDS)
	if dot then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = dot
		FxArena.Tween(dot, 0.6, { Transparency = 1 }, nil, nil, DOT_SECONDS - 0.6)
	end
	FxDraw.Spray(center, 9, SHAVINGS, radius * 3, false, 1.1)
end

return Kit
