--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local Colors = UiTheme.Colors

local DISPLAY_ORDER = 20
local CHIP_SIZE = Vector2.new(150, 44)
local DIAL_SIZE = 100
local NEEDLE_LENGTH = 38
local HEALTH_WARN = 0.5
local HEALTH_LOW = 0.25
local FUEL_COLOR = Color3.fromRGB(240, 190, 70)
local HEALTH_COLOR = Color3.fromRGB(96, 214, 120)
local HEALTH_WARN_COLOR = Color3.fromRGB(240, 190, 70)
local HEALTH_LOW_COLOR = Color3.fromRGB(226, 84, 76)
local POWER_COLOR = Color3.fromRGB(235, 130, 70)
local ANGLE_COLOR = Colors.Blue
local PANEL_PAD = 8
local PANEL_TRANSPARENCY = 0.2
local WEAPON_WIDTH = 210
local BLURB_SECONDS = 4
local PIP_SIZE = Vector2.new(24, 12)
local WIND_WORDS = { { 0, "calm" }, { 4, "breezy" }, { 9, "gusty" }, { 13, "howling" } }

export type TankRow = {
	userId: number,
	name: string,
	color: Color3,
	team: number,
	health: number,
	maxHealth: number,
	alive: boolean,
}

export type View = {
	banner: string,
	myTurn: boolean,
	turnFraction: number,
	wind: number,
	participant: boolean,
	alive: boolean,
	canFire: boolean,
	health: number,
	maxHealth: number,
	fuel: number,
	maxFuel: number,
	angle: number,
	power: number,
	weaponId: string,
	ammo: { [string]: number },
	rows: { TankRow },
	meUserId: number,
}

export type Handlers = {
	hold: (key: string, value: number) -> (),
	fire: () -> (),
	weapon: (id: string) -> (),
	leave: () -> (),
}

type Chip = { root: Frame, name: TextLabel, bar: UiTheme.Bar, marker: Frame, team: TextLabel }

local ArenaHudController = {}

local janitor = Janitor.new()
local handlers: Handlers? = nil
local root: Frame? = nil
local controls: { Frame } = {}
local banner: TextLabel? = nil
local bannerCard: Frame? = nil
local turnBar: UiTheme.Bar? = nil
local windFill: Frame? = nil
local windLabel: TextLabel? = nil
local healthBar: UiTheme.Bar? = nil
local fuelBar: UiTheme.Bar? = nil
local angleBar: UiTheme.Bar? = nil
local powerBar: UiTheme.Bar? = nil
local needle: Frame? = nil
local dialLabel: TextLabel? = nil
local fireButton: TextButton? = nil
local weaponName: TextLabel? = nil
local weaponAmmo: TextLabel? = nil
local weaponPips: { [string]: TextButton } = {}
local blurbCard: Frame? = nil
local blurbLabel: TextLabel? = nil
local blurbToken = 0
local shownWeapon = ""
local selectedWeapon = WeaponConfig.Default
local lastAmmo: { [string]: number } = {}
local strip: Frame? = nil
local chips: { [number]: Chip } = {}
local chipSignature = ""

local function holdButton(parent: Instance, text: string, key: string, value: number, size: UDim2, position: UDim2): TextButton
	local button = UiTheme.Button(parent, {
		text = text,
		color = Colors.PanelLight,
		size = size,
		position = position,
		textSize = 26,
	})
	local function release()
		if handlers then
			handlers.hold(key, 0)
		end
	end
	button.MouseButton1Down:Connect(function()
		if handlers then
			handlers.hold(key, value)
		end
	end)
	button.MouseButton1Up:Connect(release)
	button.MouseLeave:Connect(release)
	return button
end

local function panel(host: Frame, name: string, size: Vector2, position: UDim2, anchor: Vector2): Frame
	local box = UiTheme.Card(host, UDim2.fromOffset(size.X + PANEL_PAD * 2, size.Y + PANEL_PAD * 2), position, name)
	box.AnchorPoint = anchor
	box.BackgroundTransparency = PANEL_TRANSPARENCY
	UiTheme.Padding(box, PANEL_PAD)
	UiTheme.BindScale(box)
	table.insert(controls, box)
	return box
end

local function hasAmmo(id: string): boolean
	local weapon = WeaponConfig.Weapons[id]
	return weapon ~= nil and (weapon.ammo == nil or (lastAmmo[id] or 0) > 0)
end

local function pickWeapon(id: string)
	if handlers and WeaponConfig.Weapons[id] then
		handlers.weapon(id)
	end
end

local function cycleWeapon(step: number)
	local order = WeaponConfig.Order
	local index = table.find(order, selectedWeapon) or 1
	for offset = 1, #order do
		local id = order[(index - 1 + step * offset) % #order + 1]
		if hasAmmo(id) then
			pickWeapon(id)
			return
		end
	end
end

local function buildBanner(host: Frame)
	local card = UiTheme.Card(host, UDim2.fromOffset(380, 54), UDim2.new(0.5, 0, 0, 8), "Banner")
	card.AnchorPoint = Vector2.new(0.5, 0)
	UiTheme.BindScale(card)
	bannerCard = card
	banner = UiTheme.Label(card, {
		text = "",
		size = UDim2.new(1, -16, 0, 34),
		position = UDim2.fromOffset(8, 4),
		textSize = 22,
	})
	turnBar = UiTheme.Bar(card, Colors.Accent, UDim2.new(1, -24, 0, 7), UDim2.new(0, 12, 1, -13))
	turnBar.label.Visible = false
end

local function buildWind(host: Frame)
	local card = UiTheme.Card(host, UDim2.fromOffset(200, 54), UDim2.new(1, -12, 0, 8), "Wind")
	card.AnchorPoint = Vector2.new(1, 0)
	UiTheme.BindScale(card)
	UiTheme.Label(card, {
		text = "WIND",
		size = UDim2.fromOffset(60, 20),
		position = UDim2.fromOffset(10, 4),
		textSize = 12,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	windLabel = UiTheme.Label(card, {
		text = "calm",
		size = UDim2.fromOffset(120, 22),
		position = UDim2.new(1, -10, 0, 3),
		anchor = Vector2.new(1, 0),
		textSize = 17,
		align = Enum.TextXAlignment.Right,
	})
	local track = UiTheme.Frame(card, UDim2.new(1, -24, 0, 10), UDim2.new(0, 12, 1, -18), Colors.Ink, "Track")
	UiTheme.Corner(track, UDim.new(0.5, 0))
	local fill = UiTheme.Frame(track, UDim2.fromScale(0, 1), UDim2.fromScale(0.5, 0), Colors.Accent, "Fill")
	UiTheme.Corner(fill, UDim.new(0.5, 0))
	windFill = fill
	local tick = UiTheme.Frame(track, UDim2.new(0, 2, 1, 6), UDim2.fromScale(0.5, 0.5), Colors.Text, "Tick")
	tick.AnchorPoint = Vector2.new(0.5, 0.5)
end

local function buildLeave(host: Frame)
	local leave = UiTheme.Button(host, {
		name = "Leave",
		text = "Leave",
		color = Colors.Bad,
		size = UDim2.fromOffset(84, 36),
		position = UDim2.fromOffset(12, 8),
		textSize = 16,
		onClick = function()
			if handlers then
				handlers.leave()
			end
		end,
	})
	UiTheme.BindScale(leave)
end

local function buildStrip(host: Frame)
	local frame = UiTheme.Frame(host, UDim2.fromOffset(680, CHIP_SIZE.Y), UDim2.new(0.5, 0, 0, 68), nil, "Scoreboard")
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.BackgroundTransparency = 1
	UiTheme.BindScale(frame)
	UiTheme.New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
	}, frame)
	strip = frame
end

local function buildVitals(host: Frame)
	local box = panel(host, "Vitals", Vector2.new(240, 142), UDim2.new(0, 12, 1, -12), Vector2.new(0, 1))

	healthBar = UiTheme.Bar(box, HEALTH_COLOR, UDim2.fromOffset(240, 22), UDim2.new())
	fuelBar = UiTheme.Bar(box, FUEL_COLOR, UDim2.fromOffset(240, 18), UDim2.fromOffset(0, 28))
	holdButton(box, "◀", "move", -1, UDim2.fromOffset(116, 90), UDim2.fromOffset(0, 52))
	holdButton(box, "▶", "move", 1, UDim2.fromOffset(116, 90), UDim2.fromOffset(124, 52))
end

local function buildAim(host: Frame)
	local box = panel(host, "Aim", Vector2.new(360, 108), UDim2.new(0.5, 0, 1, -12), Vector2.new(0.5, 1))

	local dial = UiTheme.Frame(box, UDim2.fromOffset(DIAL_SIZE, DIAL_SIZE), UDim2.fromOffset(0, 4), Colors.Ink, "Dial")
	UiTheme.Corner(dial, UDim.new(0.5, 0))
	UiTheme.Stroke(dial, Colors.Stroke, 2, 0.2)
	local arm = UiTheme.Frame(dial, UDim2.fromOffset(4, NEEDLE_LENGTH), UDim2.fromScale(0.5, 0.5), ANGLE_COLOR, "Needle")
	arm.AnchorPoint = Vector2.new(0.5, 1)
	UiTheme.Corner(arm, UDim.new(0.5, 0))
	needle = arm
	local hub = UiTheme.Frame(dial, UDim2.fromOffset(12, 12), UDim2.fromScale(0.5, 0.5), Colors.Text, "Hub")
	hub.AnchorPoint = Vector2.new(0.5, 0.5)
	UiTheme.Corner(hub, UDim.new(0.5, 0))
	dialLabel = UiTheme.Label(dial, {
		text = "",
		size = UDim2.new(1, 0, 0, 20),
		position = UDim2.new(0, 0, 1, -28),
		textSize = 15,
	})

	local function row(y: number, key: string, color: Color3): UiTheme.Bar
		holdButton(box, "−", key, -1, UDim2.fromOffset(50, 48), UDim2.fromOffset(112, y))
		holdButton(box, "+", key, 1, UDim2.fromOffset(50, 48), UDim2.fromOffset(310, y))
		local bar = UiTheme.Bar(box, color, UDim2.fromOffset(136, 32), UDim2.fromOffset(168, y + 8))
		bar.label.TextSize = 14
		return bar
	end
	angleBar = row(0, "angle", ANGLE_COLOR)
	powerBar = row(56, "power", POWER_COLOR)
end

local function buildBlurb(box: Frame)
	local card = UiTheme.Card(box, UDim2.fromScale(1, 0), UDim2.new(0, 0, 0, -PANEL_PAD * 2), "Blurb")
	card.AnchorPoint = Vector2.new(0, 1)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.Visible = false
	UiTheme.Padding(card, PANEL_PAD)
	local label = UiTheme.Label(card, {
		size = UDim2.fromScale(1, 0),
		textSize = 13,
		font = UiTheme.BodyFont,
		align = Enum.TextXAlignment.Left,
		wrap = true,
	})
	label.AutomaticSize = Enum.AutomaticSize.Y
	blurbLabel = label
	blurbCard = card
end

local function buildPips(box: Frame)
	local row = UiTheme.Frame(box, UDim2.fromOffset(WEAPON_WIDTH, PIP_SIZE.Y), UDim2.fromOffset(0, 52), nil, "Pips")
	row.BackgroundTransparency = 1
	UiTheme.New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
	}, row)
	for index, id in WeaponConfig.Order do
		local pip = UiTheme.New("TextButton", {
			Name = id,
			Size = UDim2.fromOffset(PIP_SIZE.X, PIP_SIZE.Y),
			BackgroundColor3 = Colors.Stroke,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			LayoutOrder = index,
			Text = "",
		}, row) :: TextButton
		UiTheme.Corner(pip, UDim.new(0.5, 0))
		pip.Activated:Connect(function()
			pickWeapon(id)
		end)
		weaponPips[id] = pip
	end
end

local function buildFire(host: Frame)
	local box = panel(host, "Fire", Vector2.new(WEAPON_WIDTH, 170), UDim2.new(1, -12, 1, -12), Vector2.new(1, 1))

	local function arrow(text: string, step: number, x: number)
		UiTheme.Button(box, {
			name = if step < 0 then "PrevWeapon" else "NextWeapon",
			text = text,
			color = Colors.PanelLight,
			size = UDim2.fromOffset(40, 46),
			position = UDim2.fromOffset(x, 0),
			textSize = 20,
			onClick = function()
				cycleWeapon(step)
			end,
		})
	end
	arrow("◀", -1, 0)
	arrow("▶", 1, WEAPON_WIDTH - 40)

	weaponName = UiTheme.Label(box, {
		name = "WeaponName",
		size = UDim2.fromOffset(WEAPON_WIDTH - 88, 26),
		position = UDim2.fromOffset(44, 0),
		textSize = 17,
		font = UiTheme.TitleFont,
	})
	weaponAmmo = UiTheme.Label(box, {
		name = "WeaponAmmo",
		size = UDim2.fromOffset(WEAPON_WIDTH - 88, 18),
		position = UDim2.fromOffset(44, 26),
		textSize = 12,
		color = Colors.Muted,
	})
	buildPips(box)
	buildBlurb(box)

	fireButton = UiTheme.Button(box, {
		name = "Fire",
		text = "FIRE",
		color = Colors.Bad,
		size = UDim2.fromOffset(WEAPON_WIDTH, 94),
		position = UDim2.new(0, 0, 1, 0),
		anchor = Vector2.new(0, 1),
		textSize = 34,
		onClick = function()
			if handlers then
				handlers.fire()
			end
		end,
	})
end

local function showBlurb(id: string)
	local card, label = blurbCard, blurbLabel
	local weapon = WeaponConfig.Weapons[id]
	if not card or not label or not weapon then
		return
	end
	blurbToken += 1
	local token = blurbToken
	label.Text = weapon.blurb
	card.Visible = true
	task.delay(BLURB_SECONDS, function()
		if blurbToken == token then
			card.Visible = false
		end
	end)
end

local function ammoText(weapon: WeaponConfig.Weapon, ammo: number): string
	local stats = `DMG {weapon.damage} · BLAST {weapon.radius}`
	if weapon.ammo == nil then
		return `∞ · {stats}`
	end
	return if ammo > 0 then `x{ammo} · {stats}` else "OUT OF AMMO"
end

local function paintWeapons(view: View)
	lastAmmo = view.ammo
	selectedWeapon = view.weaponId
	local weapon = WeaponConfig.Weapons[view.weaponId]
	if not weapon then
		return
	end
	local ammo = view.ammo[weapon.id] or 0
	if weaponName then
		weaponName.Text = weapon.name
	end
	if weaponAmmo then
		weaponAmmo.Text = ammoText(weapon, ammo)
		weaponAmmo.TextColor3 = if hasAmmo(weapon.id) then Colors.Muted else Colors.Bad
	end
	for id, pip in weaponPips do
		local selected = id == view.weaponId
		pip.BackgroundColor3 = if selected then Colors.Accent elseif hasAmmo(id) then Colors.Stroke else Colors.Neutral
		pip.BackgroundTransparency = if selected or hasAmmo(id) then 0 else 0.5
		pip.Size = UDim2.fromOffset(if selected then PIP_SIZE.X * 1.5 else PIP_SIZE.X, PIP_SIZE.Y)
	end
	if weapon.id ~= shownWeapon then
		shownWeapon = weapon.id
		showBlurb(weapon.id)
	end
end

local function healthColor(fraction: number): Color3
	if fraction <= HEALTH_LOW then
		return HEALTH_LOW_COLOR
	end
	return if fraction <= HEALTH_WARN then HEALTH_WARN_COLOR else HEALTH_COLOR
end

local function buildChip(parent: Frame, row: TankRow, order: number): Chip
	local frame = UiTheme.Card(parent, UDim2.fromOffset(CHIP_SIZE.X, CHIP_SIZE.Y), nil, `Chip_{row.userId}`)
	frame.LayoutOrder = order
	local marker = UiTheme.Frame(frame, UDim2.new(0, 22, 0, 22), UDim2.fromOffset(7, 5), row.color, "Marker")
	UiTheme.Corner(marker, if row.team > 0 then UDim.new(0, 6) else UDim.new(0.5, 0))
	UiTheme.Stroke(marker, Color3.new(0, 0, 0), 1.5, 0.5)
	local team = UiTheme.Label(marker, {
		text = if row.team > 0 then tostring(row.team) else "",
		textSize = 13,
	})
	local name = UiTheme.Label(frame, {
		text = row.name,
		size = UDim2.new(1, -40, 0, 22),
		position = UDim2.fromOffset(34, 4),
		textSize = 14,
		align = Enum.TextXAlignment.Left,
	})
	local bar = UiTheme.Bar(frame, HEALTH_COLOR, UDim2.new(1, -16, 0, 10), UDim2.new(0, 8, 1, -16))
	bar.label.Visible = false
	return { root = frame, name = name, bar = bar, marker = marker, team = team }
end

local function syncChips(rows: { TankRow })
	local holder = strip
	if not holder then
		return
	end
	local parts = {}
	for _, row in rows do
		table.insert(parts, `{row.userId}:{row.team}:{row.name}`)
	end
	local signature = table.concat(parts, "|")
	if signature == chipSignature then
		return
	end
	chipSignature = signature
	for _, chip in chips do
		chip.root:Destroy()
	end
	table.clear(chips)
	for order, row in rows do
		chips[row.userId] = buildChip(holder, row, order)
	end
end

local function paintChips(rows: { TankRow }, meUserId: number)
	for _, row in rows do
		local chip = chips[row.userId]
		if not chip then
			continue
		end
		local fraction = math.clamp(row.health / math.max(1, row.maxHealth), 0, 1)
		chip.bar.fill.BackgroundColor3 = healthColor(fraction)
		UiTheme.SetBar(chip.bar, if row.alive then fraction else 0)
		chip.name.Text = if row.alive then row.name else `✖ {row.name}`
		chip.name.TextTransparency = if row.alive then 0 else 0.5
		chip.root.BackgroundTransparency = if row.alive then 0 else 0.5
		chip.marker.BackgroundTransparency = if row.alive then 0 else 0.6
		local stroke = chip.root:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = if row.userId == meUserId then Colors.Accent else Colors.Stroke
			stroke.Transparency = if row.userId == meUserId then 0 else 0.35
		end
	end
end

local function paintWind(wind: number)
	local fill, label = windFill, windLabel
	if not fill or not label then
		return
	end
	local fraction = math.clamp(wind / ArenaConfig.WindMax, -1, 1) / 2
	fill.AnchorPoint = Vector2.new(if fraction < 0 then 1 else 0, 0)
	fill.Size = UDim2.fromScale(math.abs(fraction), 1)
	local strength = math.abs(wind)
	local word = WIND_WORDS[1][2]
	for _, step in WIND_WORDS do
		if strength >= step[1] then
			word = step[2]
		end
	end
	label.Text = if wind == 0 then word else `{if wind > 0 then "▶" else "◀"} {strength} {word}`
end

function ArenaHudController:SetHandlers(value: Handlers)
	handlers = value
end

function ArenaHudController:SetVisible(visible: boolean)
	if root then
		root.Visible = visible
	end
	if not visible then
		chipSignature = ""
		shownWeapon = ""
	end
end

function ArenaHudController:Update(view: View)
	local host = root
	if not host or not host.Visible then
		return
	end
	if banner then
		banner.Text = view.banner
		banner.TextColor3 = if view.myTurn then Colors.Accent else Colors.Text
	end
	if turnBar then
		UiTheme.SetBar(turnBar, view.turnFraction)
		turnBar.root.Visible = view.turnFraction > 0
		turnBar.fill.BackgroundColor3 = if view.turnFraction < 0.25 then Colors.Bad else Colors.Accent
	end
	paintWind(view.wind)
	syncChips(view.rows)
	paintChips(view.rows, view.meUserId)

	for _, box in controls do
		box.Visible = view.participant and view.alive
	end
	if healthBar then
		local fraction = view.health / math.max(1, view.maxHealth)
		healthBar.fill.BackgroundColor3 = healthColor(fraction)
		UiTheme.SetBar(healthBar, fraction, `HP {math.ceil(view.health)}`)
	end
	if fuelBar then
		UiTheme.SetBar(fuelBar, view.fuel / math.max(1, view.maxFuel), `FUEL {math.ceil(view.fuel)}`)
	end
	if angleBar then
		local span = math.max(1, TankConfig.AngleMax - TankConfig.AngleMin)
		UiTheme.SetBar(angleBar, (view.angle - TankConfig.AngleMin) / span, `ANGLE {math.floor(view.angle + 0.5)}°`)
	end
	if powerBar then
		local span = math.max(1, TankConfig.PowerMax - TankConfig.PowerMin)
		UiTheme.SetBar(powerBar, (view.power - TankConfig.PowerMin) / span, `POWER {math.floor(view.power + 0.5)}`)
	end
	if needle then
		needle.Rotation = 90 - view.angle
	end
	if dialLabel then
		dialLabel.Text = `{math.floor(view.angle + 0.5)}°`
	end
	paintWeapons(view)
	if fireButton then
		local ready = view.canFire and hasAmmo(view.weaponId)
		local text = if ready then "FIRE" elseif view.canFire then "EMPTY" else "WAIT"
		UiTheme.SetButton(fireButton, text, Colors.Bad, ready)
	end
end

function ArenaHudController:Init() end

function ArenaHudController:Start()
	local gui = janitor:Add(UiTheme.Screen("ArenaHud", DISPLAY_ORDER, false), "Destroy") :: ScreenGui
	local host = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, nil, "Root")
	host.BackgroundTransparency = 1
	host.Visible = false
	root = host

	buildBanner(host)
	buildWind(host)
	buildLeave(host)
	buildStrip(host)
	buildVitals(host)
	buildAim(host)
	buildFire(host)
end

return ArenaHudController
