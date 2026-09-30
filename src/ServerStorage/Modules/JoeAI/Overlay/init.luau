--!strict
--!optimize 2

-- // Imports

local EventLog = require(script.EventLog)

-- // Types

-- "joe" follows Joe's live position on the client, so rings and cones around him do not
-- trail behind by one overlay tick.
export type Anchor = Vector3 | "joe"

export type Frame = {
	Text: (self: Frame, text: string, color: Color3?) -> (),
	Ring: (self: Frame, center: Anchor, radius: number, color: Color3?, label: string?) -> (),
	Cone: (self: Frame, origin: Anchor, range: number, halfAngleDegrees: number, forward: Vector3?, color: Color3?) -> (),
	Line: (self: Frame, from: Anchor, to: Anchor, color: Color3?) -> (),
	Path: (self: Frame, points: {Vector3}, color: Color3?, current: number?) -> (),
	Point: (self: Frame, position: Vector3, color: Color3?, label: string?) -> (),
	Tag: (self: Frame, player: Player, text: string, color: Color3?, fill: number?) -> (),
}

export type Draw = (controller: any, frame: Frame) -> ()

export type LayerOptions = {
	color: Color3?,
	order: number?,
}

type Layer = {
	name: string,
	color: Color3,
	order: number,
	draw: Draw,
}

-- // Constants

-- Packet.Any writes string lengths as one byte, so anything longer corrupts the whole frame.
local MAX_TEXT_BYTES = 200
local DEFAULT_COLOR = Color3.fromRGB(230, 230, 230)
local ERROR_COLOR = Color3.fromRGB(255, 90, 90)

-- // Variables

local layers: {Layer} = {}
local reported: {[string]: boolean} = {}

-- // Local Methods

local function clampText(text: string): string
	if #text <= MAX_TEXT_BYTES then
		return text
	end
	local cut = 0
	local ok = pcall(function()
		for position in utf8.codes(text) do
			if position > MAX_TEXT_BYTES - 3 then
				break
			end
			cut = position - 1
		end
	end)
	return string.sub(text, 1, if ok then cut else MAX_TEXT_BYTES - 3) .. "..."
end

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function isFiniteVector(value: any): boolean
	return typeof(value) == "Vector3" and isFiniteNumber(value.X) and isFiniteNumber(value.Y) and isFiniteNumber(value.Z)
end

local function isAnchor(value: any): boolean
	return value == "joe" or isFiniteVector(value)
end

local Frame = {}
Frame.__index = Frame

local function newFrame(): any
	return setmetatable({items = {}, layer = 0, color = DEFAULT_COLOR}, Frame)
end

function Frame.Add(self: any, item: {[string]: any})
	item.layer = self.layer
	item.color = item.color or self.color
	table.insert(self.items, item)
end

function Frame.Text(self: any, text: string, color: Color3?)
	self:Add({kind = "text", text = clampText(tostring(text)), color = color})
end

function Frame.Ring(self: any, center: Anchor, radius: number, color: Color3?, label: string?)
	if not isAnchor(center) or not isFiniteNumber(radius) or radius <= 0 then
		return
	end
	self:Add({kind = "ring", center = center, radius = radius, color = color, label = label and clampText(label)})
end

function Frame.Cone(self: any, origin: Anchor, range: number, halfAngleDegrees: number, forward: Vector3?, color: Color3?)
	if not isAnchor(origin) or not isFiniteNumber(range) or not isFiniteNumber(halfAngleDegrees) then
		return
	end
	if forward ~= nil and not isFiniteVector(forward) then
		return
	end
	self:Add({kind = "cone", origin = origin, range = range, angle = halfAngleDegrees, forward = forward, color = color})
end

function Frame.Line(self: any, from: Anchor, to: Anchor, color: Color3?)
	if not isAnchor(from) or not isAnchor(to) then
		return
	end
	self:Add({kind = "line", from = from, to = to, color = color})
end

function Frame.Path(self: any, points: {Vector3}, color: Color3?, current: number?)
	local clean: {Vector3} = {}
	for _, point in points do
		if isFiniteVector(point) then
			table.insert(clean, point)
		end
	end
	if #clean == 0 then
		return
	end
	self:Add({kind = "path", points = clean, color = color, current = current})
end

function Frame.Point(self: any, position: Vector3, color: Color3?, label: string?)
	if not isFiniteVector(position) then
		return
	end
	self:Add({kind = "point", position = position, color = color, label = label and clampText(label)})
end

function Frame.Tag(self: any, player: Player, text: string, color: Color3?, fill: number?)
	self:Add({
		kind = "tag",
		userId = player.UserId,
		text = clampText(text),
		color = color,
		fill = if isFiniteNumber(fill) then math.clamp(fill :: number, 0, 1) else nil,
	})
end

local function sortLayers()
	table.sort(layers, function(left: Layer, right: Layer): boolean
		if left.order == right.order then
			return left.name < right.name
		end
		return left.order < right.order
	end)
end

-- // Main

local Overlay = {}

-- // Public Methods

-- Registering an existing name replaces it, so a layer module can be edited and re-required.
function Overlay.Register(name: string, draw: Draw, options: LayerOptions?)
	for index, layer in layers do
		if layer.name == name then
			table.remove(layers, index)
			break
		end
	end
	table.insert(layers, {
		name = name,
		color = options and options.color or DEFAULT_COLOR,
		order = options and options.order or (#layers + 1) * 10,
		draw = draw,
	})
	sortLayers()
end

function Overlay.Start()
	EventLog.Start()
end

function Overlay.Collect(controller: any): {[string]: any}
	local frame = newFrame()
	local names: {{name: string, color: Color3}} = {}
	for index, layer in layers do
		frame.layer = index
		frame.color = layer.color
		table.insert(names, {name = layer.name, color = layer.color})
		local ok, failure = (pcall :: any)(layer.draw, controller, frame)
		if not ok then
			local message = tostring(failure)
			frame:Text("layer failed: " .. message, ERROR_COLOR)
			-- Collect runs several times a second, so each distinct failure is printed once.
			if not reported[message] then
				reported[message] = true
				warn(string.format("[JoeAI.Overlay] %s layer failed: %s", layer.name, message))
			end
		end
	end
	return {
		enabled = true,
		rig = controller.rig,
		joe = controller.rootPart.CFrame,
		layers = names,
		items = frame.items,
	}
end

for _, layer in require(script.Layers) do
	Overlay.Register(layer.name, layer.draw, {color = layer.color, order = layer.order})
end

return Overlay
