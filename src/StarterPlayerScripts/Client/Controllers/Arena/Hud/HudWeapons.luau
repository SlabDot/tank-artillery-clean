--!strict
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local ArenaArsenal = require("../View/ArenaArsenal")
local ArenaContext = require("../View/ArenaContext")
local HudFx = require("./HudFx")
local HudState = require("./HudState")
local HudStyle = require("./HudStyle")
local HudTypes = require("./HudTypes")
local HudWidgets = require("./HudWidgets")
local InputMode = require("../../Core/System/InputMode")

local SHINE_NAME = "shine"
local DAMAGE_PREFIX = "DMG "
-- The stats card is authored as a share of the WEAPONS button, which leaves its text unreadable on a phone. It opens
-- at this share of the screen's height instead, within these pixel bounds, and is kept this far inside the edges.
local STATS_SCREEN_SHARE = 0.27
local STATS_MIN_HEIGHT = 130
local STATS_MAX_HEIGHT = 260
local STATS_EDGE = 8
-- The blurb wraps at this share of the card's height: scaled to fit, a long one shrank past reading.
local BLURB_TEXT_SHARE = 0.062

local Palette = HudStyle.Palette
local Inventory = HudStyle.Inventory
local Motion = HudStyle.Motion

local HudWeapons = {}

local ui: {
	root: GuiObject?,
	rootHome: UDim2?,
	dismiss: GuiButton?,
	list: ScrollingFrame?,
	rowTemplate: Frame?,
	tileTemplate: ImageLabel?,
	button: GuiButton?,
	face: ImageLabel?,
	name: TextLabel?,
	ammo: TextLabel?,
	pips: { HudTypes.Pip },
	stats: GuiObject?,
	tint: ((boolean) -> ())?,
} = { pips = {} }
local tiles: { [string]: HudTypes.Tile } = {}
local rows: { Frame } = {}
local layoutKey = ""
local shownOrder: { string } = {}
local gridOpen = false
local shownUnlocks = -1
local hoveredId: string? = nil
-- Read from the authored First_Row, so Studio decides how many tiles fit between the side panels.
local tilesPerRow = 1
local buttonHovered = false
local waveToken = 0

function HudWeapons.HasAmmo(id: string): boolean
	return ArenaArsenal.HasAmmo(id, HudState.lastAmmo)
end

function HudWeapons.IsOpen(): boolean
	return gridOpen
end

local function ammoText(weapon: WeaponConfig.Weapon, ammo: number): string
	return if weapon.ammo == nil then "∞" else tostring(ammo)
end

-- The tile art is grey, so a full-brightness colour keeps the tint vivid instead of muddy.
local function tileColor(id: string): Color3
	local hue, saturation = ArenaArsenal.RarityColor(id):ToHSV()
	return Color3.fromHSV(hue, math.min(1, saturation * Inventory.VividSaturation), 1)
end

-- The tiles sit at the bottom of a full-screen frame, so the frame is lifted until they clear the bottom bar.
local function liftAboveDock(root: GuiObject)
	local authored, dock = ui.rootHome, HudState.dockRoot
	if not authored or not dock then
		return
	end
	root.Position = authored
	local overlap = root.AbsolutePosition.Y + root.AbsoluteSize.Y - dock.AbsolutePosition.Y
	root.Position = authored - UDim2.fromOffset(0, math.max(0, overlap) + Inventory.DockGap)
end

-- Tiles pop up diagonally from the bottom-left corner of the visible rows, one step per row and per column.
local function waveSteps(index: number): number
	local row = math.min(math.ceil(index / tilesPerRow), Inventory.VisibleRows)
	local column = (index - 1) % tilesPerRow + 1
	return (Inventory.VisibleRows - row) + (column - 1)
end

local function lastWaveStep(): number
	local last = 0
	for index in shownOrder do
		last = math.max(last, waveSteps(index))
	end
	return last
end

local function restingColor(id: string): Color3
	local color = tileColor(id)
	return if id == HudState.selectedWeapon then color:Lerp(Palette.White, Inventory.SelectedBrighten) else color
end

local function levelOf(id: string): number
	if ArenaContext.baseWeapons then
		return 1
	end
	local levels = Loader.WeaponLevelsController
	return if levels then levels:GetLevel(id) else 1
end

local function showLevel(pips: { HudTypes.Pip }, level: number)
	for index, pip in pips do
		pip.on.Visible = index <= level
		pip.off.Visible = index > level
	end
end

local function paintLevels()
	for id, tile in tiles do
		local level = levelOf(id)
		showLevel(tile.pips, level)
		if tile.damage then
			tile.damage.Text = DAMAGE_PREFIX .. WeaponLevel.DamageText(WeaponConfig.Weapons[id], level)
		end
	end
end

local function animateOpen(root: GuiObject)
	waveToken += 1
	liftAboveDock(root)
	paintLevels()
	local function grow(wave: NumberValue, delay: number)
		wave.Value = 0
		task.delay(delay, function()
			UiTheme.Tween(wave, Inventory.WaveSeconds, { Value = 1 }, Enum.EasingStyle.Back)
		end)
	end
	for index, id in shownOrder do
		local tile = tiles[id]
		if tile then
			tile.root.ImageColor3 = restingColor(id)
			grow(HudFx.Factor(tile.root, "Wave"), waveSteps(index) * Inventory.WaveStep)
		end
	end
end

local function shrink(wave: NumberValue)
	local info = TweenInfo.new(Inventory.CloseSeconds, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	TweenService:Create(wave, info, { Value = 0 }):Play()
end

local function animateClose(root: GuiObject)
	waveToken += 1
	local token = waveToken
	local last = lastWaveStep() + 1
	for index, id in shownOrder do
		local tile = tiles[id]
		if tile then
			task.delay((last - waveSteps(index)) * Inventory.CloseStep, function()
				shrink(HudFx.Factor(tile.root, "Wave"))
			end)
		end
	end
	task.delay(last * Inventory.CloseStep + Inventory.CloseSeconds, function()
		if waveToken == token and not gridOpen then
			root.Visible = false
		end
	end)
end

function HudWeapons.SetGridOpen(open: boolean)
	local root, list = ui.root, ui.list
	local wasOpen = gridOpen
	gridOpen = open
	if root and open and not wasOpen then
		root.Visible = true
		animateOpen(root)
	elseif root and not open and wasOpen then
		animateClose(root)
	end
	if ui.dismiss then
		ui.dismiss.Visible = open
	end
	if open and list then
		list.CanvasPosition = Vector2.zero
	end
	-- A tile picked with a click closes the grid before the mouse leaves it, so no tile keeps its hover light.
	hoveredId = nil
	for id, tile in tiles do
		tile.root.ImageColor3 = restingColor(id)
	end
	if open and ui.stats then
		ui.stats.Visible = false
	end
	HudState.bottomCover = if open then list else nil
end

local function pickWeapon(id: string)
	local current = HudState.handlers
	if current and WeaponConfig.Weapons[id] then
		current.weapon(id)
	end
	HudWeapons.SetGridOpen(false)
end

local function shadeText(labels: { TextLabel? }, id: string)
	local shadow = tileColor(id):Lerp(Palette.Black, Inventory.TextShadowShade)
	for _, label in labels do
		local stroke = label and label:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = shadow
		end
	end
end

local function paintIcon(parent: Instance, color: Color3)
	local icon = parent:FindFirstChild("weapon_icon")
	if not icon then
		return
	end
	for _, part in icon:GetChildren() do
		if part:IsA("UIStroke") then
			part.Color = color
		elseif part:IsA("Frame") then
			part.BackgroundColor3 = color
		end
	end
end

-- A weapon's render (an authored `weapon_image`) replaces the crosshair ring on its tile and on the selected weapon.
local function paintRender(parent: Instance, id: string, fade: number)
	local picture = parent:FindFirstChild("weapon_image")
	if not picture or not picture:IsA("ImageLabel") then
		return
	end
	local image = ImagesConfig.Weapon(id)
	picture.Visible = image ~= ""
	IconArt.Apply(picture, image)
	picture.ImageTransparency = fade
	local ring = parent:FindFirstChild("weapon_icon")
	if ring and ring:IsA("GuiObject") then
		ring.Visible = image == ""
	end
end

local function rarityName(weapon: WeaponConfig.Weapon): string
	for _, info in WeaponConfig.Rarities do
		if info.id == weapon.rarity then
			return string.upper(info.name)
		end
	end
	return string.upper(weapon.rarity)
end

local function findPips(root: Instance): { HudTypes.Pip }
	local pips = {}
	local holder = root:FindFirstChild("level_pips")
	for index = 1, WeaponUpgradeConfig.MaxLevel do
		local pip = holder and holder:FindFirstChild(`pip_{index}`)
		local on = pip and pip:FindFirstChild("on")
		local off = pip and pip:FindFirstChild("off")
		if on and off and on:IsA("GuiObject") and off:IsA("GuiObject") then
			table.insert(pips, { on = on, off = off })
		end
	end
	return pips
end

local function makeTile(template: ImageLabel, id: string): HudTypes.Tile?
	local weapon = WeaponConfig.Weapons[id]
	local root = template:Clone()
	root.Name = id
	root.ImageColor3 = tileColor(id)
	local name = root:FindFirstChild("name_label")
	local count = root:FindFirstChild("number_label")
	if not name or not count or not name:IsA("TextLabel") or not count:IsA("TextLabel") then
		root:Destroy()
		return nil
	end
	name.Text = string.upper(weapon.name)
	name.TextScaled = true
	local damage = root:FindFirstChild("damage_label")
	local damageLabel = if damage and damage:IsA("TextLabel") then damage else nil
	if damageLabel then
		damageLabel.Text = DAMAGE_PREFIX .. WeaponLevel.DamageText(weapon, levelOf(id))
		damageLabel.TextColor3 = tileColor(id):Lerp(Palette.White, Inventory.DamageTint)
	end
	paintRender(root, id, 0)
	local hit: TextButton = UiTheme.New("TextButton", {
		Name = "Hit",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = root.ZIndex + 2,
	}, root)
	local shine = root:FindFirstChild(SHINE_NAME)
	local shineGradient = shine and shine:FindFirstChildOfClass("UIGradient")
	hit.Activated:Connect(function()
		if HudWeapons.HasAmmo(id) then
			pickWeapon(id)
			return
		end
		Sfx.Play("ErrorSound")
		HudFx.Wiggle(root, Inventory.EmptyWiggle)
	end)
	hit.MouseEnter:Connect(function()
		hoveredId = id
		if HudWeapons.HasAmmo(id) then
			Sfx.Play("UI_Hover")
			local lit = tileColor(id):Lerp(Palette.White, Inventory.HoverBrighten)
			UiTheme.Tween(root, Motion.HoverSeconds, { ImageColor3 = lit })
			if shineGradient then
				shineGradient.Offset = Vector2.new(-1, 0)
				UiTheme.Tween(shineGradient, Inventory.ShineSeconds, { Offset = Vector2.new(1, 0) })
			end
		end
	end)
	hit.MouseLeave:Connect(function()
		UiTheme.Tween(root, Motion.HoverSeconds, { ImageColor3 = restingColor(id) })
		if hoveredId == id then
			hoveredId = nil
		end
	end)
	HudWidgets.PressFeedback(hit, root)
	shadeText({ name, count, damageLabel }, id)
	return {
		root = root,
		name = name,
		count = count,
		damage = damageLabel,
		pop = HudFx.Factor(root, "Selected"),
		pips = findPips(root),
	}
end

local function fitRowGap(list: ScrollingFrame, layout: UIListLayout)
	-- A scale padding would grow with the automatic canvas, so it is pinned to the visible height instead.
	local function apply()
		layout.Padding = UDim.new(0, math.floor(list.AbsoluteSize.Y * Inventory.RowGap))
	end
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(apply)
	apply()
end

-- AutomaticCanvasSize ignores rows sized by UIAspectRatioConstraint, so the canvas follows the layout instead.
local function fitCanvas(list: ScrollingFrame, layout: UIListLayout)
	local padding = list:FindFirstChildOfClass("UIPadding")
	local function apply()
		local inset = if padding then padding.PaddingTop.Offset + padding.PaddingBottom.Offset else 0
		list.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + inset)
	end
	list.AutomaticCanvasSize = Enum.AutomaticSize.None
	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(apply)
	apply()
end

function HudWeapons.Bind(gui: Instance)
	local root = HudWidgets.Find(gui, "Weapons_Bottom_frame")
	local list = root and HudWidgets.Find(root, "Weapons")
	local firstRow = list and HudWidgets.Find(list, "First_Row")
	local tile = firstRow and HudWidgets.Find(firstRow, "Weapon_label")
	if not root or not list or not firstRow or not tile or not list:IsA("ScrollingFrame") then
		return
	end
	ui.root, ui.list = root, list
	ui.rootHome = root.Position
	ui.tileTemplate = tile:Clone()
	tilesPerRow = 0
	for _, child in firstRow:GetChildren() do
		if child.Name == "Weapon_label" then
			tilesPerRow += 1
		end
	end
	tilesPerRow = math.max(1, tilesPerRow)
	local rowTemplate = firstRow:Clone()
	for _, child in rowTemplate:GetChildren() do
		if child.Name == "Weapon_label" then
			child:Destroy()
		end
	end
	ui.rowTemplate = rowTemplate
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local layout = list:FindFirstChildOfClass("UIListLayout")
	if layout then
		fitRowGap(list, layout)
		fitCanvas(list, layout)
	end
	-- Sits beside the root, not in it: the root's UIListLayout would stack it above the tiles.
	local dismiss: TextButton = UiTheme.New("TextButton", {
		Name = "Dismiss",
		Text = "",
		-- Screen-sized: a gamepad's selection landing here would close the grid on A.
		Selectable = false,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = root.ZIndex - 1,
	}, gui)
	dismiss.Activated:Connect(function()
		HudWeapons.SetGridOpen(false)
	end)
	ui.dismiss = dismiss
	for _, id in ArenaArsenal.Ordered() do
		local made = makeTile(ui.tileTemplate :: ImageLabel, id)
		if made then
			tiles[id] = made
		end
	end
	root.Visible = false
end

local function bindToggle(button: GuiButton)
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		local open = not HudWeapons.IsOpen()
		if open then
			Sfx.Play("Weapon_Select")
		end
		HudWeapons.SetGridOpen(open)
	end)
end

local statsHome: { size: UDim2, position: UDim2 }? = nil

local function fitStats(stats: GuiObject)
	local camera = Workspace.CurrentCamera
	local button = stats.Parent
	if not camera or not button or not button:IsA("GuiObject") then
		return
	end
	local home = statsHome or { size = stats.Size, position = stats.Position }
	statsHome = home
	local screen = camera.ViewportSize
	local height = math.clamp(screen.Y * STATS_SCREEN_SHARE, STATS_MIN_HEIGHT, STATS_MAX_HEIGHT)
	local authored = button.AbsoluteSize.Y * home.size.Y.Scale + home.size.Y.Offset
	if authored <= 0 then
		return
	end
	local grow = height / authored
	local size = home.size
	stats.Size = UDim2.new(size.X.Scale * grow, size.X.Offset * grow, size.Y.Scale * grow, size.Y.Offset * grow)
	-- A bigger card over a button near the screen's side would hang off it: slide it back in. Worked out from the
	-- button, since the card's own absolute box is not laid out again until the next frame.
	local width = (button.AbsoluteSize.X * size.X.Scale + size.X.Offset) * grow
	local anchorX = button.AbsolutePosition.X + button.AbsoluteSize.X * home.position.X.Scale + home.position.X.Offset
	local left = anchorX - width * stats.AnchorPoint.X
	local right = left + width
	local shift = math.max(0, STATS_EDGE - left) - math.max(0, right - (screen.X - STATS_EDGE))
	stats.Position = home.position + UDim2.fromOffset(shift, 0)
	local blurb = stats:FindFirstChild("stats_blurb", true)
	if blurb and blurb:IsA("TextLabel") then
		blurb.TextScaled = false
		blurb.TextWrapped = true
		blurb.TextSize = math.max(9, math.floor(height * BLURB_TEXT_SHARE))
	end
end

local function showStats(open: boolean)
	local stats = ui.stats
	if not stats or stats.Visible == open then
		return
	end
	stats.Visible = open
	if open then
		fitStats(stats)
		HudFx.Pop(stats, Inventory.StatsPop)
	end
end

-- Hover shows the stats; a tap toggles them, since touch screens have no hover.
-- The stone takes the selected weapon's colour: a light tint at rest, the full colour on hover. The art is
-- dark, so a tint recolours it rather than brightening it.
local function bindTint(button: GuiButton): (boolean) -> ()
	local plate = if button:IsA("ImageButton") then button else nil
	local plateColor = if plate then plate.ImageColor3 else Palette.White
	local labels: { TextLabel } = {}
	for _, path in { "weapon_header", "selected_tile/name_label" } do
		local label = HudWidgets.Find(button, path)
		if label and label:IsA("TextLabel") then
			table.insert(labels, label)
		end
	end
	local rest: { [TextLabel]: Color3 } = {}
	for _, label in labels do
		rest[label] = label.TextColor3
	end
	return function(lit: boolean)
		local weapon = WeaponConfig.Weapons[HudState.selectedWeapon]
		local color = if weapon then tileColor(weapon.id) else plateColor
		if plate then
			UiTheme.Tween(plate, Motion.HoverSeconds, {
				ImageColor3 = if lit then color else plateColor:Lerp(color, Inventory.ButtonRestTint),
			})
		end
		local textColor = color:Lerp(Palette.White, Inventory.ButtonTextTint)
		for _, label in labels do
			UiTheme.Tween(label, Motion.HoverSeconds, { TextColor3 = if lit then textColor else rest[label] })
		end
	end
end

local function bindStats(button: GuiButton)
	HudFx.Hover(button)
	local tint = bindTint(button)
	ui.tint = tint
	button.MouseEnter:Connect(function()
		buttonHovered = true
		tint(true)
		showStats(true)
	end)
	button.MouseLeave:Connect(function()
		buttonHovered = false
		tint(false)
		showStats(false)
	end)
	-- A tap toggles the card (touch has no hover); with a mouse it follows the hover, and a click opens the grid instead.
	button.Activated:Connect(function()
		local stats = ui.stats
		showStats(InputMode.IsTouch() and not (stats and stats.Visible))
	end)
end

local function paintStats(weapon: WeaponConfig.Weapon)
	local stats = ui.stats
	if not stats then
		return
	end
	local function set(name: string, text: string)
		local label = stats:FindFirstChild(name, true)
		if label and label:IsA("TextLabel") then
			label.Text = text
		end
	end
	set("stats_name", string.upper(weapon.name))
	set("stats_rarity", rarityName(weapon))
	set("stats_blurb", weapon.blurb)
	set("stats_damage", tostring(weapon.damage))
	set("stats_radius", tostring(weapon.radius))
	set("stats_ammo", ammoText(weapon, HudState.lastAmmo[weapon.id] or 0))
	local rarity = stats:FindFirstChild("stats_rarity", true)
	if rarity and rarity:IsA("TextLabel") then
		rarity.TextColor3 = ArenaArsenal.RarityColor(weapon.id)
	end
end

function HudWeapons.BindButtons(weaponButton: GuiButton?, inventoryButton: GuiButton?)
	if weaponButton then
		ui.button = weaponButton
		local face = HudWidgets.Find(weaponButton, "selected_tile")
		ui.face = face
		ui.name = face and HudWidgets.Find(face, "name_label")
		ui.ammo = face and HudWidgets.Find(face, "number_label")
		ui.pips = if face then findPips(face) else {}
		ui.stats = HudWidgets.Find(weaponButton, "weapon_stats")
		bindStats(weaponButton)
	end
	if inventoryButton then
		bindToggle(inventoryButton)
	end
end

-- Mirrors the server's ammo table exactly: a missing key means the weapon did not come to this match.
local function ammoChanged(ammo: { [string]: number }): boolean
	local lastAmmo = HudState.lastAmmo
	local dirty = false
	for id in WeaponConfig.Weapons do
		local count = ammo[id]
		if lastAmmo[id] ~= count then
			lastAmmo[id] = count
			dirty = true
		end
	end
	if ArenaArsenal.version ~= shownUnlocks then
		shownUnlocks = ArenaArsenal.version
		dirty = true
	end
	return dirty
end

local function rowAt(index: number): Frame?
	local existing = rows[index]
	if existing then
		return existing
	end
	local template, list = ui.rowTemplate, ui.list
	if not template or not list then
		return nil
	end
	local row = template:Clone()
	row.Name = `Row{index}`
	row.LayoutOrder = index
	row.Parent = list
	rows[index] = row
	return row
end

local function layoutTiles(available: { string })
	local key = table.concat(available, ",")
	if key == layoutKey then
		return
	end
	layoutKey = key
	shownOrder = table.clone(available)
	for _, tile in tiles do
		tile.root.Parent = nil
	end
	for index, id in available do
		local tile = tiles[id]
		local row = rowAt(math.ceil(index / tilesPerRow))
		if tile and row then
			tile.root.LayoutOrder = index
			tile.root.Parent = row
		end
	end
	for index = #rows, math.ceil(#available / tilesPerRow) + 1, -1 do
		rows[index]:Destroy()
		rows[index] = nil
	end
end

local function paintTiles(weaponId: string)
	local available = {}
	for _, id in ArenaArsenal.Ordered() do
		if tiles[id] and ArenaArsenal.IsAvailable(id, HudState.lastAmmo) then
			table.insert(available, id)
		end
	end
	layoutTiles(available)
	for _, id in available do
		local tile = tiles[id]
		local stocked = HudWeapons.HasAmmo(id)
		local fade = if stocked then 0 else Inventory.EmptyFade
		tile.count.Text = ammoText(WeaponConfig.Weapons[id], HudState.lastAmmo[id] or 0)
		tile.root.ImageTransparency = fade
		tile.name.TextTransparency = fade
		tile.count.TextTransparency = fade
		paintRender(tile.root, id, fade)
		if id ~= hoveredId then
			tile.root.ImageColor3 = restingColor(id)
		end
		UiTheme.Tween(tile.pop, Motion.HoverSeconds, { Value = if id == weaponId then Inventory.SelectedScale else 1 })
	end
end

function HudWeapons.Paint(view: HudTypes.View)
	local ammoDirty = ammoChanged(view.ammo)
	if not HudState.Changed("weapon", view.weaponId) and not ammoDirty then
		return
	end
	HudState.selectedWeapon = view.weaponId
	local weapon = WeaponConfig.Weapons[view.weaponId]
	if not weapon then
		return
	end
	local fade = if HudWeapons.HasAmmo(weapon.id) then 0 else Inventory.EmptyFade
	if ui.face then
		paintIcon(ui.face, tileColor(weapon.id))
		paintRender(ui.face, weapon.id, fade)
	end
	if ui.tint then
		ui.tint(buttonHovered)
	end
	if ui.name then
		HudWidgets.SetText(ui.name, string.upper(weapon.name))
		ui.name.TextTransparency = fade
	end
	if ui.ammo then
		HudWidgets.SetText(ui.ammo, ammoText(weapon, HudState.lastAmmo[weapon.id] or 0))
		ui.ammo.TextTransparency = fade
	end
	showLevel(ui.pips, levelOf(weapon.id))
	paintStats(weapon)
	paintTiles(view.weaponId)
	if weapon.id ~= HudState.shownWeapon then
		if HudState.shownWeapon ~= "" and ui.button then
			HudFx.Punch(ui.button, Motion.WeaponPunch)
		end
		HudState.shownWeapon = weapon.id
	end
end

function HudWeapons.Reset()
	layoutKey = ""
	for _, tile in tiles do
		tile.root.Parent = nil
	end
	for index = #rows, 1, -1 do
		rows[index]:Destroy()
		rows[index] = nil
	end
end

return HudWeapons
