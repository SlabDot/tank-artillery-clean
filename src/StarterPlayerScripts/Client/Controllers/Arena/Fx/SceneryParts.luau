--!strict
local ArenaScale = require("./ArenaScale")

-- Sizes and frames are given full size (ArenaScale) and drawn shrunk.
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
	part.Size = ArenaScale.Vector(size)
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
	part.CFrame = ArenaScale.OutFrame(cframe)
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
	part.CFrame = CFrame.new(ArenaScale.Out(position))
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
	part.CFrame = ArenaScale.OutFrame(cframe)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	part.Parent = parent
	return part
end

function SceneryParts.Wedge(name: string, size: Vector3, color: Color3, cframe: CFrame, parent: Instance): WedgePart
	local wedge = Instance.new("WedgePart")
	settle(wedge, name, size, color, nil)
	wedge.CFrame = ArenaScale.OutFrame(cframe)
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

-- Unlit flat art over the camera-facing side, so its colours match the uploaded image.
function SceneryParts.Art(part: BasePart, image: string)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Art"
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(1024, math.max(1, math.round(1024 * part.Size.Y / part.Size.X)))
	gui.LightInfluence = 0
	-- Draws over a gradient SurfaceGui already on the same face (the sky sheet).
	gui.ZOffset = 1

	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Size = UDim2.fromScale(1, 1)
	label.Image = image
	label.Parent = gui
	gui.Parent = part
end

function SceneryParts.Image(name: string, size: Vector2, image: string, cframe: CFrame, parent: Instance): Part
	local part = SceneryParts.Part(name, Vector3.new(size.X, size.Y, 0.2), WHITE, cframe, parent, { transparency = 1 })
	SceneryParts.Art(part, image)
	return part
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
