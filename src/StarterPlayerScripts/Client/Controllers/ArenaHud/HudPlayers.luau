--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudScale = require(script.Parent.HudScale)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWidgets = require(script.Parent.HudWidgets)

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette
local Radius = HudStyle.Radius
local Top = HudStyle.Top

local HudPlayers = {}

local playerList: Frame? = nil
local chips: { [number]: HudTypes.Chip } = {}
local chipKeys: { HudTypes.ChipKey } = {}

local function buildChip(parent: Frame, row: HudTypes.TankRow, order: number): HudTypes.Chip
	local size = UDim2.fromOffset(Top.ChipSize.X, Top.ChipSize.Y)
	local frame = HudWidgets.Panel(parent, `Chip_{row.userId}`, size, nil, Palette.Panel, Radius.Cell)
	frame.LayoutOrder = order
	local stroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	local marker = UiTheme.Frame(frame, UDim2.fromOffset(22, 22), UDim2.fromOffset(7, 8), row.color, "Marker")
	UiTheme.Corner(marker, if row.team > 0 then UDim.new(0, 6) else Radius.Round)
	UiTheme.Stroke(marker, Palette.Black, 1.5, 0.4)
	local team = UiTheme.Label(marker, {
		text = if row.team > 0 then tostring(row.team) else "",
		textSize = 13,
		font = UiTheme.TitleFont,
	})
	HudWidgets.TextStroke(team, 1, 0.5)
	local name = UiTheme.Label(frame, {
		text = row.name,
		size = UDim2.new(1, -42, 0, 18),
		position = UDim2.fromOffset(35, 3),
		textSize = 13,
		align = Enum.TextXAlignment.Left,
	})
	local bar = UiTheme.Bar(frame, Palette.Health, UDim2.new(1, -44, 0, 7), UDim2.fromOffset(35, 24))
	bar.label.Visible = false
	return {
		root = frame,
		name = name,
		bar = bar,
		marker = marker,
		stroke = stroke,
		health = -1,
		alive = true,
		active = false,
		me = false,
		painted = false,
	}
end

local function chipsMatch(rows: { HudTypes.TankRow }): boolean
	if #rows ~= #chipKeys then
		return false
	end
	for index, row in rows do
		local key = chipKeys[index]
		if key.userId ~= row.userId or key.team ~= row.team or key.name ~= row.name then
			return false
		end
	end
	return true
end

function HudPlayers.Build(host: Frame)
	local rows = math.ceil(4 / Top.ChipColumns)
	local size = Vector2.new(Top.ChipsWidth, rows * Top.ChipSize.Y + (rows - 1) * Top.ChipGap)
	local frame = HudScale.Holder(host, "Players", size, UDim2.fromOffset(HudStyle.Edge + 4, 6), Vector2.zero, "top")
	UiTheme.New("UIGridLayout", {
		CellSize = UDim2.fromOffset(Top.ChipSize.X, Top.ChipSize.Y),
		CellPadding = UDim2.fromOffset(Top.ChipGap, Top.ChipGap),
		FillDirectionMaxCells = Top.ChipColumns,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, frame)
	playerList = frame
end

function HudPlayers.Clear()
	table.clear(chipKeys)
	for _, chip in chips do
		chip.root:Destroy()
	end
	table.clear(chips)
end

function HudPlayers.Sync(rows: { HudTypes.TankRow })
	local list = playerList
	if not list or chipsMatch(rows) then
		return
	end
	HudPlayers.Clear()
	for order, row in rows do
		chips[row.userId] = buildChip(list, row, order)
		table.insert(chipKeys, { userId = row.userId, team = row.team, name = row.name })
	end
end

function HudPlayers.Paint(rows: { HudTypes.TankRow }, meUserId: number)
	for _, row in rows do
		local chip = chips[row.userId]
		if not chip then
			continue
		end
		local active = row.alive and row.userId == HudState.activeUserId
		local me = row.userId == meUserId
		local same = chip.health == row.health and chip.alive == row.alive and chip.active == active and chip.me == me
		if chip.painted and same then
			continue
		end
		chip.painted, chip.health, chip.alive, chip.active, chip.me = true, row.health, row.alive, active, me
		local fraction = math.clamp(row.health / math.max(1, row.maxHealth), 0, 1)
		chip.bar.fill.BackgroundColor3 = HudWidgets.HealthColor(fraction)
		UiTheme.SetBar(chip.bar, if row.alive then fraction else 0)
		chip.name.Text = if row.alive then row.name else `✖ {row.name}`
		chip.name.TextColor3 = if me then Colors.Accent else Colors.Text
		chip.name.TextTransparency = if row.alive then 0 else 0.5
		chip.root.BackgroundTransparency = if row.alive then 0 else 0.5
		chip.root.BackgroundColor3 = if active then Colors.PanelLight else Palette.Panel
		chip.marker.BackgroundTransparency = if row.alive then 0 else 0.6
		chip.stroke.Color = if active then Colors.Accent else Palette.Black
		chip.stroke.Thickness = if active then 2.5 else 2
		chip.stroke.Transparency = if active then 0 else 0.35
	end
end

return HudPlayers
