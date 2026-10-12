--!strict
export type ActiveEntry = { name: string, source: string, started: number }

type Aggregate = { name: string, source: string, count: number }

local SfxDebugOverlay = {}

function SfxDebugOverlay.Create(playerGui: Instance): (ScreenGui, TextLabel)
	local gui = Instance.new("ScreenGui")
	gui.Name = "SoundDebugOverlay"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 9999
	gui.Enabled = false

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.AnchorPoint = Vector2.new(0, 0.5)
	frame.Position = UDim2.fromScale(0.01, 0.5)
	frame.Size = UDim2.fromOffset(280, 220)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = Color3.fromRGB(12, 12, 16)
	frame.BackgroundTransparency = 0.25
	frame.BorderSizePixel = 0
	frame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.Parent = frame

	local label = Instance.new("TextLabel")
	label.Name = "List"
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 1, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.Font = Enum.Font.Code
	label.TextSize = 14
	label.TextColor3 = Color3.fromRGB(235, 235, 245)
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.RichText = true
	label.Text = ""
	label.Parent = frame

	gui.Parent = playerGui
	return gui, label
end

-- One-shots are aggregated by name + source, so three ButtonClicks read as "x3".
function SfxDebugOverlay.BuildText(
	music: string?,
	ambience: { [string]: boolean },
	active: { [Sound]: ActiveEntry }
): string
	local lines = { "<b>\u{266A} SOUND DEBUG</b>  <font color='#888888'>(F9)</font>" }

	if music then
		table.insert(lines, ("<font color='#7FD4FF'>\u{266A} music:</font> %s"):format(music))
	else
		table.insert(lines, "<font color='#666666'>\u{266A} music: (off)</font>")
	end

	for name in pairs(ambience) do
		table.insert(lines, ("<font color='#9AE6B4'>~ ambience:</font> %s"):format(name))
	end

	local aggregates: { [string]: Aggregate } = {}
	local order: { string } = {}
	for _, entry in pairs(active) do
		local key = entry.name .. " / " .. entry.source
		local aggregate = aggregates[key]
		if not aggregate then
			aggregate = { name = entry.name, source = entry.source, count = 0 }
			aggregates[key] = aggregate
			table.insert(order, key)
		end
		aggregate.count += 1
	end
	if #order == 0 then
		table.insert(lines, "<font color='#666666'>\u{25B6} sfx: (none)</font>")
	else
		for _, key in ipairs(order) do
			local aggregate = aggregates[key]
			local suffix = (aggregate.count > 1) and (" <font color='#FFD479'>x" .. aggregate.count .. "</font>") or ""
			table.insert(
				lines,
				("<font color='#FFB86C'>\u{25B6}</font> %s <font color='#888888'>(%s)</font>%s"):format(
					aggregate.name,
					aggregate.source,
					suffix
				)
			)
		end
	end

	return table.concat(lines, "\n")
end

return SfxDebugOverlay
