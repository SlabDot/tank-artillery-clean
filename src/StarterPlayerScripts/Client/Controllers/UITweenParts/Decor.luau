--!strict
--[[
	Sunburst spin + breathe, glow breathe and star twinkle, all on one RenderStepped.
	Each entry has its own period, direction and phase so no two elements move in step,
	and rotation is written relative to the authored angle so tilted art keeps its tilt.

	An entry costs two boolean reads per frame while its panel is closed; stars update
	every third frame, staggered by slot.
]]

local RunService = game:GetService("RunService")

local parts = script.Parent
local UIAnim = require(parts.Parent:WaitForChild("UIAnim"))
local GuiTree = require(parts:WaitForChild("GuiTree"))
local IconLife = require(parts:WaitForChild("IconLife"))

local SPIN_PERIOD_MIN, SPIN_PERIOD_MAX = 5.0, 8.0

local BREATHE_PERIOD_MIN, BREATHE_PERIOD_MAX = 2.2, 3.6
-- More than ±6% and the burst clips its card.
local BREATHE_SCALE = 0.06
local BREATHE_FADE = 0.16

-- Shallow and slow on purpose: deep, fast fades at the edge of vision read as a strobe.
local TWINKLE_PERIOD_MIN, TWINKLE_PERIOD_MAX = 2.2, 4.0
local TWINKLE_SCALE = 0.10
local TWINKLE_FADE = 0.22
local TWINKLE_SWAY = 3
local TWINKLE_STRIDE = 3

-- The fade runs on its own detuned cycle so a star never dims exactly as it shrinks.
-- Not a whole number, or the two cycles would drift back into step.
local TWINKLE_FADE_DETUNE = 1.37

local SHINE_IMAGE = "rbxassetid://82990413940663"
local SHINE_SIZE = 1.6
local SHINE_ALPHA = 0.62

local Decor = {}

local decor = {}
-- Not an attribute: attributes survive :Clone(), so every clone of a hooked template
-- would believe it was already hooked.
local decorHooked = setmetatable({}, { __mode = "k" })
local decorDriver = nil
local decorSlot = 0

local function isStarName(name: string): boolean
	local n = name:lower()
	return n == "star" or n == "stars"
end

local function getAlpha(obj: GuiObject): number?
	if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
		return obj.ImageTransparency
	elseif obj:IsA("CanvasGroup") then
		return obj.GroupTransparency
	end
	return nil
end

local function setAlpha(obj: GuiObject, alpha: number)
	alpha = math.clamp(alpha, 0, 1)
	if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
		(obj :: ImageLabel).ImageTransparency = alpha
	elseif obj:IsA("CanvasGroup") then
		obj.GroupTransparency = alpha
	end
end

local function startDecorDriver()
	if decorDriver then return end
	local frameCount = 0
	decorDriver = RunService.RenderStepped:Connect(function()
		frameCount += 1
		local now = os.clock()
		for i = #decor, 1, -1 do
			local e = decor[i]
			local obj = e.obj
			if not obj.Parent then
				table.remove(decor, i)
			elseif (frameCount + e.slot) % e.stride == 0
				and e.gui.Enabled
				and (e.panel == nil or e.panel.Visible)
			then
				if e.spin then
					local turn = ((now / e.spinPeriod + e.spinPhase) % 1) * 360
					obj.Rotation = e.baseRot + turn * e.dir
				end

				local pulse = math.sin((now / e.pulsePeriod + e.pulsePhase) * math.pi * 2)
				if e.uiScale then
					e.uiScale.Scale = e.baseScale * (1 + e.pulseScale * pulse)
				end
				if e.baseAlpha then
					-- Controllers repaint this art to carry state (a locked card's dimmed
					-- burst), so a transparency we didn't write becomes the new resting value.
					local current = getAlpha(obj)
					if current and e.lastAlpha and math.abs(current - e.lastAlpha) > 1e-3 then
						e.baseAlpha = current
					end
					local fadePulse = pulse
					if e.fadePeriod then
						fadePulse = math.sin((now / e.fadePeriod + e.fadePhase) * math.pi * 2)
					end
					local alpha = math.clamp(e.baseAlpha + e.pulseFade * (0.5 - 0.5 * fadePulse), 0, 1)
					setAlpha(obj, alpha)
					e.lastAlpha = alpha
				end
				if e.sway > 0 and not e.spin then
					obj.Rotation = e.baseRot + e.sway * pulse
				end
			end
		end
	end)
end

local function registerDecor(obj: GuiObject, kind: string)
	if decorHooked[obj] then return end

	local gui = obj:FindFirstAncestorWhichIsA("ScreenGui")
	if not gui then return end

	-- A burst wrapped in a same-named CanvasGroup would otherwise turn twice as fast.
	if kind == "sunburst" then
		local a: Instance? = obj.Parent
		while a and a ~= gui do
			if a:IsA("GuiObject") and GuiTree.IsSunburstName(a.Name) then return end
			a = a.Parent
		end
	end

	decorHooked[obj] = true
	decorSlot += 1

	local uiScale, baseScale = UIAnim.EnsureScale(obj)

	local isStar = kind == "star"
	local pulsePeriod = isStar
		and (TWINKLE_PERIOD_MIN + math.random() * (TWINKLE_PERIOD_MAX - TWINKLE_PERIOD_MIN))
		or (BREATHE_PERIOD_MIN + math.random() * (BREATHE_PERIOD_MAX - BREATHE_PERIOD_MIN))

	table.insert(decor, {
		obj = obj,
		gui = gui,
		panel = GuiTree.PanelUnder(obj, gui),
		slot = decorSlot,
		stride = isStar and TWINKLE_STRIDE or 1,

		baseRot = obj.Rotation,
		baseScale = baseScale,
		baseAlpha = getAlpha(obj),
		uiScale = uiScale,

		spin = kind == "sunburst",
		spinPeriod = SPIN_PERIOD_MIN + math.random() * (SPIN_PERIOD_MAX - SPIN_PERIOD_MIN),
		spinPhase = math.random(),
		dir = (decorSlot % 2 == 0) and 1 or -1,

		pulsePeriod = pulsePeriod,
		pulsePhase = math.random(),
		fadePeriod = isStar and (pulsePeriod * TWINKLE_FADE_DETUNE) or nil,
		fadePhase = math.random(),
		pulseScale = isStar and TWINKLE_SCALE or BREATHE_SCALE,
		pulseFade = isStar and TWINKLE_FADE or BREATHE_FADE,
		sway = isStar and TWINKLE_SWAY or 0,
	})

	startDecorDriver()

	if kind == "sunburst" then
		IconLife.LightIconsFor(obj)
	end
end

local function considerDecor(obj: Instance)
	if not obj:IsA("GuiObject") then return end
	if GuiTree.IsSunburstName(obj.Name) then
		registerDecor(obj, "sunburst")
	elseif isStarName(obj.Name) then
		registerDecor(obj, "star")
	elseif obj.Name:lower() == "glow" then
		registerDecor(obj, "glow")
	end
end

function Decor.HookAll(parent: Instance)
	for _, desc in ipairs(parent:GetDescendants()) do
		considerDecor(desc)
	end
	parent.DescendantAdded:Connect(function(desc)
		-- Deferred so a fresh clone's Rotation/UIScale have settled before we read them.
		task.defer(considerDecor, desc)
	end)
end

local function centerOf(obj: GuiObject): UDim2
	local a, p, sz = obj.AnchorPoint, obj.Position, obj.Size
	return UDim2.new(
		p.X.Scale + sz.X.Scale * (0.5 - a.X), p.X.Offset + math.round(sz.X.Offset * (0.5 - a.X)),
		p.Y.Scale + sz.Y.Scale * (0.5 - a.Y), p.Y.Offset + math.round(sz.Y.Offset * (0.5 - a.Y))
	)
end

-- Drops a SunBurst behind a HUD icon so HookAll adopts it like the card bursts. It sits
-- one ZIndex below the icon: HUD is ZIndexBehavior.Sibling, where an equal ZIndex added
-- last would draw over the icon. The icon needs that free rung below it.
function Decor.AddShine(icon: Instance?)
	if not (icon and icon:IsA("GuiObject")) then return end
	local obj = icon :: GuiObject
	local parent = obj.Parent
	if not (parent and parent:IsA("GuiObject")) then return end

	for _, c in ipairs(parent:GetChildren()) do
		if c:IsA("GuiObject") and GuiTree.IsSunburstName(c.Name) then return end
	end

	local sz = obj.Size
	local shine = Instance.new("ImageLabel")
	shine.Name = "SunBurst"
	shine.Image = SHINE_IMAGE
	shine.ImageTransparency = SHINE_ALPHA
	shine.BackgroundTransparency = 1
	shine.AnchorPoint = Vector2.new(0.5, 0.5)
	shine.Position = centerOf(obj)
	shine.Size = UDim2.new(
		sz.X.Scale * SHINE_SIZE, math.round(sz.X.Offset * SHINE_SIZE),
		sz.Y.Scale * SHINE_SIZE, math.round(sz.Y.Offset * SHINE_SIZE)
	)
	shine.ZIndex = obj.ZIndex - 1
	shine.ScaleType = Enum.ScaleType.Fit
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 1
	ratio.DominantAxis = Enum.DominantAxis.Height
	ratio.Parent = shine
	shine.Parent = parent
end

return Decor
