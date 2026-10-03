--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local HudState = require(script.Parent.HudState)
local HudStyle = require(script.Parent.HudStyle)
local HudTypes = require(script.Parent.HudTypes)
local HudWidgets = require(script.Parent.HudWidgets)

local SLOT_COUNT = 4
-- The slot art is red on the left and blue on the right, so team 2 (red) takes the left pair.
local TEAM_SLOTS: { [number]: { number } } = { [2] = { 1, 2 }, [1] = { 3, 4 } }
local FREE_SLOTS = { 1, 3, 2, 4 }
local DEAD_TRANSPARENCY = 0.5

local Colors = UiTheme.Colors
local Palette = HudStyle.Palette

local HudPlayers = {}

local slots: { HudTypes.Slot } = {}
local slotOf: { [number]: HudTypes.Slot } = {}
local layoutKey = ""
local teamMode = false

local function meterAt(root: Instance, bar: string): HudTypes.Meter?
	return HudWidgets.Meter(HudWidgets.Find(root, `{bar}/Fill`), HudWidgets.Find(root, `{bar}/Fill/Value`))
end

local function bindSlot(header: Instance, index: number): HudTypes.Slot?
	local root = HudWidgets.Find(header, `Slot{index}`)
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
	return {
		root = root,
		portrait = portrait,
		portraitImage = portrait.Image,
		headshot = headshot,
		name = name,
		health = health,
		armor = armor,
		pop = UiTheme.New("UIScale", { Name = "ActivePop" }, root),
		userId = nil,
		painted = "",
	}
end

function HudPlayers.Bind(header: Instance)
	for index = 1, SLOT_COUNT do
		local slot = bindSlot(header, index)
		if slot then
			slots[index] = slot
		end
	end
end

local function assign(rows: { HudTypes.TankRow }): { [number]: HudTypes.TankRow }
	local placed: { [number]: HudTypes.TankRow } = {}
	local spare: { HudTypes.TankRow } = {}
	local used: { [number]: number } = {}
	for _, row in rows do
		local wanted = TEAM_SLOTS[row.team]
		local nth = (used[row.team] or 0) + 1
		if teamMode and wanted and wanted[nth] then
			used[row.team] = nth
			placed[wanted[nth]] = row
		else
			table.insert(spare, row)
		end
	end
	for _, index in FREE_SLOTS do
		if not placed[index] and #spare > 0 then
			placed[index] = table.remove(spare, 1) :: HudTypes.TankRow
		end
	end
	return placed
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
		slot.pop.Scale = 1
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
	for index, row in assign(rows) do
		local slot = slots[index]
		if not slot then
			continue
		end
		slot.userId = row.userId
		slot.root.Visible = true
		slot.portrait.Image = if teamMode then slot.portraitImage else HudStyle.NeutralPortrait
		slot.headshot.Image = string.format(HudStyle.Headshot, math.max(1, row.userId))
		slotOf[row.userId] = slot
	end
end

local function paintMeter(meter: HudTypes.Meter, value: number, maxValue: number)
	HudWidgets.SetFill(meter.mask, if maxValue > 0 then value / maxValue else 0)
	HudWidgets.SetText(meter.value, tostring(math.max(0, math.ceil(value))))
end

local function paintSlot(slot: HudTypes.Slot, row: HudTypes.TankRow, active: boolean, me: boolean)
	local health = if row.alive then row.health else 0
	paintMeter(slot.health, health, row.maxHealth)
	paintMeter(slot.armor, if row.alive then row.armor or 0 else 0, row.maxArmor or 0)
	slot.name.Text = if row.alive then row.name else `✖ {row.name}`
	slot.name.TextColor3 = if not teamMode then row.color elseif me then Colors.Accent else Palette.White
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
