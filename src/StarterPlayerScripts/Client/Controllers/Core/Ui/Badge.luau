--!strict
-- The notification circles: an authored `badge` frame (with a `badge_text` label) on a button, tab or card, green
-- where a reward waits and red otherwise (the look is authored), showing how many things wait behind it.
-- Set(badge, count) is all a panel calls; the badge pops in, bumps when the count grows and gently breathes and
-- wiggles while it is up, so it never goes unnoticed.
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local TEXT_NAME = "badge_text"
local MAX_SHOWN = 9
local POP_IN = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local BUMP_SCALE = 1.35
local BUMP = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local BREATHE_AMOUNT = 0.07
local BREATHE_SPEED = 3.2
-- Every few seconds a quick side-to-side shake, staggered per badge so a row of them never moves in step.
local WIGGLE_EVERY = 4
local WIGGLE_SECONDS = 0.45
local WIGGLE_DEGREES = 14
local WIGGLE_SHAKES = 3

type State = { scale: UIScale, count: number, phase: number, rest: number, tween: Tween? }

local Badge = {}

-- Strong, so a badge's rest rotation is never re-read mid-wiggle; entries go once the badge leaves the game.
local states: { [GuiObject]: State } = {}
local stepper: RBXScriptConnection? = nil

local function stateOf(badge: GuiObject): State
	local state = states[badge]
	if state then
		return state
	end
	local scale = badge:FindFirstChildOfClass("UIScale")
	if not scale then
		local made = Instance.new("UIScale")
		made.Parent = badge
		scale = made
	end
	assert(scale)
	local phase = math.random() * WIGGLE_EVERY
	local made: State = { scale = scale, count = 0, phase = phase, rest = badge.Rotation, tween = nil }
	states[badge] = made
	return made
end

local function step()
	local now = os.clock()
	local any = false
	for badge, state in states do
		if not badge.Parent then
			states[badge] = nil
			continue
		end
		if not badge.Visible then
			continue
		end
		any = true
		if state.tween then
			continue
		end
		state.scale.Scale = 1 + BREATHE_AMOUNT * math.sin((now + state.phase) * BREATHE_SPEED)
		local cycle = (now + state.phase) % WIGGLE_EVERY
		local wiggle = if cycle < WIGGLE_SECONDS
			then math.sin(cycle / WIGGLE_SECONDS * math.pi * 2 * WIGGLE_SHAKES) * WIGGLE_DEGREES * (1 - cycle / WIGGLE_SECONDS)
			else 0
		badge.Rotation = state.rest + wiggle
	end
	if not any and stepper then
		stepper:Disconnect()
		stepper = nil
	end
end

local function animate(state: State, from: number, info: TweenInfo)
	if state.tween then
		state.tween:Cancel()
	end
	state.scale.Scale = from
	local tween = TweenService:Create(state.scale, info, { Scale = 1 })
	state.tween = tween
	tween.Completed:Connect(function()
		if state.tween == tween then
			state.tween = nil
		end
	end)
	tween:Play()
end

-- Shows `count` on `badge` (0 hides it), or `text` in place of the number. Popping in or growing returns true, so the
-- caller can play a sound.
function Badge.Set(badge: GuiObject?, count: number, text: string?): boolean
	if not badge then
		return false
	end
	local state = stateOf(badge)
	local shown = math.max(0, math.floor(count))
	local was = state.count
	state.count = shown
	local label = badge:FindFirstChild(TEXT_NAME)
	if label and label:IsA("TextLabel") then
		label.Text = if text then text elseif shown > MAX_SHOWN then `{MAX_SHOWN}+` else tostring(shown)
	end
	if shown == 0 then
		badge.Visible = false
		badge.Rotation = state.rest
		return false
	end
	local appeared = not badge.Visible or was == 0
	badge.Visible = true
	if appeared then
		animate(state, 0, POP_IN)
	elseif shown > was then
		animate(state, BUMP_SCALE, BUMP)
	end
	if not stepper then
		stepper = RunService.Heartbeat:Connect(step)
	end
	return appeared or shown > was
end

return Badge
