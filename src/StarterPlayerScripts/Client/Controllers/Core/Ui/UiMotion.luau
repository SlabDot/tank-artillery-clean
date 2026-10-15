--!strict
-- Shared motion for authored UI: panels pop in and out, buttons give hover and press feedback,
-- and lists stagger in. Scale is used rather than Size or Position on list items, because
-- UIListLayout and UIAspectRatioConstraint own those.
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")

local OPEN_SECONDS = 0.32
local CLOSE_SECONDS = 0.2
local OPEN_FROM = 0.86
local CLOSE_TO = 0.8
local SLIDE = UDim2.fromScale(0, 0.025)
-- A panel this big only moves: scaling it would re-fit every label and outline in it on every frame.
local HEAVY_DESCENDANTS = 300
local HEAVY_SLIDE = UDim2.fromScale(0, 0.06)
local HOVER_SCALE = 1.05
local PRESS_SCALE = 0.93
local FEEDBACK_SECONDS = 0.1
local STAGGER_STEP = 0.03
local STAGGER_FROM = 0.9
local STAGGER_SECONDS = 0.22
-- Past this many items the rest appear at once, so a long list never takes seconds to settle.
local STAGGER_LIMIT = 14
local POP_SECONDS = 0.35
local BREATHE_SCALE = 1.045
local BREATHE_SECONDS = 0.9
local COUNT_SECONDS = 0.8
local SHAKE_ANGLES = { -4, 4, -3, 2, 0 }
local SHAKE_STEP = 0.05
-- Something waiting to be claimed wiggles in a short burst every period, all of them in step.
local WIGGLE_ANGLE = 6
local WIGGLE_SPEED = 32
local WIGGLE_BURST = 0.5
local WIGGLE_PERIOD = 2.2
local BOUND_ATTRIBUTE = "UiMotion"
local boundButtons: { [GuiButton]: boolean } = setmetatable({} :: any, { __mode = "k" })
local SLIDE_IN_SECONDS = 0.42
local SLIDE_OUT_SECONDS = 0.22
local REVEAL_SECONDS = 0.25

type Panel = { scale: UIScale, base: number, home: UDim2, token: number, heavy: boolean }
-- A part of a full-screen panel and the offset it slides in from (and back out to).
export type Slide = { target: GuiObject, from: UDim2, delay: number? }
type Faded = { object: Instance, key: string, base: number }
type Reveal = { items: { Faded }, token: number }

local UiMotion = {}

local panels: { [GuiObject]: Panel } = setmetatable({} :: any, { __mode = "k" })
local homes: { [GuiObject]: UDim2 } = setmetatable({} :: any, { __mode = "k" })
local screens: { [GuiObject]: number } = setmetatable({} :: any, { __mode = "k" })
-- Each sliding part's running slide, cancelled by the next: a close's slide-out still playing under a quick reopen (or
-- a reopen's delayed slide-in landing during a close) left parts parked off-screen on an open panel.
local slideTweens: { [GuiObject]: Tween } = setmetatable({} :: any, { __mode = "k" })
local reveals: { [GuiObject]: Reveal } = setmetatable({} :: any, { __mode = "k" })
-- Each wiggling object and the rotation it rests at.
local wiggling: { [GuiObject]: number } = {}
local wiggleStep: RBXScriptConnection? = nil
-- Excite's swell on each target, so turning it off can stop it.
local excited: { [GuiObject]: Tween } = setmetatable({} :: any, { __mode = "k" })

local function tween(
	target: Instance,
	seconds: number,
	props: { [string]: any },
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?
)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	TweenService:Create(target, info, props):Play()
end

local function scaleOf(frame: GuiObject): UIScale
	local existing = frame:FindFirstChildOfClass("UIScale")
	if existing then
		return existing
	end
	local scale = Instance.new("UIScale")
	scale.Name = "Motion"
	scale.Parent = frame
	return scale
end

local function panelOf(frame: GuiObject): Panel
	local panel = panels[frame]
	if not panel then
		local scale = scaleOf(frame)
		local base = if scale.Scale > 0 then scale.Scale else 1
		local heavy = #frame:GetDescendants() > HEAVY_DESCENDANTS
		panel = { scale = scale, base = base, home = frame.Position, token = 0, heavy = heavy }
		panels[frame] = panel
	end
	return panel :: Panel
end

function UiMotion.Open(frame: GuiObject)
	local panel = panelOf(frame)
	panel.token += 1
	Sfx.Play("UI_Open")
	if panel.heavy then
		panel.scale.Scale = panel.base
		frame.Position = panel.home + HEAVY_SLIDE
		frame.Visible = true
		tween(frame, OPEN_SECONDS, { Position = panel.home }, Enum.EasingStyle.Back)
		return
	end
	panel.scale.Scale = panel.base * OPEN_FROM
	frame.Position = panel.home + SLIDE
	frame.Visible = true
	tween(panel.scale, OPEN_SECONDS, { Scale = panel.base }, Enum.EasingStyle.Back)
	tween(frame, OPEN_SECONDS, { Position = panel.home }, Enum.EasingStyle.Quint)
end

-- Plays the close and then calls `done`, which hides the panel. A reopen during the close cancels it.
function UiMotion.Close(frame: GuiObject, done: () -> ())
	if not frame.Visible then
		done()
		return
	end
	local panel = panelOf(frame)
	panel.token += 1
	local token = panel.token
	Sfx.Play("UI_Close")
	local style, into = Enum.EasingStyle.Quad, Enum.EasingDirection.In
	if panel.heavy then
		tween(frame, CLOSE_SECONDS, { Position = panel.home + HEAVY_SLIDE }, style, into)
	else
		tween(panel.scale, CLOSE_SECONDS, { Scale = panel.base * CLOSE_TO }, style, into)
		tween(frame, CLOSE_SECONDS, { Position = panel.home + SLIDE }, style, into)
	end
	task.delay(CLOSE_SECONDS, function()
		if panel.token ~= token then
			return
		end
		done()
		panel.scale.Scale = panel.base
		frame.Position = panel.home
	end)
end

local function homeOf(target: GuiObject): UDim2
	local home = homes[target]
	if not home then
		home = target.Position
		homes[target] = home
	end
	return home :: UDim2
end

-- Moves a sliding part to a new resting place, which its slides then come from and return to.
function UiMotion.Rehome(target: GuiObject, position: UDim2)
	if homes[target] ~= position then
		homes[target] = position
		target.Position = position
	end
end

local function stopSlide(target: GuiObject)
	local running = slideTweens[target]
	if running then
		running:Cancel()
		slideTweens[target] = nil
	end
end

local function slideTo(
	target: GuiObject,
	seconds: number,
	position: UDim2,
	style: Enum.EasingStyle,
	direction: Enum.EasingDirection
)
	stopSlide(target)
	local slide = TweenService:Create(target, TweenInfo.new(seconds, style, direction), { Position = position })
	slideTweens[target] = slide
	slide:Play()
end

-- Full-screen panels open by sliding each part in from its own edge; scaling the whole screen would pull its edges in.
function UiMotion.SlideIn(frame: GuiObject, slides: { Slide })
	local token = (screens[frame] or 0) + 1
	screens[frame] = token
	frame.Visible = true
	Sfx.Play("UI_Open")
	local last = 0
	for _, slide in slides do
		local target, home, delay = slide.target, homeOf(slide.target), slide.delay or 0
		last = math.max(last, delay)
		stopSlide(target)
		target.Position = home + slide.from
		task.delay(delay, function()
			if screens[frame] == token then
				slideTo(target, SLIDE_IN_SECONDS, home, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
			end
		end)
	end
	-- Whatever happened in between, an open panel ends with every part at home.
	task.delay(last + SLIDE_IN_SECONDS, function()
		if screens[frame] == token then
			for _, slide in slides do
				stopSlide(slide.target)
				slide.target.Position = homeOf(slide.target)
			end
		end
	end)
end

-- Slides the parts back out to their edges, then calls `done`. A reopen during it cancels the rest.
function UiMotion.SlideOut(frame: GuiObject, slides: { Slide }, done: () -> ())
	if not frame.Visible then
		done()
		return
	end
	local token = (screens[frame] or 0) + 1
	screens[frame] = token
	Sfx.Play("UI_Close")
	for _, slide in slides do
		local away = homeOf(slide.target) + slide.from
		slideTo(slide.target, SLIDE_OUT_SECONDS, away, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	task.delay(SLIDE_OUT_SECONDS, function()
		if screens[frame] ~= token then
			return
		end
		done()
		for _, slide in slides do
			slide.target.Position = homeOf(slide.target)
		end
	end)
end

local function fadeKeys(object: Instance): { string }
	if object:IsA("UIStroke") then
		return { "Transparency" }
	end
	if not object:IsA("GuiObject") then
		return {}
	end
	local keys = { "BackgroundTransparency" }
	if object:IsA("ImageLabel") or object:IsA("ImageButton") then
		table.insert(keys, "ImageTransparency")
	elseif object:IsA("TextLabel") or object:IsA("TextButton") then
		table.insert(keys, "TextTransparency")
	end
	return keys
end

local function revealOf(group: GuiObject): Reveal
	local entry = reveals[group]
	if entry then
		return entry
	end
	local items: { Faded } = {}
	local all = group:GetDescendants()
	table.insert(all, group)
	for _, object in all do
		for _, key in fadeKeys(object) do
			local base = (object :: any)[key]
			if base < 1 then
				table.insert(items, { object = object, key = key, base = base })
			end
		end
	end
	local created: Reveal = { items = items, token = 0 }
	reveals[group] = created
	return created
end

-- Fades a group in from clear to its authored transparencies, or out and then hides it; `seconds` 0 is instant.
function UiMotion.Reveal(group: GuiObject, show: boolean, seconds: number?)
	local entry = revealOf(group)
	entry.token += 1
	local token = entry.token
	local duration = seconds or REVEAL_SECONDS
	if show then
		group.Visible = true
		for _, item in entry.items do
			if duration > 0 then
				(item.object :: any)[item.key] = 1
				tween(item.object, duration, { [item.key] = item.base })
			else
				(item.object :: any)[item.key] = item.base
			end
		end
		return
	end
	for _, item in entry.items do
		tween(item.object, duration, { [item.key] = 1 })
	end
	task.delay(duration, function()
		if entry.token ~= token then
			return
		end
		group.Visible = false
		for _, item in entry.items do
			(item.object :: any)[item.key] = item.base
		end
	end)
end

-- Hover grows the button a little and a press squashes it. Buttons that already carry a UIScale are
-- animated by their own controller and are left alone.
function UiMotion.Button(button: GuiButton)
	if boundButtons[button] then
		return
	end
	-- A copy of a bound button (a list row cloned from its template) carries the attribute and the Press scale but
	-- none of the connections, so it is bound afresh; an attribute with no Press scale is a controller opting out.
	local stale = button:FindFirstChild("Press")
	if stale and stale:IsA("UIScale") then
		stale:Destroy()
	elseif button:GetAttribute(BOUND_ATTRIBUTE) or button:FindFirstChildOfClass("UIScale") then
		return
	end
	boundButtons[button] = true
	button:SetAttribute(BOUND_ATTRIBUTE, true)
	-- The engine's hover tint restores the colour it saw on enter, undoing tints controllers set meanwhile
	-- (a tab turning active), and doubles up with the scale feedback.
	button.AutoButtonColor = false
	local scale = Instance.new("UIScale")
	scale.Name = "Press"
	scale.Parent = button
	local hovered, pressed = false, false
	-- A main call-to-action can ask for a bigger hover with a `HoverScale` attribute.
	local custom = button:GetAttribute("HoverScale")
	local hoverScale = if type(custom) == "number" then custom else HOVER_SCALE
	local function settle()
		local target = if pressed then PRESS_SCALE elseif hovered then hoverScale else 1
		tween(scale, FEEDBACK_SECONDS, { Scale = target }, if pressed then Enum.EasingStyle.Quad else Enum.EasingStyle.Back)
	end
	button.MouseEnter:Connect(function()
		hovered = true
		Sfx.Play("UI_Hover")
		settle()
	end)
	button.MouseLeave:Connect(function()
		hovered, pressed = false, false
		settle()
	end)
	-- A gamepad's selection is its hover.
	button.SelectionGained:Connect(function()
		hovered = true
		Sfx.Play("UI_Hover")
		settle()
	end)
	button.SelectionLost:Connect(function()
		hovered, pressed = false, false
		settle()
	end)
	button.MouseButton1Down:Connect(function()
		pressed = true
		settle()
	end)
	button.MouseButton1Up:Connect(function()
		pressed = false
		settle()
	end)
end

-- The same feedback for a clickable frame that is not a GuiButton (a settings row, a card).
function UiMotion.Hoverable(frame: GuiObject, hoverScale: number?, pressScale: number?)
	if frame:GetAttribute(BOUND_ATTRIBUTE) then
		return
	end
	frame:SetAttribute(BOUND_ATTRIBUTE, true)
	local scale = scaleOf(frame)
	local hover, press = hoverScale or HOVER_SCALE, pressScale or PRESS_SCALE
	local hovered, pressed = false, false
	local function settle()
		local target = if pressed then press elseif hovered then hover else 1
		tween(scale, FEEDBACK_SECONDS, { Scale = target }, if pressed then Enum.EasingStyle.Quad else Enum.EasingStyle.Back)
	end
	local function isPress(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
	end
	frame.MouseEnter:Connect(function()
		hovered = true
		Sfx.Play("UI_Hover")
		settle()
	end)
	frame.MouseLeave:Connect(function()
		hovered, pressed = false, false
		settle()
	end)
	frame.SelectionGained:Connect(function()
		hovered = true
		settle()
	end)
	frame.SelectionLost:Connect(function()
		hovered, pressed = false, false
		settle()
	end)
	frame.InputBegan:Connect(function(input)
		if isPress(input) then
			pressed = true
			settle()
		end
	end)
	frame.InputEnded:Connect(function(input)
		if isPress(input) then
			pressed = false
			settle()
		end
	end)
end

-- Binds every button under `root`, including ones cloned in later.
function UiMotion.Buttons(root: Instance)
	-- ClickBlock buttons only catch clicks behind a menu's content; they never move.
	local function bind(item: Instance)
		if item:IsA("GuiButton") and not item:GetAttribute("ClickBlock") then
			UiMotion.Button(item)
		end
	end
	for _, item in root:GetDescendants() do
		bind(item)
	end
	root.DescendantAdded:Connect(bind)
end

-- Pops visible items in one after another, in the order given.
function UiMotion.Stagger(items: { GuiObject })
	local index = 0
	for _, item in items do
		if not item.Visible then
			continue
		end
		local target = scaleOf(item)
		target.Scale = STAGGER_FROM
		local delay = index * STAGGER_STEP
		index += 1
		task.delay(delay, function()
			tween(target, STAGGER_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		end)
	end
end

-- Staggers the visible children of a list in layout order (the rows of a scrolling list).
function UiMotion.StaggerChildren(container: Instance?)
	if not container then
		return
	end
	local items = {}
	for _, item in container:GetChildren() do
		if item:IsA("GuiObject") and item.Visible then
			table.insert(items, item)
		end
	end
	table.sort(items, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	while #items > STAGGER_LIMIT do
		table.remove(items)
	end
	UiMotion.Stagger(items)
end

-- A quick bounce to draw the eye to something that just changed (a counter going up).
function UiMotion.Pop(target: GuiObject, amount: number?)
	local scale = scaleOf(target)
	scale.Scale = amount or 1.18
	tween(scale, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
end

-- A slow, endless swell for the one thing the player should press next (the Play button).
function UiMotion.Breathe(target: GuiObject): Tween
	local scale = scaleOf(target)
	local info = TweenInfo.new(BREATHE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local breathing = TweenService:Create(scale, info, { Scale = BREATHE_SCALE })
	breathing:Play()
	return breathing
end

-- A short side-to-side wobble for something that failed. Rotation, because layouts own Position.
function UiMotion.Shake(target: GuiObject)
	task.spawn(function()
		for _, angle in SHAKE_ANGLES do
			tween(target, SHAKE_STEP, { Rotation = angle })
			task.wait(SHAKE_STEP)
		end
	end)
end

local function stepWiggles()
	local phase = os.clock() % WIGGLE_PERIOD
	local swing = if phase < WIGGLE_BURST
		then WIGGLE_ANGLE * math.sin(phase * WIGGLE_SPEED) * (1 - phase / WIGGLE_BURST)
		else 0
	for target, rest in wiggling do
		if target.Parent then
			target.Rotation = rest + swing
		else
			wiggling[target] = nil
		end
	end
	if next(wiggling) == nil and wiggleStep then
		wiggleStep:Disconnect()
		wiggleStep = nil
	end
end

-- Keeps `target` wiggling now and then while `on` (a reward waiting to be claimed), so the eye finds it; off puts it
-- back at its own rotation. Rotation, because layouts own Position and scaling re-fits text.
function UiMotion.Wiggle(target: GuiObject, on: boolean)
	local rest = wiggling[target]
	if on and not rest then
		wiggling[target] = target.Rotation
		if not wiggleStep then
			wiggleStep = RunService.Heartbeat:Connect(stepWiggles)
		end
	elseif not on and rest then
		wiggling[target] = nil
		target.Rotation = rest
	end
end

-- A reward icon that can be claimed now: it wiggles with the rest and swells gently, until `on` is false.
function UiMotion.Excite(target: GuiObject, on: boolean)
	UiMotion.Wiggle(target, on)
	local swell = excited[target]
	if on and not swell then
		excited[target] = UiMotion.Breathe(target)
	elseif not on and swell then
		swell:Cancel()
		excited[target] = nil
		scaleOf(target).Scale = 1
	end
end

-- Ticks a number label up from zero to `target`, after `delay` seconds.
function UiMotion.CountUp(label: TextLabel, target: number, delay: number?)
	local value = Instance.new("NumberValue")
	value.Value = 0
	label.Text = "0"
	value.Changed:Connect(function(current: number)
		label.Text = Format.Comma(math.floor(current + 0.5))
	end)
	task.delay(delay or 0, function()
		local info = TweenInfo.new(COUNT_SECONDS, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		local count = TweenService:Create(value, info, { Value = target })
		count.Completed:Once(function()
			label.Text = Format.Comma(target)
			value:Destroy()
		end)
		count:Play()
	end)
end

-- Moves a bar mask (UIGradient Offset) smoothly instead of snapping.
function UiMotion.Fill(mask: UIGradient, offset: Vector2, seconds: number?)
	tween(mask, seconds or 0.2, { Offset = offset })
end

return UiMotion
