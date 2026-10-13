--!strict
local WeaponRangeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponRangeConfig")

local PAD = WeaponRangeConfig.Showcase.Pad
-- A cylinder's axis is its X; this stands it up so it lies flat as a disc.
local FLAT = CFrame.Angles(0, 0, math.pi / 2)

export type Pad = {
	folder: Folder,
	base: Part,
	top: Part,
	glow: Part,
	bolts: { Part },
	rise: number,
}

local GaragePad = {}

local function newPart(
	name: string,
	shape: Enum.PartType,
	color: Color3,
	material: Enum.Material,
	parent: Instance
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Color = color
	part.Material = material
	part.Transparency = 1
	part.Parent = parent
	return part
end

function GaragePad.Build(parent: Instance): Pad
	local folder = Instance.new("Folder")
	folder.Name = "GaragePad"
	local cylinder = Enum.PartType.Cylinder
	local pad: Pad = {
		folder = folder,
		base = newPart("Base", cylinder, PAD.RimColor, Enum.Material.Metal, folder),
		top = newPart("Top", cylinder, PAD.TopColor, Enum.Material.DiamondPlate, folder),
		glow = newPart("Glow", cylinder, PAD.GlowColor, Enum.Material.Neon, folder),
		bolts = {},
		rise = 0,
	}
	for index = 1, PAD.Bolts do
		pad.bolts[index] = newPart("Bolt", Enum.PartType.Ball, PAD.BoltColor, Enum.Material.Metal, folder)
	end
	folder.Parent = parent
	return pad
end

-- How far up the tank sits at `driveX` studs from the pad's middle: on the pad's top while over it, down on the
-- ground once it has driven off.
function GaragePad.LiftAt(pad: Pad, driveX: number): number
	local over = math.clamp((PAD.Radius - math.abs(driveX)) / PAD.EdgeStuds, 0, 1)
	return PAD.Lift * pad.rise * over
end

-- `center` is the ground under the tank's spot, turned by the tank's yaw; the pad rises out of the ground while
-- `shown` and sinks back into it otherwise.
function GaragePad.Step(pad: Pad, center: CFrame, shown: boolean, dt: number)
	local goal = if shown then 1 else 0
	pad.rise += (goal - pad.rise) * (1 - math.exp(-PAD.RiseSpeed * dt))
	local hidden = pad.rise < 0.01
	local sink = (1 - pad.rise) * (PAD.Lift + PAD.Thickness)
	local top = center * CFrame.new(0, PAD.Lift - sink, 0)
	local diameter = PAD.Radius * 2
	pad.base.Size = Vector3.new(PAD.Thickness, diameter, diameter)
	pad.base.CFrame = top * CFrame.new(0, -PAD.Thickness / 2, 0) * FLAT
	local inner = diameter - PAD.RimWidth * 2
	pad.top.Size = Vector3.new(PAD.TopThickness, inner, inner)
	pad.top.CFrame = top * CFrame.new(0, -PAD.TopThickness / 2 + 0.01, 0) * FLAT
	local glowSize = diameter + PAD.GlowWidth * 2
	pad.glow.Size = Vector3.new(PAD.GlowThickness, glowSize, glowSize)
	pad.glow.CFrame = top * CFrame.new(0, -PAD.Thickness + PAD.GlowThickness / 2, 0) * FLAT
	local boltRing = PAD.Radius - PAD.RimWidth / 2
	for index, bolt in pad.bolts do
		local angle = (index - 1) / #pad.bolts * math.pi * 2
		bolt.Size = Vector3.one * PAD.BoltSize
		bolt.CFrame = top * CFrame.new(math.cos(angle) * boltRing, 0, math.sin(angle) * boltRing)
	end
	pad.base.Transparency = if hidden then 1 else 0
	pad.top.Transparency = if hidden then 1 else 0
	pad.glow.Transparency = if hidden then 1 else PAD.GlowTransparency
	for _, bolt in pad.bolts do
		bolt.Transparency = if hidden then 1 else 0
	end
end

return GaragePad
