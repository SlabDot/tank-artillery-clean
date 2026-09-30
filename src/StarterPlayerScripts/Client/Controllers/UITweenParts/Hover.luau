--!strict
local TweenService = game:GetService("TweenService")

local parts = script.Parent
local UIAnim = require(parts.Parent:WaitForChild("UIAnim"))
local IconLife = require(parts:WaitForChild("IconLife"))

-- Past ~1.06 a button in a tight grid shoves against its neighbours once the Back
-- overshoot is added.
local HOVER_SCALE = 1.06
local HOVER_IN_TIME = 0.18
local HOVER_OUT_TIME = 0.22
local HOVER_TILT_DEG = 4
local ICON_HOP_PX = 5

-- Growing overshoots; shrinking must not, or the button dips below rest every time the
-- pointer leaves and a row of buttons flickers as the mouse crosses it.
local GROW_EASE = TweenInfo.new(HOVER_IN_TIME, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local SHRINK_EASE = TweenInfo.new(HOVER_OUT_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local CLICK_SCALE = 0.93
local CLICK_TIME = 0.07

local Hover = {}

-- The in-match kit authors buttons as an invisible full-size TextButton over a wrapper
-- Frame carrying the art; scaling the button there moves nothing visible.
local function hostOf(button: GuiButton): GuiObject
	local parent = button.Parent
	if not (parent and parent:IsA("GuiObject")) then return button end
	if button.BackgroundTransparency < 0.99 then return button end
	if button:IsA("TextButton") and button.Text ~= "" then return button end
	if button:IsA("ImageButton") and button.Image ~= "" then return button end
	local size = button.Size
	if size.X.Scale < 1 or size.Y.Scale < 1 then return button end
	return parent
end

local function tweenScale(uiScale: UIScale, target: number, info: TweenInfo?): Tween
	local ease = info or (target > uiScale.Scale and GROW_EASE or SHRINK_EASE)
	local tween = TweenService:Create(uiScale, ease, { Scale = target })
	tween:Play()
	return tween
end

-- Skips badge art under `Info`, the decor that has its own animation (a shine added as a
-- sibling comes first in child order), the plate textures, and toggle faces.
function Hover.IconOf(button: GuiObject): GuiObject?
	for _, d in ipairs(button:GetDescendants()) do
		if d:IsA("ImageLabel") then
			local n = d.Name:lower()
			local inBadge = false
			local a: Instance? = d
			while a and a ~= button do
				if a.Name == "Info" then inBadge = true break end
				a = a.Parent
			end
			if not inBadge
				and not n:find("sunburst")
				and not n:find("shine")
				and n ~= "glow"
				and n ~= "studs"
				and n ~= "pattern"
				and n ~= "on"
				and n ~= "off"
			then
				return d
			end
		end
	end
	return nil
end

local function setupHover(button: GuiButton)
	-- The same button can arrive here more than once via overlapping DescendantAdded hooks.
	if button:GetAttribute("HoverHooked") then return end
	local host = hostOf(button)
	-- NoHover opts out, e.g. hotbar slots whose UIScale UIAnim.Hold owns while selected.
	if button:GetAttribute("NoHover") or host:GetAttribute("NoHover") then return end
	if host ~= button and host:GetAttribute("HoverHooked") then return end
	button:SetAttribute("HoverHooked", true)
	host:SetAttribute("HoverHooked", true)

	-- The authored base from UIAnim, not `.Scale`: a card hooked mid-cascade would
	-- otherwise take its shrunk size as resting forever.
	local uiScale, originalScale = UIAnim.EnsureScale(host)
	local originalRotation = host.Rotation

	local hovered = false
	local popping = false

	local function restingScale(): number
		return hovered and originalScale * HOVER_SCALE or originalScale
	end

	local function settle()
		if popping then return end
		tweenScale(uiScale, restingScale())
	end

	local wiggleSeq = 0
	local function wiggle()
		wiggleSeq += 1
		local mySeq = wiggleSeq
		local out = TweenService:Create(host, TweenInfo.new(0.09, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ Rotation = originalRotation - HOVER_TILT_DEG })
		out:Play()
		out.Completed:Once(function()
			if mySeq ~= wiggleSeq then return end
			TweenService:Create(host, TweenInfo.new(0.34, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Rotation = originalRotation }):Play()
		end)
	end

	local hopIcon: GuiObject? = Hover.IconOf(host)
	local hopHome: UDim2? = hopIcon and hopIcon.Position or nil
	local hopping = false
	local function hop()
		local icon = hopIcon
		if not (icon and icon.Parent and hopHome) or hopping then return end
		-- A tween and IconLife's per-frame write fighting over Position leaves the icon
		-- stuck mid-hop, so IconLife-owned icons hop through it instead.
		if IconLife.Hop(icon :: GuiObject) then return end
		hopping = true
		local up = TweenService:Create(icon, TweenInfo.new(0.11, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ Position = (hopHome :: UDim2) - UDim2.fromOffset(0, ICON_HOP_PX) })
		up:Play()
		up.Completed:Once(function()
			if not (icon and icon.Parent) then hopping = false return end
			local down = TweenService:Create(icon, TweenInfo.new(0.5, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out),
				{ Position = hopHome :: UDim2 })
			down:Play()
			down.Completed:Once(function() hopping = false end)
		end)
	end

	button.MouseEnter:Connect(function()
		hovered = true
		settle()
		wiggle()
		hop()
	end)
	button.MouseLeave:Connect(function()
		hovered = false
		settle()
		wiggleSeq += 1
		TweenService:Create(host, TweenInfo.new(0.16, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ Rotation = originalRotation }):Play()
	end)

	-- The pop runs on Activated, never MouseButton1Down: UIScale drives the hit-test
	-- area, so shrinking on press pulled the button out from under the pointer and
	-- dropped clicks near its edge. The click sound belongs to SFXController.
	button.Activated:Connect(function()
		if popping then return end
		popping = true
		local down = tweenScale(uiScale, originalScale * CLICK_SCALE,
			TweenInfo.new(CLICK_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In))
		down.Completed:Once(function()
			popping = false
			settle()
		end)
	end)
end

function Hover.HookAll(parent: Instance)
	for _, child in ipairs(parent:GetDescendants()) do
		if child:IsA("GuiButton") then
			setupHover(child)
		end
	end
	parent.DescendantAdded:Connect(function(desc)
		if desc:IsA("GuiButton") then
			task.defer(function() setupHover(desc) end)
		end
	end)
end

return Hover
