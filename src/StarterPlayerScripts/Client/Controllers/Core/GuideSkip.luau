--!strict
-- The tutorial's SKIP TUTORIAL button, authored as `skip_button` (with `skip_text`) in a guide's ScreenGui. A first
-- press only arms it, so a stray tap never throws the tutorial away; a second within ARM_SECONDS skips.
local GuiService = game:GetService("GuiService")

local ARM_SECONDS = 3
local REST_TEXT = "SKIP TUTORIAL"
local ARMED_TEXT = "TAP AGAIN TO SKIP"
-- Pixels between Roblox's top bar and the button.
local TOP_GAP = 8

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
	local button = screen:FindFirstChild("skip_button")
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

-- Shows the button just under Roblox's top bar, or hides it.
function GuideSkip.Show(skip: Skip, shown: boolean)
	if shown and not skip.button.Visible then
		rest(skip)
		local position = skip.button.Position
		skip.button.Position = UDim2.new(position.X.Scale, position.X.Offset, 0, GuiService.TopbarInset.Max.Y + TOP_GAP)
	end
	skip.button.Visible = shown
end

return GuideSkip
