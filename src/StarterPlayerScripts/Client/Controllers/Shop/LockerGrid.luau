--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

export type Entry = {
	id: string,
	name: string,
	description: string,
	tier: string,
	tierColor: Color3,
	free: boolean,
	owned: boolean,
	equipped: boolean,
	preview: (frame: Frame) -> (),
}

export type Actions = { equip: (id: string) -> (), shop: () -> () }

local CELL_SIZE = UDim2.fromOffset(128, 206)
local PREVIEW_HEIGHT = 70
local FIREBALL_FALLBACK = Color3.fromRGB(255, 150, 60)
local RING_FALLBACK = Color3.fromRGB(255, 226, 120)

local Colors = UiTheme.Colors

local LockerGrid = {}

local function block(parent: Instance, color: Color3, size: UDim2, position: UDim2, round: boolean?): Frame
	local frame = UiTheme.Frame(parent, size, position, color)
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	if round then
		UiTheme.Corner(frame, UDim.new(0.5, 0))
	end
	return frame
end

function LockerGrid.SkinPreview(scheme: SkinConfig.Scheme): (frame: Frame) -> ()
	return function(frame: Frame)
		local barrel = block(frame, scheme.barrel, UDim2.fromOffset(38, 7), UDim2.new(0.5, 22, 0.5, -12))
		barrel.Rotation = -28
		block(frame, scheme.muzzle, UDim2.fromOffset(8, 10), UDim2.new(0.5, 38, 0.5, -21)).Rotation = -28
		block(frame, scheme.turret, UDim2.fromOffset(30, 26), UDim2.new(0.5, 0, 0.5, -8), true)
		block(frame, scheme.hull, UDim2.fromOffset(66, 16), UDim2.new(0.5, 0, 0.5, 8), true)
		block(frame, scheme.accent, UDim2.fromOffset(50, 3), UDim2.new(0.5, 0, 0.5, 6))
		block(frame, scheme.tread, UDim2.fromOffset(74, 14), UDim2.new(0.5, 0, 0.5, 22), true)
		for index = -1, 1 do
			block(frame, scheme.wheel, UDim2.fromOffset(10, 10), UDim2.new(0.5, index * 22, 0.5, 22), true)
		end
	end
end

function LockerGrid.BlastPreview(explosion: ExplosionConfig.Explosion): (frame: Frame) -> ()
	local palette = explosion.palette
	return function(frame: Frame)
		local fireball = if palette then palette.fireball else FIREBALL_FALLBACK
		local ball = block(frame, fireball, UDim2.fromOffset(44, 44), UDim2.fromScale(0.5, 0.5), true)
		UiTheme.Stroke(ball, if palette then palette.ring else RING_FALLBACK, 3)
		if palette then
			for index, color in palette.sparks do
				local angle = index / #palette.sparks * math.pi * 2
				local spot = UDim2.new(0.5, math.cos(angle) * 36, 0.5, math.sin(angle) * 26)
				block(frame, color, UDim2.fromOffset(7, 7), spot, true)
			end
		end
		local glyph = UiTheme.Label(frame, {
			text = explosion.glyphs[1] or "",
			size = UDim2.fromOffset(40, 40),
			position = UDim2.fromScale(0.5, 0.5),
			anchor = Vector2.new(0.5, 0.5),
			textSize = 26,
			color = explosion.glyphColors[1] or Colors.Text,
		})
		glyph.ZIndex = 2
	end
end

function LockerGrid.Build(parent: Instance, position: UDim2, size: UDim2): ScrollingFrame
	local scroller = UiTheme.List(parent, 8, position, size)
	local list = scroller:FindFirstChildOfClass("UIListLayout")
	if list then
		list:Destroy()
	end
	UiTheme.New("UIGridLayout", {
		CellSize = CELL_SIZE,
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	}, scroller)
	scroller.Visible = false
	return scroller
end

local function actionFor(entry: Entry, actions: Actions): (string, Color3, (() -> ())?)
	if entry.equipped then
		return "Equipped", Colors.Good, nil
	elseif entry.owned then
		return "Equip", Colors.Blue, function()
			actions.equip(entry.id)
		end
	elseif not entry.free then
		return "Get in shop", Colors.Accent, actions.shop
	end
	return "Locked", Colors.Neutral, nil
end

local function card(grid: ScrollingFrame, entry: Entry, order: number, actions: Actions)
	local root = UiTheme.Frame(grid, CELL_SIZE, nil, Colors.Ink, entry.id)
	root.BackgroundTransparency = 0.35
	root.LayoutOrder = order
	UiTheme.Corner(root)
	UiTheme.Stroke(root, if entry.equipped then Colors.Good else entry.tierColor, if entry.equipped then 3 else 1.5)

	local preview = UiTheme.Frame(root, UDim2.new(1, -12, 0, PREVIEW_HEIGHT), UDim2.fromOffset(6, 6), Colors.PanelLight)
	preview.ClipsDescendants = true
	UiTheme.Corner(preview, UiTheme.SmallRadius)
	entry.preview(preview)
	if not entry.owned then
		local shade = UiTheme.Frame(preview, UDim2.fromScale(1, 1), nil, Colors.Ink)
		shade.BackgroundTransparency = 0.45
		shade.ZIndex = 3
		UiTheme.Label(shade, { text = "🔒", size = UDim2.fromScale(1, 1), textSize = 24 }).ZIndex = 4
	end

	UiTheme.Label(root, {
		text = entry.name,
		size = UDim2.new(1, -12, 0, 20),
		position = UDim2.fromOffset(6, PREVIEW_HEIGHT + 10),
		textSize = 15,
	})
	UiTheme.Label(root, {
		text = `{entry.tier} · {if entry.free then "Free" else "Paid"}`,
		size = UDim2.new(1, -12, 0, 16),
		position = UDim2.fromOffset(6, PREVIEW_HEIGHT + 30),
		textSize = 12,
		color = entry.tierColor,
	})
	UiTheme.Label(root, {
		text = entry.description,
		size = UDim2.new(1, -12, 0, 42),
		position = UDim2.fromOffset(6, PREVIEW_HEIGHT + 47),
		textSize = 11,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		wrap = true,
		valign = Enum.TextYAlignment.Top,
	})

	local text, color, onClick = actionFor(entry, actions)
	local button = UiTheme.Button(root, {
		text = text,
		color = color,
		size = UDim2.new(1, -12, 0, 32),
		position = UDim2.new(0.5, 0, 1, -6),
		anchor = Vector2.new(0.5, 1),
		textSize = 14,
		onClick = onClick,
	})
	UiTheme.SetButton(button, text, color, onClick ~= nil)
end

function LockerGrid.Render(grid: ScrollingFrame, entries: { Entry }, actions: Actions)
	UiTheme.ClearChildren(grid)
	for order, entry in entries do
		card(grid, entry, order, actions)
	end
end

return LockerGrid
