--!strict
-- The tutorial's SKIP TUTORIAL button, authored as `skip_button` (with `skip_text`) in a guide's ScreenGui. A first
-- press only arms it, so a stray tap never throws the tutorial away; a second within ARM_SECONDS skips.
local ARM_SECONDS = 3
local REST_TEXT = "SKIP TUTORIAL"
local ARMED_TEXT = "TAP AGAIN TO SKIP"
-- Space between a followed hint and the button, in button heights.
local FOLLOW_GAP = 0.3

export type Skip = {
	button: GuiButton,
	label: TextLabel?,
	armedAt: number,
	onSkip: () -> (),
}

local GuideSkip = {}

local function rest(skip: Skip)
	skip.armedAt = 0
	if skip.label then
		skip.label.Text = REST_TEXT
	end
end

-- The guide screen's authored button, or nil if it has none.
function GuideSkip.Bind(screen: ScreenGui, onSkip: () -> ()): Skip?
	local button = screen:FindFirstChild("skip_button", true)
	if not button or not button:IsA("GuiButton") then
		return nil
	end
	local label = button:FindFirstChild("skip_text")
	local skip: Skip = {
		button = button,
		label = if label and label:IsA("TextLabel") then label else nil,
		armedAt = 0,
		onSkip = onSkip,
	}
	button.Visible = false
	button.Activated:Connect(function()
		if os.clock() - skip.armedAt <= ARM_SECONDS then
			rest(skip)
			skip.onSkip()
			return
		end
		skip.armedAt = os.clock()
		if skip.label then
			skip.label.Text = ARMED_TEXT
		end
		task.delay(ARM_SECONDS, function()
			if skip.armedAt ~= 0 and os.clock() - skip.armedAt >= ARM_SECONDS then
				rest(skip)
			end
		end)
	end)
	return skip
end

-- The hint's drawn bounds: its labels (the STEP line above it, a long keys line below) can spill out of its own box.
local function bounds(hint: GuiObject): (number, number)
	local top = hint.AbsolutePosition.Y
	local bottom = top + hint.AbsoluteSize.Y
	for _, label in hint:GetChildren() do
		if label:IsA("TextLabel") and label.Visible and label.Text ~= "" then
			top = math.min(top, label.AbsolutePosition.Y)
			bottom = math.max(bottom, label.AbsolutePosition.Y + label.AbsoluteSize.Y)
		end
	end
	return top, bottom
end

-- For a button authored inside the hint: puts it on the side away from what the hint points at, above the hint's text
-- when `above` unless that would reach past `topLimit`, below it otherwise. Being the hint's child, it moves and pops
-- with it, so the spot is a scale of the hint's height (a UIScale pop scales both alike).
function GuideSkip.Follow(skip: Skip, hint: GuiObject, above: boolean, topLimit: number)
	local top, bottom = bounds(hint)
	local hintTop = hint.AbsolutePosition.Y
	local hintHeight = math.max(hint.AbsoluteSize.Y, 1)
	local height = skip.button.AbsoluteSize.Y
	local gap = FOLLOW_GAP * height
	if above and top - gap - height >= topLimit then
		skip.button.AnchorPoint = Vector2.new(0.5, 1)
		skip.button.Position = UDim2.fromScale(0.5, (top - gap - hintTop) / hintHeight)
	else
		skip.button.AnchorPoint = Vector2.new(0.5, 0)
		skip.button.Position = UDim2.fromScale(0.5, (bottom + gap - hintTop) / hintHeight)
	end
end

-- Shows the button, or hides it.
function GuideSkip.Show(skip: Skip, shown: boolean)
	if shown and not skip.button.Visible then
		rest(skip)
	end
	skip.button.Visible = shown
end

return GuideSkip
