--!strict
local AlwaysDrawn = require("./AlwaysDrawn")

local SceneryParts = {}

export type Look = {
	material: Enum.Material?,
	transparency: number?,
	shape: Enum.PartType?,
}
-- Copies of an image laid in a ring `pixels` away (on its 1024-wide canvas): a box blur.
export type Soften = { pixels: number, taps: number }

local WHITE = Color3.new(1, 1, 1)
local TAU = math.pi * 2
local CANVAS_WIDTH = 1024
-- A mesh part only blends its texture's alpha when it is not fully opaque.
local ART_TRANSPARENCY = 0.02
-- The blur's copies stack this far apart toward the camera, each over the one before.
local SOFTEN_STEP = 0.002
local UV_CORNERS = { Vector2.new(0, 1), Vector2.new(1, 1), Vector2.new(1, 0), Vector2.new(0, 0) }
local UV_INSET = 0.004
local QUAD_TRIANGLES = { { 1, 2, 3 }, { 1, 3, 4 } }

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

-- Copy k is drawn at 1 / (k + 1) opacity over the ones before, which leaves every sample with the same weight.
local function softenSurface(part: BasePart, soften: Soften)
	local gui = part:FindFirstChild("Art")
	local label = gui and gui:FindFirstChildOfClass("ImageLabel")
	if not label or soften.pixels <= 0 then
		return
	end
	for tap = 1, soften.taps do
		local turn = TAU * tap / soften.taps
		local copy = label:Clone()
		copy.Position = UDim2.fromOffset(math.cos(turn) * soften.pixels, math.sin(turn) * soften.pixels)
		copy.ImageTransparency = tap / (tap + 1)
		copy.ZIndex = label.ZIndex + tap
		copy.Parent = gui
	end
end

-- One flat quad of `size` in `m`, at `offset` and `z`, every corner `color`; textured when `uvs` are given.
local function addQuad(m: EditableMesh, size: Vector2, offset: Vector2, z: number, color: number, uvs: { number }?)
	local half = size / 2
	local normal = m:AddNormal(Vector3.new(0, 0, 1))
	local corners = {
		m:AddVertex(Vector3.new(offset.X - half.X, offset.Y - half.Y, z)),
		m:AddVertex(Vector3.new(offset.X + half.X, offset.Y - half.Y, z)),
		m:AddVertex(Vector3.new(offset.X + half.X, offset.Y + half.Y, z)),
		m:AddVertex(Vector3.new(offset.X - half.X, offset.Y + half.Y, z)),
	}
	for _, triangle in QUAD_TRIANGLES do
		local a, b, c = triangle[1], triangle[2], triangle[3]
		local face = m:AddTriangle(corners[a], corners[b], corners[c])
		m:SetFaceNormals(face, { normal, normal, normal })
		m:SetFaceColors(face, { color, color, color })
		if uvs then
			m:SetFaceUVs(face, { uvs[a], uvs[b], uvs[c] })
		end
	end
end

-- The quads in `build` as a part that low graphics levels never stop drawing (AlwaysDrawn), or nil when the engine
-- refuses an editable mesh. Yields.
local function meshSheet(name: string, cframe: CFrame, slack: Vector3?, build: (EditableMesh) -> ()): MeshPart?
	local m = AlwaysDrawn.Mesh()
	if not m then
		return nil
	end
	build(m)
	AlwaysDrawn.Reach(m, cframe, slack)
	local part, mesh = AlwaysDrawn.Part(m, name)
	if not part then
		mesh:Destroy()
	end
	return part
end

-- A flat picture of `size` studs facing the camera, centred on `cframe`. Drawn as a mesh so it shows at every
-- graphics level; a SurfaceGui (unlit, but cut at low levels) when the engine refuses one. `slack`: how far the part
-- may later move from `cframe` (AlwaysDrawn.Reach). Yields.
function SceneryParts.Image(
	name: string,
	size: Vector2,
	image: string,
	cframe: CFrame,
	parent: Instance,
	soften: Soften?,
	slack: Vector3?
): BasePart
	local part = meshSheet(name, cframe, slack, function(m)
		local uvs = {}
		for index, corner in UV_CORNERS do
			-- Just inside the art's edge: textures wrap, so a UV of exactly 0 or 1 bleeds the far edge in as a line.
			uvs[index] = m:AddUV(corner:Lerp(Vector2.new(0.5, 0.5), UV_INSET))
		end
		addQuad(m, size, Vector2.zero, 0, m:AddColor(WHITE, 1), uvs)
		if soften and soften.pixels > 0 then
			local radius = soften.pixels * size.X / CANVAS_WIDTH
			for tap = 1, soften.taps do
				local turn = TAU * tap / soften.taps
				local offset = Vector2.new(math.cos(turn), -math.sin(turn)) * radius
				addQuad(m, size, offset, tap * SOFTEN_STEP, m:AddColor(WHITE, 1 / (tap + 1)), uvs)
			end
		end
	end)
	if part then
		part.TextureContent = Content.fromUri(image)
		part.Transparency = ART_TRANSPARENCY
		part.CFrame = cframe
		part.Parent = parent
		return part
	end
	local surface = SceneryParts.Part(name, Vector3.new(size.X, size.Y, 0.2), WHITE, cframe, parent, { transparency = 1 })
	SceneryParts.Art(surface, image)
	if soften then
		softenSurface(surface, soften)
	end
	return surface
end

-- A flat sheet of one colour, see-through by `transparency`, drawn like Image.
function SceneryParts.Sheet(
	name: string,
	size: Vector2,
	color: Color3,
	transparency: number,
	cframe: CFrame,
	parent: Instance
): BasePart
	local part = meshSheet(name, cframe, nil, function(m)
		addQuad(m, size, Vector2.zero, 0, m:AddColor(WHITE, 1))
	end)
	if part then
		part.Color = color
		part.Transparency = transparency
		part.CFrame = cframe
		part.Parent = parent
		return part
	end
	local surface = SceneryParts.Part(name, Vector3.new(size.X, size.Y, 0.2), WHITE, cframe, parent, { transparency = 1 })
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.LightInfluence = 0
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(64, 64)
	local veil = Instance.new("Frame")
	veil.BorderSizePixel = 0
	veil.Size = UDim2.fromScale(1, 1)
	veil.BackgroundColor3 = color
	veil.BackgroundTransparency = transparency
	veil.Parent = gui
	gui.Parent = surface
	return surface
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
