--!strict
--[[
	Panel motion, list motion and the modal backdrop. A library with no Init/Start:
	HUDController drives it, UITweenController delegates to it, and callers require it
	with require(script.Parent:WaitForChild("UIAnim")).

	Every scale animation is relative to the object's authored scale, published as the
	`UIAnimBaseScale` attribute. Every panel carries a token that each open/close bumps,
	so a stale close completion can't hide a panel that was reopened mid-close.
]]

local TweenService = game:GetService("TweenService")

local parts = script.Parent:WaitForChild("UIAnimParts")
local Motion = require(parts:WaitForChild("Motion"))
local Backdrop = require(parts:WaitForChild("Backdrop"))
local Stagger = require(parts:WaitForChild("Stagger"))
local Fade = require(parts:WaitForChild("Fade"))
local Swap = require(parts:WaitForChild("Swap"))
local Emphasis = require(parts:WaitForChild("Emphasis"))

local OPEN_TIME = 0.34
local CLOSE_TIME = 0.24
local START_SCALE = 0.93
-- Not 0: a shrink to nothing reads as a glitch.
local EXIT_SCALE = 0.95
local RISE = 20
local FALL = 16
local SHAKE_AMPLITUDE = 10

-- One ease for both scale and position on purpose: two curve families on one object
-- finish together but trace different paths, which reads as a wobble.
local OPEN_EASE = TweenInfo.new(OPEN_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local CLOSE_EASE = TweenInfo.new(CLOSE_TIME, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
-- A CanvasGroup fading on Quart/In stays opaque until the last frames; Sine spreads it.
local CLOSE_FADE_EASE = TweenInfo.new(CLOSE_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.In)

export type StaggerOptions = Stagger.StaggerOptions

export type OpenOptions = {
	stagger: boolean?,
	backdrop: boolean?,
}

type State = {
	home: UDim2,
	scale: UIScale,
	base: number,
	token: number,
}

local UIAnim = {}

UIAnim.CHROME_ATTRIBUTE = "UIAnimChrome"

UIAnim.SetReducedMotion = Motion.SetReduced
UIAnim.IsReducedMotion = Motion.IsReduced
UIAnim.EnsureScale = Motion.ScaleOf
UIAnim.Stagger = Stagger.Run
UIAnim.SettleStagger = Stagger.Settle
UIAnim.Fade = Fade.Fade
UIAnim.ForgetFade = Fade.Forget
UIAnim.Show = Swap.Show
UIAnim.Hide = Swap.Hide
UIAnim.Swap = Swap.Swap
UIAnim.Pulse = Emphasis.Pulse
UIAnim.Stamp = Emphasis.Stamp
UIAnim.Hold = Emphasis.Hold

-- The backdrop is ref-counted on this set: blur and dim are up exactly while it is non-empty.
local openFrames: { [GuiObject]: boolean } = {}
local states: { [GuiObject]: State } = {}
local shakeTokens: { [GuiObject]: number } = {}
local panelListeners: { (boolean) -> () } = {}
local anyPanelOpen = false

local function anyOpen(): boolean
	return next(openFrames) ~= nil
end

local function notifyPanelState()
	local now = anyOpen()
	if now == anyPanelOpen then return end
	anyPanelOpen = now
	for _, fn in ipairs(panelListeners) do
		task.spawn(fn, now)
	end
end

local function stateFor(frame: GuiObject): State
	local existing = states[frame]
	if existing then return existing end

	local uiScale, base = Motion.ScaleOf(frame)

	local st: State = {
		home = frame.Position,
		scale = uiScale,
		base = base,
		token = 0,
	}
	states[frame] = st

	-- Something hid the frame without Close(): without this the blur and dim would stay
	-- over the game with nothing behind them. Our own Close clears openFrames before it
	-- hides, so it never trips this.
	frame:GetPropertyChangedSignal("Visible"):Connect(function()
		if frame.Visible then return end
		if not openFrames[frame] then return end
		openFrames[frame] = nil
		st.token += 1
		frame:SetAttribute("UIAnimClosing", nil)
		st.scale.Scale = st.base
		frame.Position = st.home
		if not anyOpen() then
			Backdrop.Set(false)
		end
		notifyPanelState()
	end)

	return st
end

local function screenOrder(frame: GuiObject): number?
	local node: Instance? = frame
	while node do
		if node:IsA("ScreenGui") then
			return (node :: ScreenGui).DisplayOrder
		end
		node = node.Parent
	end
	return nil
end

local function restAt(frame: GuiObject, st: State)
	st.scale.Scale = st.base
	frame.Position = st.home
end

function UIAnim.SuspendBackdrop(): () -> ()
	return Backdrop.Suspend(anyOpen)
end

function UIAnim.BaseScale(obj: GuiObject?): number
	if not (obj and obj:IsA("GuiObject")) then return 1 end
	local existing = obj:GetAttribute("UIAnimBaseScale")
	if typeof(existing) == "number" then return existing end
	local scale = obj:FindFirstChildWhichIsA("UIScale")
	return scale and scale.Scale or 1
end

-- Listeners are called immediately with the current state so a late starter can't miss an edge.
function UIAnim.OnPanelsOpenChanged(fn: (boolean) -> ())
	table.insert(panelListeners, fn)
	task.spawn(fn, anyPanelOpen)
end

function UIAnim.AnyPanelOpen(): boolean
	return anyPanelOpen
end

-- Binds a piece of HUD chrome to `shouldShow` and stands it down while any menu is up.
-- Returns the refresh to call when the controller's own half of the condition changes.
function UIAnim.Chrome(obj: GuiObject?, shouldShow: () -> boolean): () -> ()
	if obj then
		obj:SetAttribute(UIAnim.CHROME_ATTRIBUTE, true)
	end
	local function refresh()
		if not (obj and obj.Parent) then return end
		if shouldShow() and not anyPanelOpen then
			UIAnim.Show(obj)
		else
			UIAnim.Hide(obj)
		end
	end
	UIAnim.OnPanelsOpenChanged(refresh)
	return refresh
end

-- Captures the resting position before anything moves the panel. Open() registers on
-- demand, but a home read mid-animation would shift the panel permanently.
function UIAnim.Register(frame: GuiObject?)
	if not (frame and frame:IsA("GuiObject")) then return end
	stateFor(frame)
end

function UIAnim.NoStagger(frame: GuiObject?)
	if not (frame and frame:IsA("GuiObject")) then return end
	frame:SetAttribute("UIAnimNoStagger", true)
end

function UIAnim.IsClosing(frame: GuiObject?): boolean
	if not (frame and frame:IsA("GuiObject")) then return false end
	return frame:GetAttribute("UIAnimClosing") == true
end

function UIAnim.IsOpen(frame: GuiObject?): boolean
	if not (frame and frame:IsA("GuiObject")) then return false end
	return frame.Visible and not UIAnim.IsClosing(frame)
end

function UIAnim.Open(frame: GuiObject?, opts: OpenOptions?)
	if not (frame and frame:IsA("GuiObject")) then return end
	local st = stateFor(frame)
	st.token += 1

	openFrames[frame] = true
	frame:SetAttribute("UIAnimClosing", nil)

	local o: OpenOptions = opts or {}

	if Motion.IsReduced() then
		restAt(frame, st)
		frame.Visible = true
		if frame:IsA("CanvasGroup") then
			(frame :: CanvasGroup).GroupTransparency = 0
		end
		if o.backdrop ~= false then
			Backdrop.Set(true, screenOrder(frame))
		end
		notifyPanelState()
		return
	end

	st.scale.Scale = st.base * START_SCALE
	frame.Position = st.home + UDim2.fromOffset(0, RISE)
	frame.Visible = true

	TweenService:Create(st.scale, OPEN_EASE, { Scale = st.base }):Play()
	TweenService:Create(frame, OPEN_EASE, { Position = st.home }):Play()
	if frame:IsA("CanvasGroup") then
		local cg = frame :: CanvasGroup
		cg.GroupTransparency = 1
		TweenService:Create(cg, OPEN_EASE, { GroupTransparency = 0 }):Play()
	end

	if o.stagger ~= false then
		-- Deferred: some panels rebuild their list in a (deferred) Visible handler, and
		-- cascading now would shrink the cards about to be destroyed instead of their
		-- replacements.
		local myToken = st.token
		task.defer(function()
			if st.token ~= myToken or not openFrames[frame] then return end
			Stagger.Run(Stagger.TargetOf(frame))
		end)
	end

	if o.backdrop ~= false then
		Backdrop.Set(true, screenOrder(frame))
	end

	notifyPanelState()
end

function UIAnim.Close(frame: GuiObject?, onDone: (() -> ())?)
	if not (frame and frame:IsA("GuiObject")) then return end
	if not frame.Visible then
		openFrames[frame] = nil
		notifyPanelState()
		if onDone then onDone() end
		return
	end
	if UIAnim.IsClosing(frame) then return end

	local st = stateFor(frame)
	st.token += 1
	local myToken = st.token

	openFrames[frame] = nil
	frame:SetAttribute("UIAnimClosing", true)

	Stagger.Settle(Stagger.TargetOf(frame))

	if Motion.IsReduced() then
		frame.Visible = false
		frame:SetAttribute("UIAnimClosing", nil)
		restAt(frame, st)
		if not anyOpen() then
			Backdrop.Set(false)
		end
		notifyPanelState()
		if onDone then onDone() end
		return
	end

	local scaleTween = TweenService:Create(st.scale, CLOSE_EASE, { Scale = st.base * EXIT_SCALE })
	TweenService:Create(frame, CLOSE_EASE, { Position = st.home + UDim2.fromOffset(0, FALL) }):Play()
	if frame:IsA("CanvasGroup") then
		TweenService:Create(frame :: CanvasGroup, CLOSE_FADE_EASE, { GroupTransparency = 1 }):Play()
	end
	scaleTween:Play()

	scaleTween.Completed:Once(function()
		if st.token ~= myToken then return end
		frame.Visible = false
		frame:SetAttribute("UIAnimClosing", nil)
		restAt(frame, st)
		if frame:IsA("CanvasGroup") then
			(frame :: CanvasGroup).GroupTransparency = 0
		end
		if onDone then onDone() end
	end)

	-- Callers swapping panels Open the new one before Closing the old, so the blur
	-- never flickers between the two.
	if not anyOpen() then
		Backdrop.Set(false)
	end

	-- Fires as the close starts so the HUD rails are already on their way back in.
	notifyPanelState()
end

function UIAnim.Snap(frame: GuiObject?)
	if not (frame and frame:IsA("GuiObject")) then return end
	local st = stateFor(frame)
	st.token += 1
	openFrames[frame] = nil
	frame:SetAttribute("UIAnimClosing", nil)
	Stagger.Settle(Stagger.TargetOf(frame))
	frame.Visible = false
	restAt(frame, st)
	if not anyOpen() and Backdrop.IsOn() then
		Backdrop.Set(false)
	end
	notifyPanelState()
end

function UIAnim.SwitchTo(outFrame: GuiObject?, inFrame: GuiObject?)
	if outFrame and outFrame:IsA("GuiObject") and outFrame ~= inFrame then
		Stagger.Settle(outFrame)
		outFrame.Visible = false
	end
	if not (inFrame and inFrame:IsA("GuiObject")) then return end
	inFrame.Visible = true
	Stagger.Run(inFrame, { delay = 0 })
end

-- Runs on Position, so never call it on something a layout manages.
function UIAnim.Shake(obj: GuiObject?, amplitude: number?)
	if not (obj and obj:IsA("GuiObject")) then return end

	local token = (shakeTokens[obj] or 0) + 1
	shakeTokens[obj] = token

	-- A shake already running owns the true home; re-reading Position mid-shake would
	-- bake the offset in.
	local home: UDim2
	local existing = states[obj]
	if existing and token > 1 then
		home = existing.home
	else
		home = obj.Position
		if not existing then
			stateFor(obj).home = home
		end
	end

	if Motion.IsReduced() then
		obj.Position = home
		return
	end

	local amp = amplitude or SHAKE_AMPLITUDE
	local steps = { amp, -amp * 0.7, amp * 0.4, 0 }
	task.spawn(function()
		for _, offset in ipairs(steps) do
			if shakeTokens[obj] ~= token or not obj.Parent then return end
			local tween = TweenService:Create(obj, TweenInfo.new(0.055, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Position = home + UDim2.fromOffset(offset, 0) })
			tween:Play()
			tween.Completed:Wait()
		end
		if shakeTokens[obj] == token and obj.Parent then
			obj.Position = home
		end
	end)
end

return UIAnim
