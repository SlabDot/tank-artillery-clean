--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWidgets = require("./HudWidgets")
local ArenaContext = require("../View/ArenaContext")
local AvatarPortrait = require("../View/AvatarPortrait")
local UiMotion = require("../../Core/Ui/UiMotion")

local PER_SIDE = 5
-- Up to this many a side every player gets a card; past it the header turns compact: just the player against the
-- opponent in focus (whoever's turn it is, else the last one who had it), with a count of who is left.
local FULL_SIZE_PER_SIDE = 2
local ALIVE_LABEL = "alive_text"
local SIDES = { "Left", "Right" }
-- The slot art is red on the left and blue on the right, so team 2 (red) takes the left side.
local TEAM_SIDE: { [number]: string } = { [2] = "Left", [1] = "Right" }
-- A destroyed player's card greys out under a skull: the art is tinted grey and the name turns grey.
local DEAD_TRANSPARENCY = 0.2
local DEAD_TINT = Color3.fromRGB(110, 110, 120)
local DEAD_NAME = Color3.fromRGB(165, 165, 175)
local ALIVE_TINT = Color3.new(1, 1, 1)
local SKULL_POP = 1.4

local Palette = HudStyle.Palette
local CardBars = HudStyle.CardBars

local HudPlayers = {}

local slots: { [string]: HudTypes.Slot } = {}
local slotOf: { [number]: HudTypes.Slot } = {}
local layoutKey = ""
-- Each bar's number as last painted, and for whom, so only a real change on the same player animates.
local lastShown: { [TextLabel]: { userId: number, value: number } } = setmetatable({}, { __mode = "k" }) :: any
local restColors: { [ImageLabel]: Color3 } = setmetatable({}, { __mode = "k" }) :: any
local teamMode = false
local focusId: number? = nil
local aliveLabels: { TextLabel } = {}
local aliveShown = ""
-- Set when the top bar has room only for the timer: the cards stay hidden (the tank tags still show health).
local cardsHidden = false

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
	local skull = HudWidgets.Find(root, "Portrait/dead_icon")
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
		skull = if skull and skull:IsA("GuiObject") then skull else nil,
		name = name,
		health = health,
		armor = armor,
		pop = UiTheme.New("UIScale", { Name = "ActivePop" }, root),
		userId = nil,
		painted = "",
		lastTotal = -1,
		dead = false,
	}
end

function HudPlayers.Bind(header: Instance)
	for _, side in SIDES do
		for index = 1, PER_SIDE do
			local name = `{side}{index}`
			local slot = bindSlot(header, name)
			if slot then
				slots[name] = slot
			end
		end
	end
	for _, name in { ALIVE_LABEL, `{ALIVE_LABEL}_shadow` } do
		local label = header:FindFirstChild(name, true)
		if label and label:IsA("TextLabel") then
			label.Visible = false
			table.insert(aliveLabels, label)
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

-- The player and the opponent in focus: the one whose turn it is while that is an opponent, else whoever was last.
local function compactRows(rows: { HudTypes.TankRow }, meUserId: number): { HudTypes.TankRow }
	local mine: HudTypes.TankRow? = nil
	for _, row in rows do
		if row.userId == meUserId then
			mine = row
		end
	end
	local function rival(row: HudTypes.TankRow): boolean
		return row.alive and row.userId ~= meUserId and (not teamMode or mine == nil or row.team ~= mine.team)
	end
	local focus: HudTypes.TankRow? = nil
	for _, row in rows do
		if rival(row) and (row.userId == HudState.activeUserId or (row.userId == focusId and not focus)) then
			focus = row
		end
	end
	if not focus then
		for _, row in rows do
			if rival(row) then
				focus = row
				break
			end
		end
	end
	focusId = if focus then focus.userId else nil
	local shown = {}
	if mine then
		table.insert(shown, mine)
	end
	if focus then
		table.insert(shown, focus)
	end
	return shown
end

local function paintAlive(rows: { HudTypes.TankRow }, compact: boolean)
	local alive = 0
	for _, row in rows do
		if row.alive then
			alive += 1
		end
	end
	local text = if compact then `{alive} LEFT` else ""
	if text == aliveShown then
		return
	end
	aliveShown = text
	for _, label in aliveLabels do
		label.Text = text
		label.Visible = compact
	end
end

function HudPlayers.Clear()
	layoutKey = ""
	focusId = nil
	aliveShown = ""
	for _, label in aliveLabels do
		label.Visible = false
	end
	table.clear(slotOf)
	for _, slot in slots do
		slot.root.Visible = false
		slot.userId = nil
		slot.painted = ""
		slot.lastTotal = -1
		slot.dead = false
		slot.pop.Scale = 1
		slot.root.Rotation = 0
	end
end

-- The cards in use, shown or not (the top bar fit hides them all when they do not fit).
function HudPlayers.Cards(): { GuiObject }
	local cards: { GuiObject } = {}
	for _, slot in slotOf do
		table.insert(cards, slot.root)
	end
	return cards
end

function HudPlayers.SetCardsHidden(hidden: boolean)
	if cardsHidden == hidden then
		return
	end
	cardsHidden = hidden
	for _, slot in slotOf do
		slot.root.Visible = not hidden
	end
end

function HudPlayers.Sync(rows: { HudTypes.TankRow }, meUserId: number)
	teamMode = false
	for _, row in rows do
		teamMode = teamMode or row.team > 0
	end
	local _, needed = assign(rows)
	local compact = needed > FULL_SIZE_PER_SIDE
	local shown = if compact then compactRows(rows, meUserId) else rows
	local key = `{compact}|{rowsKey(shown)}`
	if key == layoutKey then
		paintAlive(rows, compact)
		return
	end
	HudPlayers.Clear()
	layoutKey = key
	paintAlive(rows, compact)
	local placed, perSide = assign(shown)
	fitCards(perSide)
	for slotName, row in placed do
		local slot = slots[slotName]
		if not slot then
			continue
		end
		slot.userId = row.userId
		slot.root.Visible = not cardsHidden
		slot.portrait.Image = if teamMode then slot.portraitImage else HudStyle.NeutralPortrait
		AvatarPortrait.Fill(slot.headshot, row.userId, (row :: any).look)
		slotOf[row.userId] = slot
	end
end

-- The fill's colour between flashes: the side colour for health, the authored colour for armor.
local function playChange(meter: HudTypes.Meter, hurt: boolean, rest: Color3)
	local fill = meter.mask.Parent
	local bar = fill and fill.Parent
	if bar and bar:IsA("GuiObject") then
		HudFx.Punch(bar, if hurt then CardBars.HitPunch else CardBars.HealPunch)
		if hurt then
			HudFx.Shake(bar, CardBars.HitShake)
		end
	end
	HudFx.Punch(meter.value, CardBars.ValuePunch)
	if fill and fill:IsA("ImageLabel") then
		fill.ImageColor3 = if hurt then CardBars.HitFlash else CardBars.HealFlash
		UiTheme.Tween(fill, HudStyle.Motion.FlashSeconds, { ImageColor3 = rest })
	end
end

local function paintMeter(meter: HudTypes.Meter, value: number, maxValue: number, userId: number, rest: Color3)
	local shown = math.max(0, math.ceil(value))
	local last = lastShown[meter.value]
	lastShown[meter.value] = { userId = userId, value = shown }
	HudWidgets.SetFill(meter.mask, if maxValue > 0 then value / maxValue else 0)
	HudFx.CountTo(meter.value, shown, tostring)
	-- Only a change on the same player animates: a card handed to someone else just shows their numbers.
	if last and last.userId == userId and last.value ~= shown then
		playChange(meter, shown < last.value, rest)
	end
end

local function authoredColor(meter: HudTypes.Meter): Color3
	local fill = meter.mask.Parent
	if not fill or not fill:IsA("ImageLabel") then
		return Palette.White
	end
	local color = restColors[fill] or fill.ImageColor3
	restColors[fill] = color
	return color
end

local function sideColor(row: HudTypes.TankRow, me: boolean, myTeam: number): Color3
	if me then
		return Palette.Me
	end
	return if teamMode and row.team ~= 0 and row.team == myTeam then Palette.Ally else Palette.Enemy
end

local function paintSlot(slot: HudTypes.Slot, row: HudTypes.TankRow, active: boolean, me: boolean, myTeam: number)
	local health = if row.alive then row.health else 0
	local side = sideColor(row, me, myTeam)
	local fill = slot.health.mask.Parent
	if fill and fill:IsA("ImageLabel") then
		fill.ImageColor3 = side
	end
	paintMeter(slot.health, health, row.maxHealth, row.userId, side)
	paintMeter(slot.armor, if row.alive then row.armor or 0 else 0, row.maxArmor or 0, row.userId, authoredColor(slot.armor))
	local skull = slot.skull
	slot.name.Text = if row.left then `{row.name} - LEFT`
		elseif row.alive or skull then row.name
		else `✖ {row.name}`
	slot.name.TextColor3 = if row.alive then side else DEAD_NAME
	local total = health + (if row.alive then row.armor or 0 else 0)
	if slot.lastTotal >= 0 and total < slot.lastTotal then
		HudFx.Wiggle(slot.root, HudStyle.Motion.CardWiggle)
		HudFx.Flash(slot.name, Palette.HealthLow, slot.name.TextColor3)
	end
	slot.lastTotal = total
	local fade = if row.alive then 0 else DEAD_TRANSPARENCY
	local tint = if row.alive then ALIVE_TINT else DEAD_TINT
	slot.root.ImageTransparency = fade
	slot.portrait.ImageTransparency = fade
	slot.headshot.ImageTransparency = fade
	slot.name.TextTransparency = fade
	slot.root.ImageColor3 = tint
	slot.portrait.ImageColor3 = tint
	slot.headshot.ImageColor3 = tint
	local died = not row.alive and not slot.dead
	slot.dead = not row.alive
	if skull then
		skull.Visible = not row.alive
		if died then
			UiMotion.Pop(skull, SKULL_POP)
		end
	end
	UiTheme.Tween(slot.pop, 0.15, { Scale = if active then HudStyle.Timing.ActiveSlotScale else 1 })
end

function HudPlayers.Paint(rows: { HudTypes.TankRow }, meUserId: number)
	local myTeam = 0
	for _, row in rows do
		if row.userId == meUserId then
			myTeam = row.team
		end
	end
	for _, row in rows do
		local slot = slotOf[row.userId]
		if not slot then
			continue
		end
		-- A team turn pops every card on the side still to lock in its shot.
		local squadActive = ArenaContext.IsTeamTurn()
			and not ArenaContext.shotActive
			and ArenaContext.InTurn(row.userId)
			and not ArenaContext.locked[row.userId]
		local active = row.alive and (row.userId == HudState.activeUserId or squadActive)
		local me = row.userId == meUserId
		local key = `{row.health}|{row.maxHealth}|{row.armor}|{row.maxArmor}|{row.alive}|{active}|{me}|{myTeam}`
		if slot.painted ~= key then
			slot.painted = key
			paintSlot(slot, row, active, me, myTeam)
		end
	end
end

return HudPlayers
