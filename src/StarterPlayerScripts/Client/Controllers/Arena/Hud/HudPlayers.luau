--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudFx = require(script.Parent.HudFx)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWidgets = require(script.Parent.HudWidgets)
local AvatarPortrait = require(script.Parent.Parent:WaitForChild("View"):WaitForChild("AvatarPortrait"))

local PER_SIDE = 5
-- Cards keep their authored size up to this many a side, then shrink so a 5v5 header still fits.
local FULL_SIZE_PER_SIDE = 2
local SIDES = { "Left", "Right" }
-- The slot art is red on the left and blue on the right, so team 2 (red) takes the left side.
local TEAM_SIDE: { [number]: string } = { [2] = "Left", [1] = "Right" }
local DEAD_TRANSPARENCY = 0.5

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette

local HudPlayers = {}

local slots: { [string]: HudTypes.Slot } = {}
local slotOf: { [number]: HudTypes.Slot } = {}
local layoutKey = ""
local teamMode = false

local function meterAt(root: Instance, bar: string): HudTypes.Meter?
	return HudWidgets.Meter(HudWidgets.Find(root, `{bar}/Fill`), HudWidgets.Find(root, `{bar}/Fill/Value`))
end

local function bindSlot(header: Instance, slotName: string): HudTypes.Slot?
	local root = HudWidgets.Find(header, slotName)
	if not root then
		return nil
	end
	local portrait = HudWidgets.Find(root, "Portrait")
	local headshot = HudWidgets.Find(root, "Portrait/Headshot")
	local name = HudWidgets.Find(root, "PlayerName")
	local health = meterAt(root, "HealthBar")
	local armor = meterAt(root, "ArmorBar")
	if not portrait or not headshot or not name or not health or not armor then
		return nil
	end
	root.Visible = false
	local hit: TextButton = UiTheme.New("TextButton", {
		Name = "OpenStats",
		Text = "",
		-- X opens the scoreboard on a gamepad; a header-sized button only gets in the way of its selection.
		Selectable = false,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = root.ZIndex + 5,
	}, root)
	hit.Activated:Connect(function()
		local stats = Loader.MatchStatsController
		if stats then
			stats:Toggle()
		end
	end)
	return {
		root = root,
		size = root.Size,
		portrait = portrait,
		portraitImage = portrait.Image,
		headshot = headshot,
		name = name,
		health = health,
		armor = armor,
		pop = UiTheme.New("UIScale", { Name = "ActivePop" }, root),
		userId = nil,
		painted = "",
		lastTotal = -1,
	}
end

function HudPlayers.Bind(header: Instance)
	for _, side in SIDES do
		for index = 1, PER_SIDE do
			local name = `{side}{index}`
			slots[name] = bindSlot(header, name)
		end
	end
end

local function assign(rows: { HudTypes.TankRow }): ({ [string]: HudTypes.TankRow }, number)
	local placed: { [string]: HudTypes.TankRow } = {}
	local used: { [string]: number } = { Left = 0, Right = 0 }
	local function place(row: HudTypes.TankRow, side: string)
		if used[side] < PER_SIDE then
			used[side] += 1
			placed[`{side}{used[side]}`] = row
		end
	end
	local spare: { HudTypes.TankRow } = {}
	for _, row in rows do
		local side = if teamMode then TEAM_SIDE[row.team] else nil
		if side then
			place(row, side)
		else
			table.insert(spare, row)
		end
	end
	for _, row in spare do
		place(row, if used.Left <= used.Right then "Left" else "Right")
	end
	return placed, math.max(used.Left, used.Right)
end

local function fitCards(perSide: number)
	local shrink = math.min(1, FULL_SIZE_PER_SIDE / math.max(1, perSide))
	for _, slot in slots do
		local size = slot.size
		slot.root.Size = UDim2.new(size.X.Scale, size.X.Offset, size.Y.Scale * shrink, size.Y.Offset)
	end
end

local function rowsKey(rows: { HudTypes.TankRow }): string
	local parts = {}
	for _, row in rows do
		table.insert(parts, `{row.userId}:{row.team}:{row.name}`)
	end
	return table.concat(parts, ",")
end

function HudPlayers.Clear()
	layoutKey = ""
	table.clear(slotOf)
	for _, slot in slots do
		slot.root.Visible = false
		slot.userId = nil
		slot.painted = ""
		slot.lastTotal = -1
		slot.pop.Scale = 1
		slot.root.Rotation = 0
	end
end

function HudPlayers.Sync(rows: { HudTypes.TankRow })
	local key = rowsKey(rows)
	if key == layoutKey then
		return
	end
	HudPlayers.Clear()
	layoutKey = key
	teamMode = false
	for _, row in rows do
		teamMode = teamMode or row.team > 0
	end
	local placed, perSide = assign(rows)
	fitCards(perSide)
	for slotName, row in placed do
		local slot = slots[slotName]
		if not slot then
			continue
		end
		slot.userId = row.userId
		slot.root.Visible = true
		slot.portrait.Image = if teamMode then slot.portraitImage else HudStyle.NeutralPortrait
		AvatarPortrait.Fill(slot.headshot, row.userId, (row :: any).look)
		slotOf[row.userId] = slot
	end
end

local function paintMeter(meter: HudTypes.Meter, value: number, maxValue: number)
	HudWidgets.SetFill(meter.mask, if maxValue > 0 then value / maxValue else 0)
	HudFx.CountTo(meter.value, math.max(0, math.ceil(value)), tostring)
end

local function paintSlot(slot: HudTypes.Slot, row: HudTypes.TankRow, active: boolean, me: boolean)
	local health = if row.alive then row.health else 0
	paintMeter(slot.health, health, row.maxHealth)
	paintMeter(slot.armor, if row.alive then row.armor or 0 else 0, row.maxArmor or 0)
	slot.name.Text = if row.alive then row.name else `✖ {row.name}`
	slot.name.TextColor3 = if not teamMode then row.color elseif me then Colors.Accent else Palette.White
	local total = health + (if row.alive then row.armor or 0 else 0)
	if slot.lastTotal >= 0 and total < slot.lastTotal then
		HudFx.Wiggle(slot.root, HudStyle.Motion.CardWiggle)
		HudFx.Flash(slot.name, Palette.HealthLow, slot.name.TextColor3)
	end
	slot.lastTotal = total
	local fade = if row.alive then 0 else DEAD_TRANSPARENCY
	slot.root.ImageTransparency = fade
	slot.portrait.ImageTransparency = fade
	slot.headshot.ImageTransparency = fade
	slot.name.TextTransparency = fade
	UiTheme.Tween(slot.pop, 0.15, { Scale = if active then HudStyle.Timing.ActiveSlotScale else 1 })
end

function HudPlayers.Paint(rows: { HudTypes.TankRow }, meUserId: number)
	for _, row in rows do
		local slot = slotOf[row.userId]
		if not slot then
			continue
		end
		local active = row.alive and row.userId == HudState.activeUserId
		local me = row.userId == meUserId
		local key = `{row.health}|{row.maxHealth}|{row.armor}|{row.maxArmor}|{row.alive}|{active}|{me}`
		if slot.painted ~= key then
			slot.painted = key
			paintSlot(slot, row, active, me)
		end
	end
end

return HudPlayers
