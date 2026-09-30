--!strict
--[[
	Idle bob and sway for icons, plus the hover hop and the value pop riding on the same
	offsets. One writer: all of it resolves to a single Position write per frame, so
	nothing else may tween these icons' Position.

	Home is not frozen. A Position this engine did not write (CurrencyController's
	re-seat, a rail relayout) is adopted as the new home rather than fought.
]]

local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local UIAnim = require(script.Parent.Parent:WaitForChild("UIAnim"))
local GuiTree = require(script.Parent:WaitForChild("GuiTree"))

local ICON_BOB_PX = 3
local ICON_BOB_PERIOD_MIN, ICON_BOB_PERIOD_MAX = 1.8, 2.8
-- Past ~5 degrees the sway reads as broken art.
local ICON_SWAY_DEG = 2.5
local ICON_SWAY_PERIOD_MIN, ICON_SWAY_PERIOD_MAX = 2.6, 4.2

local ICON_HOP_PX = 6
local ICON_HOP_RISE, ICON_HOP_FALL = 0.11, 0.5

local ICON_POP = 0.3
local ICON_POP_RISE, ICON_POP_FALL = 0.09, 0.34

-- Panel art runs every other frame: there are hundreds of these and a 3px sine at 30Hz
-- is indistinguishable from one at 60.
local PANEL_ICON_STRIDE = 2

local ICON_SLOT_NAMES: { [string]: boolean } = {
	itemimage = true,
	itemrender = true,
	icon = true,
	image = true,
	cashimage = true,
	prizeimage = true,
}

local IconLife = {}

local icons: { any } = {}
local iconEntry: { [Instance]: any } = setmetatable({}, { __mode = "k" }) :: any
local iconDriver = nil
local iconSlot = 0
local iconFrame = 0

-- 0 -> 1 over `rise`, back to 0 over `fall`, nil once finished. The pop falls on Quad
-- because a bouncing scale punch reads as a stutter.
local function envelope(t: number, rise: number, fall: number, fallStyle: Enum.EasingStyle): number?
	if t < rise then
		return TweenService:GetValue(t / rise, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	end
	local a = (t - rise) / fall
	if a >= 1 then return nil end
	return 1 - TweenService:GetValue(a, fallStyle, Enum.EasingDirection.Out)
end

local function startIconDriver()
	if iconDriver then return end
	iconDriver = RunService.RenderStepped:Connect(function()
		iconFrame += 1
		local now = os.clock()
		local calm = UIAnim.IsReducedMotion()
		for i = #icons, 1, -1 do
			local e = icons[i]
			local obj = e.obj
			-- Reaped outside the stride gate: shop lists re-clone rows while the panel is shut.
			if not obj.Parent then
				table.remove(icons, i)
			elseif (iconFrame + e.slot) % e.stride == 0
				and e.gui.Enabled
				and (e.panel == nil or e.panel.Visible)
				and obj.Visible
			then
				if obj.Position ~= e.lastPos then
					e.home = obj.Position
				end

				local lift = 0
				if e.hopAt then
					local v = envelope(now - e.hopAt, ICON_HOP_RISE, ICON_HOP_FALL, Enum.EasingStyle.Bounce)
					if v then lift = ICON_HOP_PX * v else e.hopAt = nil end
				end

				local bob, sway = 0, 0
				if not calm then
					bob = e.bobPx * math.sin((now / e.bobPeriod + e.bobPhase) * math.pi * 2)
					sway = e.swayDeg * math.sin((now / e.swayPeriod + e.swayPhase) * math.pi * 2)
				end

				-- Rounded: a sub-pixel Position write every frame dirties layout for nothing visible.
				if e.bobPx > 0 then
					local pos = e.home - UDim2.fromOffset(0, math.round(lift + bob))
					obj.Position = pos
					e.lastPos = pos
				end

				if e.swayDeg > 0 then
					obj.Rotation = e.baseRot + sway
				end

				if e.popAt then
					local v = envelope(now - e.popAt, ICON_POP_RISE, ICON_POP_FALL, Enum.EasingStyle.Quad)
					if v then
						e.uiScale.Scale = e.baseScale * (1 + ICON_POP * v)
					else
						e.popAt = nil
						e.uiScale.Scale = e.baseScale
					end
				end
			end
		end
	end)
end

-- Icons under a UIGridStyleLayout get no bob: the layout rewrites Position every frame.
function IconLife.Register(icon: Instance?, opts: { sway: boolean?, stride: number? }?)
	if not (icon and icon:IsA("GuiObject")) then return end
	local obj = icon :: GuiObject
	if iconEntry[obj] then return end

	local gui = obj:FindFirstAncestorWhichIsA("ScreenGui")
	if not gui then return end

	local laidOut = false
	local parent = obj.Parent
	if parent then
		for _, c in ipairs(parent:GetChildren()) do
			if c:IsA("UIGridStyleLayout") then laidOut = true break end
		end
	end
	iconSlot += 1

	local uiScale, baseScale = UIAnim.EnsureScale(obj)
	local entry = {
		obj = obj,
		gui = gui,
		panel = GuiTree.PanelUnder(obj, gui),
		home = obj.Position,
		lastPos = obj.Position,
		baseRot = obj.Rotation,
		uiScale = uiScale,
		baseScale = baseScale,
		slot = iconSlot,
		stride = (opts and opts.stride) or 1,
		bobPx = laidOut and 0 or ICON_BOB_PX,
		bobPeriod = ICON_BOB_PERIOD_MIN + math.random() * (ICON_BOB_PERIOD_MAX - ICON_BOB_PERIOD_MIN),
		bobPhase = math.random(),
		swayDeg = (opts and opts.sway == false) and 0 or ICON_SWAY_DEG,
		swayPeriod = ICON_SWAY_PERIOD_MIN + math.random() * (ICON_SWAY_PERIOD_MAX - ICON_SWAY_PERIOD_MIN),
		swayPhase = math.random(),
		hopAt = nil,
		popAt = nil,
	}
	iconEntry[obj] = entry
	table.insert(icons, entry)
	startIconDriver()
end

-- Returns true when this engine owns the icon's Position, so the caller must not tween it.
function IconLife.Hop(icon: GuiObject): boolean
	local e = iconEntry[icon]
	if not e then return false end
	e.hopAt = os.clock()
	return true
end

function IconLife.Pop(icon: Instance)
	local e = iconEntry[icon]
	if e then e.popAt = os.clock() end
end

local function isCardDecorName(name: string): boolean
	local n = name:lower()
	return n:find("sunburst") ~= nil
		or n:find("shine") ~= nil
		or n == "glow"
		or n == "star"
		or n == "stars"
		or n == "studs"
		or n == "pattern"
		or n == "scrim"
end

local function carriesImage(obj: GuiObject): boolean
	if obj:IsA("ImageLabel") or obj:IsA("ImageButton") then
		return (obj :: any).Image ~= ""
	end
	return false
end

--[[
	A burst is a sibling of what it lights, one ZIndex below it. Named icon slots win and
	all of them are taken (a shop row hides either ItemImage or ItemRender, so picking one
	would animate the hidden one half the time); the image test is skipped for them
	because templates author ItemImage empty and fill it after the clone. Failing that,
	the topmost sibling carrying an image.
]]
local function iconsLitBy(burst: GuiObject): { GuiObject }
	local parent = burst.Parent
	if not (parent and parent:IsA("GuiObject")) then return {} end

	local named: { GuiObject } = {}
	local fallback: { GuiObject } = {}

	for _, c in ipairs(parent:GetChildren()) do
		if c ~= burst and c:IsA("GuiObject") and c.ZIndex >= burst.ZIndex and not isCardDecorName(c.Name) then
			local isArtClass = c:IsA("ImageLabel") or c:IsA("ImageButton") or c:IsA("ViewportFrame")
			if isArtClass then
				if ICON_SLOT_NAMES[c.Name:lower()] then
					table.insert(named, c)
				elseif carriesImage(c) then
					table.insert(fallback, c)
				end
			end
		end
	end

	if #named > 0 then return named end
	if #fallback == 0 then return {} end
	table.sort(fallback, function(a, b) return a.ZIndex > b.ZIndex end)
	return { fallback[1] }
end

function IconLife.LightIconsFor(burst: GuiObject)
	for _, icon in ipairs(iconsLitBy(burst)) do
		IconLife.Register(icon, { stride = PANEL_ICON_STRIDE })
	end
end

return IconLife
