--!strict
local SceneryParts = {}

export type Look = {
	material: Enum.Material?,
	transparency: number?,
	shape: Enum.PartType?,
}

local WHITE = Color3.new(1, 1, 1)

local function settle(part: BasePart, name: string, size: Vector3, color: Color3, look: Look?)
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = if look and look.material then look.material else Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Transparency = if look and look.transparency then look.transparency else 0
	part.Size = size
	part.Color = color
end

function SceneryParts.Part(
	name: string,
	size: Vector3,
	color: Color3,
	cframe: CFrame,
	parent: Instance,
	look: Look?
): Part
	local part = Instance.new("Part")
	if look and look.shape then
		part.Shape = look.shape
	end
	settle(part, name, size, color, look)
	part.CFrame = cframe
	part.Parent = parent
	return part
end

function SceneryParts.Ball(
	name: string,
	diameter: number,
	color: Color3,
	position: Vector3,
	parent: Instance,
	look: Look?
): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	settle(part, name, Vector3.one * diameter, color, look)
	part.CFrame = CFrame.new(position)
	part.Parent = parent
	return part
end

-- Ball parts are forced round; a sphere mesh keeps the requested proportions for puffy clouds and canopies.
function SceneryParts.Blob(
	name: string,
	size: Vector3,
	color: Color3,
	cframe: CFrame,
	parent: Instance,
	look: Look?
): Part
	local part = Instance.new("Part")
	settle(part, name, size, color, look)
	part.CFrame = cframe
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	part.Parent = parent
	return part
end

function SceneryParts.Wedge(name: string, size: Vector3, color: Color3, cframe: CFrame, parent: Instance): WedgePart
	local wedge = Instance.new("WedgePart")
	settle(wedge, name, size, color, nil)
	wedge.CFrame = cframe
	wedge.Parent = parent
	return wedge
end

function SceneryParts.Folder(name: string, parent: Instance): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

function SceneryParts.Model(name: string, parent: Instance): Model
	local model = Instance.new("Model")
	model.Name = name
	model.Parent = parent
	return model
end

function SceneryParts.Gradient(part: BasePart, face: Enum.NormalId, keys: { ColorSequenceKeypoint })
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Gradient"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(64, 256)
	gui.LightInfluence = 0

	local frame = Instance.new("Frame")
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = WHITE
	frame.Size = UDim2.fromScale(1, 1)
	frame.Parent = gui

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(keys)
	gradient.Parent = frame
	gui.Parent = part
end

function SceneryParts.Jitter(color: Color3, rng: Random, amount: number): Color3
	local shift = rng:NextNumber(-amount, amount)
	return Color3.new(
		math.clamp(color.R + shift, 0, 1),
		math.clamp(color.G + shift, 0, 1),
		math.clamp(color.B + shift, 0, 1)
	)
end

return SceneryParts
