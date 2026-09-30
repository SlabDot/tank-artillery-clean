--!strict
-- Client-only immediate-mode debug drawing: call Begin, draw everything for this frame, call End.
-- Instances are pooled and reused, so redrawing every frame is cheap. Everything draws on top
-- of the world, so it stays readable through walls.
local Workspace = game:GetService("Workspace")

local LINE_THICKNESS = 0.12
local POINT_RADIUS = 0.35
local TRANSPARENCY = 0.2
local LABEL_SIZE = UDim2.fromOffset(240, 18)
local LABEL_MAX_DISTANCE = 300
local LABEL_FONT = Enum.Font.Code
local DEGREES_PER_SEGMENT = 7.5
local DEFAULT_COLOR = Color3.new(1, 1, 1)

type Label = {
	gui: BillboardGui,
	text: TextLabel,
	attachment: Attachment,
}

type State = {
	name: string,
	folder: Folder?,
	lines: { BoxHandleAdornment },
	points: { SphereHandleAdornment },
	labels: { Label },
	usedLines: number,
	usedPoints: number,
	usedLabels: number,
}

local DebugDraw = {}
DebugDraw.__index = DebugDraw

export type DebugDraw = typeof(setmetatable({} :: State, DebugDraw))

local function flat(vector: Vector3): Vector3?
	local horizontal = Vector3.new(vector.X, 0, vector.Z)
	if horizontal.Magnitude < 1e-3 then
		return nil
	end
	return horizontal.Unit
end

local function rotateYaw(direction: Vector3, radians: number): Vector3
	return CFrame.fromAxisAngle(Vector3.yAxis, radians):VectorToWorldSpace(direction)
end

function DebugDraw.new(name: string): DebugDraw
	return setmetatable({
		name = name,
		folder = nil,
		lines = {},
		points = {},
		labels = {},
		usedLines = 0,
		usedPoints = 0,
		usedLabels = 0,
	} :: State, DebugDraw)
end

function DebugDraw._drop(self: DebugDraw)
	for _, label in self.labels do
		label.attachment:Destroy()
		label.gui:Destroy()
	end
	table.clear(self.lines)
	table.clear(self.points)
	table.clear(self.labels)
	self.usedLines, self.usedPoints, self.usedLabels = 0, 0, 0
end

-- The camera can be replaced (and its children with it), so the container is re-checked.
function DebugDraw._container(self: DebugDraw): Folder
	local folder = self.folder
	if folder and folder.Parent then
		return folder
	end
	self:_drop()
	local created = Instance.new("Folder")
	created.Name = self.name
	created.Parent = Workspace.CurrentCamera
	self.folder = created
	return created
end

function DebugDraw._styleAdornment(adornment: HandleAdornment, color: Color3)
	adornment.Adornee = Workspace.Terrain
	adornment.AlwaysOnTop = true
	adornment.ZIndex = 5
	adornment.Transparency = TRANSPARENCY
	adornment.Color3 = color
	adornment.Visible = true
end

function DebugDraw.Begin(self: DebugDraw)
	self:_container()
	self.usedLines, self.usedPoints, self.usedLabels = 0, 0, 0
end

function DebugDraw.Line(self: DebugDraw, from: Vector3, to: Vector3, color: Color3?, thickness: number?)
	local length = (to - from).Magnitude
	if length < 1e-3 then
		return
	end
	self.usedLines += 1
	local line = self.lines[self.usedLines]
	if not line then
		local created = Instance.new("BoxHandleAdornment")
		created.Parent = self:_container()
		self.lines[self.usedLines] = created
		line = created
	end
	DebugDraw._styleAdornment(line, color or DEFAULT_COLOR)
	local width = thickness or LINE_THICKNESS
	line.Size = Vector3.new(width, width, length)
	line.CFrame = CFrame.lookAt((from + to) * 0.5, to)
end

function DebugDraw.Point(self: DebugDraw, position: Vector3, color: Color3?, radius: number?)
	self.usedPoints += 1
	local point = self.points[self.usedPoints]
	if not point then
		local created = Instance.new("SphereHandleAdornment")
		created.Parent = self:_container()
		self.points[self.usedPoints] = created
		point = created
	end
	DebugDraw._styleAdornment(point, color or DEFAULT_COLOR)
	point.Radius = radius or POINT_RADIUS
	point.CFrame = CFrame.new(position)
end

function DebugDraw.Label(self: DebugDraw, position: Vector3, text: string, color: Color3?)
	self.usedLabels += 1
	local label = self.labels[self.usedLabels]
	if not label then
		local attachment = Instance.new("Attachment")
		attachment.Name = self.name
		attachment.Parent = Workspace.Terrain

		local gui = Instance.new("BillboardGui")
		gui.Size = LABEL_SIZE
		gui.AlwaysOnTop = true
		gui.LightInfluence = 0
		gui.MaxDistance = LABEL_MAX_DISTANCE
		gui.ResetOnSpawn = false
		gui.Adornee = attachment

		local textLabel = Instance.new("TextLabel")
		textLabel.Size = UDim2.fromScale(1, 1)
		textLabel.BackgroundTransparency = 1
		textLabel.Font = LABEL_FONT
		textLabel.TextSize = 13
		textLabel.TextStrokeTransparency = 0.2
		textLabel.Parent = gui
		gui.Parent = self:_container()

		label = { gui = gui, text = textLabel, attachment = attachment }
		self.labels[self.usedLabels] = label
	end
	label.attachment.WorldPosition = position
	label.text.Text = text
	label.text.TextColor3 = color or DEFAULT_COLOR
	label.gui.Enabled = true
end

function DebugDraw.Arc(
	self: DebugDraw,
	center: Vector3,
	forward: Vector3,
	radius: number,
	halfAngleDegrees: number,
	color: Color3?
)
	local direction = flat(forward)
	if not direction or radius <= 0 then
		return
	end
	local halfAngle = math.rad(math.clamp(halfAngleDegrees, 0, 180))
	local segments = math.max(2, math.ceil(math.deg(halfAngle * 2) / DEGREES_PER_SEGMENT))
	local previous = center + rotateYaw(direction, -halfAngle) * radius
	for index = 1, segments do
		local angle = -halfAngle + (halfAngle * 2) * (index / segments)
		local nextPoint = center + rotateYaw(direction, angle) * radius
		self:Line(previous, nextPoint, color)
		previous = nextPoint
	end
end

function DebugDraw.Ring(self: DebugDraw, center: Vector3, radius: number, color: Color3?)
	self:Arc(center, Vector3.zAxis, radius, 180, color)
end

function DebugDraw.Cone(
	self: DebugDraw,
	origin: Vector3,
	forward: Vector3,
	range: number,
	halfAngleDegrees: number,
	color: Color3?
)
	local direction = flat(forward)
	if not direction then
		return
	end
	self:Arc(origin, direction, range, halfAngleDegrees, color)
	if halfAngleDegrees < 180 then
		local halfAngle = math.rad(halfAngleDegrees)
		self:Line(origin, origin + rotateYaw(direction, -halfAngle) * range, color)
		self:Line(origin, origin + rotateYaw(direction, halfAngle) * range, color)
	end
	self:Line(origin, origin + direction * range, color, LINE_THICKNESS * 0.5)
end

function DebugDraw.Path(self: DebugDraw, points: { Vector3 }, color: Color3?, current: number?)
	for index, point in points do
		local isCurrent = index == current
		self:Point(point, color, if isCurrent then POINT_RADIUS * 1.8 else POINT_RADIUS * 0.7)
		local nextPoint = points[index + 1]
		if nextPoint then
			self:Line(point, nextPoint, color)
		end
	end
end

function DebugDraw.End(self: DebugDraw)
	for index = self.usedLines + 1, #self.lines do
		self.lines[index].Visible = false
	end
	for index = self.usedPoints + 1, #self.points do
		self.points[index].Visible = false
	end
	for index = self.usedLabels + 1, #self.labels do
		self.labels[index].gui.Enabled = false
	end
end

function DebugDraw.Clear(self: DebugDraw)
	self:Begin()
	self:End()
end

function DebugDraw.Destroy(self: DebugDraw)
	self:_drop()
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
end

return DebugDraw
