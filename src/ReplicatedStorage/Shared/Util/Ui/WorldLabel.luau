--!strict
--[[
	WorldLabel.luau — the house style for text drawn IN THE WORLD from code.
	Every panel in this game is authored in the place and only filled by a controller,
	so the HUD looks like one game. The world does NOT get that: prompts, objective
	markers and nameplates are built by scripts at runtime, and each one otherwise grows
	its own look — bare `GothamBold` TextLabels, TextScaled, a TextStrokeTransparency of
	0.4 and nothing else.

	This module is the one place that decides what world text looks like, so those
	three stop drifting apart. It matches the authored kit rather than inventing a
	fourth style:

	  FONT     FredokaOne — the kit's face, and what TapToEarnController already uses.
	  OUTLINE  a real UIStroke, NOT TextStrokeTransparency. The kit's heavy black
	           outlines come from strokes; TextStroke renders thin and blurry at
	           distance and cannot be sized independently of the text.
	  DEPTH    two layers — a dark copy offset down behind a light face — which is
	           exactly how the kit builds its own labels (see UIKit.SetText, which
	           walks a label and its child face).
	  PLATE    rounded (0.28 scale), dark ink fill, light stroke, and a soft drop
	           shadow behind it, so text over a bright surface still reads. Pass
	           `plate = false` for text that is a SHOUT rather than something you walk
	           up to and read — the quest marker at the end of the beam is the one
	           caller that does, and it fills the letters with a gradient instead.
	  FILL     `gradient` on a line replaces its flat colour with a ColorSequence over
	           the face. Needed when there is no plate: a flat fill has nothing behind
	           it to give the text depth.

	NOTHING HERE REPLACES AN AUTHORED TEMPLATE. Callers that have one
	(ReplicatedStorage.Assets.GUI.NpcBillboard, …) must still prefer
	it — this is what they fall back to, and what the pieces with no template at all
	are built from.
--]]

local WorldLabel = {}

WorldLabel.Font = Enum.Font.FredokaOne
WorldLabel.Ink = Color3.fromRGB(16, 20, 32)        -- plate fill / text shadow
WorldLabel.Face = Color3.fromRGB(255, 255, 255)    -- default text face
WorldLabel.Edge = Color3.fromRGB(255, 255, 255)    -- plate outline
WorldLabel.Accent = Color3.fromRGB(255, 208, 64)   -- the kit's gold
WorldLabel.Good = Color3.fromRGB(120, 235, 120)    -- the "claim / collect" green

-- The shadow layer sits this fraction of the label's height below the face.
local SHADOW_DROP = 0.075
-- Outline thickness as a fraction of the label's height. The kit's plates read
-- heavy, and a fixed pixel stroke goes spindly as a billboard shrinks with distance.
local STROKE_RATIO = 0.09

--[[
	A two-layer text label: a dark copy behind a light face, both stroked.

	Returns the FACE label — that is what a caller recolours. Set text through
	UIKit.SetText (or `WorldLabel.SetText` below), which writes both layers; writing
	`.Text` on one of them alone leaves the shadow reading the previous string, which
	at this size looks like a double exposure rather than a shadow.
]]
function WorldLabel.Text(parent: GuiObject, opts: {
	text: string?,
	color: Color3?,
	weight: number?,   -- 0..1 height of the label inside `parent`; default 1
	y: number?,        -- 0..1 top of the label inside `parent`; default 0
	name: string?,
	gradient: ColorSequence?,     -- tints the FACE only; the shadow stays ink
	gradientRotation: number?,    -- degrees; default 90 (top-to-bottom)
}): TextLabel
	local h = opts.weight or 1
	local shadow = Instance.new("TextLabel")
	shadow.Name = opts.name or "Label"
	shadow.BackgroundTransparency = 1
	shadow.Size = UDim2.fromScale(1, h)
	shadow.Position = UDim2.fromScale(0, opts.y or 0)
	shadow.Font = WorldLabel.Font
	shadow.TextScaled = true
	shadow.TextColor3 = WorldLabel.Ink
	shadow.TextStrokeTransparency = 1 -- the UIStroke below is the outline
	shadow.Text = opts.text or ""
	shadow.ZIndex = 2

	local face = Instance.new("TextLabel")
	face.Name = "Face"
	face.BackgroundTransparency = 1
	-- Sits over the shadow, lifted by SHADOW_DROP — so the shadow peeks out beneath.
	face.AnchorPoint = Vector2.new(0.5, 0.5)
	face.Position = UDim2.fromScale(0.5, 0.5 - SHADOW_DROP)
	face.Size = UDim2.fromScale(1, 1)
	face.Font = WorldLabel.Font
	face.TextScaled = true
	face.TextColor3 = opts.color or WorldLabel.Face
	face.TextStrokeTransparency = 1
	face.Text = opts.text or ""
	face.ZIndex = 3
	face.Parent = shadow

	--[[
		Optional gradient on the face. It goes on the FACE and never on the shadow:
		the shadow's whole job is to be one flat dark shape behind the letters, and a
		gradient on it turns the drop into a second, differently-coloured word.

		TextColor3 has to stay white for it to read as authored — a UIGradient
		MULTIPLIES the label's colour, so a gold gradient over an already-gold
		TextColor3 comes out muddy. Callers that pass both get the white forced here.
	]]
	if opts.gradient then
		face.TextColor3 = Color3.new(1, 1, 1)
		local g = Instance.new("UIGradient")
		g.Color = opts.gradient
		g.Rotation = opts.gradientRotation or 90
		g.Parent = face
	end

	-- One stroke per layer. Bound to the label's own height so it stays proportional
	-- as the billboard scales with distance.
	for _, lbl in ipairs({ shadow, face }) do
		local s = Instance.new("UIStroke")
		s.Color = WorldLabel.Ink
		s.Thickness = 2
		s.LineJoinMode = Enum.LineJoinMode.Round
		s.Parent = lbl
		lbl:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			s.Thickness = math.max(1, lbl.AbsoluteSize.Y * STROKE_RATIO)
		end)
	end

	shadow.Parent = parent
	return face
end

-- Write text through BOTH layers of a label made by WorldLabel.Text. Accepts either
-- the returned face or the shadow behind it, so a caller can't get it wrong.
function WorldLabel.SetText(label: TextLabel?, text: string)
	if not label then return end
	local shadow = (label.Name == "Face" and label.Parent and label.Parent:IsA("TextLabel"))
		and (label.Parent :: TextLabel) or label
	shadow.Text = text
	for _, child in ipairs(shadow:GetChildren()) do
		if child:IsA("TextLabel") then child.Text = text end
	end
end

--[[
	The rounded plate world text sits on: dark fill, light outline, soft drop shadow.
	Returns the plate — parent it to a BillboardGui and put labels inside it.

	⚠️ REQUIRES ZIndexBehavior.Global ON THE HOSTING GUI. The drop shadow is a CHILD of
	the plate with a lower ZIndex, and under the default `Sibling` behaviour a child
	always draws above its parent whatever its ZIndex says — the shadow would paint a
	black slab over the plate instead of sitting behind it. `WorldLabel.Billboard` sets
	Global for you; a caller parenting a Plate somewhere else must do the same.
]]
function WorldLabel.Plate(opts: {
	fill: Color3?,
	edge: Color3?,
	transparency: number?,
	name: string?,
}): Frame
	local plate = Instance.new("Frame")
	plate.Name = opts.name or "Plate"
	plate.Size = UDim2.fromScale(1, 1)
	plate.BackgroundColor3 = opts.fill or WorldLabel.Ink
	plate.BackgroundTransparency = opts.transparency or 0.15
	plate.BorderSizePixel = 0
	plate.ZIndex = 2

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.28, 0)
	corner.Parent = plate

	local stroke = Instance.new("UIStroke")
	stroke.Color = opts.edge or WorldLabel.Edge
	stroke.Thickness = 2
	stroke.Transparency = 0.35
	stroke.Parent = plate
	plate:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		stroke.Thickness = math.max(1, plate.AbsoluteSize.Y * 0.05)
	end)

	-- Drop shadow: the same rounded shape, black and translucent, nudged down and
	-- drawn behind. Cheap, and it is what lifts the plate off a bright sky.
	local shadow = Instance.new("Frame")
	shadow.Name = "Shadow"
	shadow.AnchorPoint = Vector2.new(0.5, 0.5)
	shadow.Position = UDim2.new(0.5, 0, 0.5, 3)
	shadow.Size = UDim2.new(1, 4, 1, 4)
	shadow.BackgroundColor3 = Color3.new(0, 0, 0)
	shadow.BackgroundTransparency = 0.55
	shadow.BorderSizePixel = 0
	shadow.ZIndex = 1
	local sc = Instance.new("UICorner")
	sc.CornerRadius = UDim.new(0.28, 0)
	sc.Parent = shadow
	shadow.Parent = plate

	return plate
end

--[[
	A complete world billboard: BillboardGui + plate + one or two lines of house text.

	`lines` is 1-2 entries, each { text, color?, weight? }. Weights are normalised, so
	a caller can say {0.6, 0.4} or {3, 2} and get the same split.

	Returns the BillboardGui and the FACE label of each line, in order, so callers can
	update them later without re-finding anything.
]]
export type Billboard = {
	gui: BillboardGui,
	plate: Frame,
	lines: { TextLabel },
}

function WorldLabel.Billboard(opts: {
	adornee: BasePart?,
	size: UDim2?,
	offset: Vector3?,
	maxDistance: number?,
	alwaysOnTop: boolean?,
	plate: boolean?,       -- false = text only, no plate behind it
	fill: Color3?,
	name: string?,
	lines: { { text: string?, color: Color3?, weight: number?, gradient: ColorSequence?, gradientRotation: number? } },
}): Billboard
	local gui = Instance.new("BillboardGui")
	gui.Name = opts.name or "WorldLabel"
	gui.Size = opts.size or UDim2.fromOffset(220, 64)
	gui.StudsOffset = opts.offset or Vector3.new(0, 3, 0)
	gui.MaxDistance = opts.maxDistance or 120
	gui.AlwaysOnTop = opts.alwaysOnTop ~= false
	gui.LightInfluence = 0
	-- Global, not the default Sibling: ZIndex has to be absolute across descendants so
	-- the plate's drop shadow (a child, ZIndex 1) renders BEHIND the plate (ZIndex 2)
	-- and the text (3+) above both. See the note on WorldLabel.Plate.
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
	if opts.adornee then gui.Adornee = opts.adornee end

	local host: GuiObject
	local plate: Frame
	if opts.plate == false then
		-- Still return a Frame so the shape of the result never changes on the caller.
		plate = Instance.new("Frame")
		plate.Name = "Plate"
		plate.Size = UDim2.fromScale(1, 1)
		plate.BackgroundTransparency = 1
		plate.Parent = gui
		host = plate
	else
		plate = WorldLabel.Plate({ fill = opts.fill })
		plate.Parent = gui
		host = plate

		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0.06, 0)
		pad.PaddingRight = UDim.new(0.06, 0)
		pad.PaddingTop = UDim.new(0.1, 0)
		pad.PaddingBottom = UDim.new(0.1, 0)
		pad.Parent = plate
	end

	local total = 0
	for _, line in ipairs(opts.lines) do total += (line.weight or 1) end
	if total <= 0 then total = 1 end

	local faces: { TextLabel } = {}
	local y = 0
	for i, line in ipairs(opts.lines) do
		local h = (line.weight or 1) / total
		faces[#faces + 1] = WorldLabel.Text(host, {
			text = line.text,
			color = line.color,
			weight = h,
			y = y,
			name = "Line" .. tostring(i),
			gradient = line.gradient,
			gradientRotation = line.gradientRotation,
		})
		y += h
	end

	return { gui = gui, plate = plate, lines = faces }
end

return WorldLabel
