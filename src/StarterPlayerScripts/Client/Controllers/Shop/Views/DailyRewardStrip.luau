--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RewardsConfig = require(ReplicatedStorage.Shared.Config.Progression.RewardsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Ui.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.Ui.UiTheme)

local Colors = UiTheme.Colors

local STRIP_HEIGHT = 104
local CLAIM_WIDTH = 124
local TILE_GAP = 6

export type Strip = {
	root: Frame,
	Update: (status: { [string]: any }) -> (),
	-- Seconds until the next claim, counted down locally from the last update.
	SecondsLeft: () -> number,
	Tick: () -> (),
}

local DailyRewardStrip = {}

DailyRewardStrip.Height = STRIP_HEIGHT

local function makeTile(parent: Instance, index: number, day: RewardsConfig.Day): Frame
	local tile = UiTheme.Frame(parent, UDim2.new(1 / #RewardsConfig.Daily.Days, -TILE_GAP, 1, 0), nil, Colors.Ink, `Day{index}`)
	tile.LayoutOrder = index
	UiTheme.Corner(tile, UiTheme.SmallRadius)
	UiTheme.Stroke(tile, Colors.Stroke, 1.5, 0.4)
	UiTheme.Label(tile, {
		name = "Day",
		text = `Day {index}`,
		size = UDim2.new(1, -6, 0, 18),
		position = UDim2.fromOffset(3, 4),
		textSize = 13,
		color = Colors.Accent,
	})
	UiTheme.Label(tile, {
		name = "Reward",
		text = day.blurb or day.text,
		size = UDim2.new(1, -6, 1, -26),
		position = UDim2.fromOffset(3, 22),
		textSize = 12,
		font = UiTheme.BodyFont,
		wrap = true,
	})
	return tile
end

function DailyRewardStrip.Build(parent: Instance, onClaim: () -> ()): Strip
	local root = UiTheme.Frame(parent, UDim2.new(1, 0, 0, STRIP_HEIGHT), UDim2.new(0, 0, 1, -STRIP_HEIGHT), nil, "Daily")
	root.BackgroundTransparency = 1

	UiTheme.Label(root, {
		name = "Heading",
		text = "Daily rewards",
		size = UDim2.new(1, -CLAIM_WIDTH, 0, 20),
		textSize = 15,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
		align = Enum.TextXAlignment.Left,
	})
	local days = UiTheme.Frame(root, UDim2.new(1, -CLAIM_WIDTH - 8, 1, -24), UDim2.fromOffset(0, 24), nil, "Days")
	days.BackgroundTransparency = 1
	UiTheme.New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, TILE_GAP),
	}, days)
	local tiles: { Frame } = {}
	for index, day in RewardsConfig.Daily.Days do
		tiles[index] = makeTile(days, index, day)
	end

	local claim = UiTheme.Button(root, {
		name = "Claim",
		text = "...",
		size = UDim2.new(0, CLAIM_WIDTH, 1, -24),
		position = UDim2.new(1, 0, 0, 24),
		anchor = Vector2.new(1, 0),
		textSize = 15,
		onClick = onClaim,
	})

	local status: { [string]: any }? = nil
	local receivedAt = os.clock()

	local function secondsLeft(): number
		local left = if status then tonumber(status.secondsLeft) or 0 else 0
		return math.max(0, left - (os.clock() - receivedAt))
	end

	local function tick()
		if not status then
			UiTheme.SetButton(claim, "...", Colors.Neutral, false)
		elseif status.canClaim == true then
			UiTheme.SetButton(claim, `Claim Day {status.day}!`, Colors.Good, true)
		else
			UiTheme.SetButton(claim, `Next in\n{Format.ClockLong(secondsLeft())}`, Colors.Neutral, false)
		end
	end

	local function update(data: { [string]: any })
		status = data
		receivedAt = os.clock()
		local claimed = tonumber(data.claimed) or 0
		local current = tonumber(data.day) or 1
		for index, tile in tiles do
			local isClaimed = index <= claimed
			local isNext = index == current and not isClaimed
			tile.BackgroundColor3 = if isClaimed then Colors.Good elseif isNext then Colors.PanelLight else Colors.Ink
			local stroke = tile:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke.Color = if isNext then Colors.Accent else Colors.Stroke
				stroke.Transparency = if isNext then 0 else 0.4
			end
			local label = tile:FindFirstChild("Day")
			if label and label:IsA("TextLabel") then
				label.Text = if isClaimed then `Day {index} ✓` else `Day {index}`
			end
		end
		tick()
	end

	tick()
	return { root = root, Update = update, SecondsLeft = secondsLeft, Tick = tick }
end

return DailyRewardStrip
