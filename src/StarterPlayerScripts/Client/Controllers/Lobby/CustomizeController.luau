--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local PremiumShopConfig = require(ReplicatedStorage.Shared.Config.PremiumShopConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local CardKit = require(script.Parent:WaitForChild("CardKit"))
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local ShopText = require(script.Parent.Parent:WaitForChild("Shop"):WaitForChild("ShopText"))

local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local EquipLoadout = Packet("EquipLoadout")
local PromptProduct = Packet("PromptProduct")

local PANEL_NAME = "Customize"
local GUI_NAME = "LobbyTanks"
local ROOT_NAME = "Garage"
-- The authored strip holds sample cards; the first one (the child holding this) becomes the template.
local CARD_MARKER = "option_view"
-- Set in Studio on panel art: the width its slices were drawn for. The art is 9-sliced, and its slices are scaled
-- with the panel so corners and headers keep their proportions at any screen size.
local SLICE_WIDTH_ATTRIBUTE = "SliceWidth"
-- Set in Studio on the Garage frame: the camera's field of view while it is open, so the lobby tank fills the middle.
local CAMERA_FOV_ATTRIBUTE = "CameraFov"
-- Set in Studio on the Garage root: the share of the screen's height the lobby tank fills while the panel is open,
-- and where its centre sits (0..1 across, 0..1 down), so it stands clear of the info text and the dock.
local TANK_FILL_ATTRIBUTE = "TankFill"
local TANK_SCREEN_ATTRIBUTE = "TankScreen"
local TANK_VIEW_NAME = "PlayerTankView"
-- The tank turns three-quarter on, so its whole length (barrel included) must fit across this share of the screen.
local TANK_WIDTH_SHARE = 0.5
-- Dragging across the world spins the tank; a drag this many pixels long no longer counts as a click on it.
local DRAG_RADIANS_PER_PIXEL = 0.012
local DRAG_CLICK_PIXELS = 8
local ZOOM = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SCROLL = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- Set on the tabs frame in Studio: the open tab swaps to this image.
local ACTIVE_IMAGE_ATTRIBUTE = "ActiveImage"
local ACTIVE_OUTLINE_NAME = "ActiveOutline"
local INACTIVE_TAB_DARKEN = 0.35
local INACTIVE_TAB_SCALE = 0.92
local TAB_SECONDS = 0.18
local NAME_POP = 1.08
local EQUIP_POP = 1.12
-- Each part of the screen slides in from (and back out to) this offset from its edge.
local SLIDES: { [string]: UDim2 } = {
	info_card = UDim2.fromScale(-0.45, 0),
	dock = UDim2.fromScale(0, 0.35),
	action_button = UDim2.fromScale(0.35, 0),
	buy_button = UDim2.fromScale(0.35, 0),
	close = UDim2.fromScale(0, -0.2),
}
local SLIDE_STEP = 0.05
local CARD_TANK_DISTANCE = 1.3
local LOCKED_DARKEN = 0.45
local LOCKED_GLYPH = 0.6
local LOCKED_VIEW = Color3.fromRGB(45, 45, 55)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local TABS: { TabInfo } = {
	{ id = "Skins", button = "tab_skins", kind = "Skin", label = "SKINS", crates = "SKIN CRATES" },
	{ id = "Blasts", button = "tab_blasts", kind = "Explosion", label = "BLASTS", crates = "BLAST CRATES" },
}

type TabId = "Skins" | "Blasts"
type TabInfo = { id: TabId, button: string, kind: CardKit.CosmeticKind, label: string, crates: string }
type Action = { text: string, active: boolean, run: () -> () }
type Option = {
	id: string,
	name: string,
	badge: string,
	tier: string,
	tierColor: Color3,
	tint: Color3,
	blurb: string,
	status: string,
	owned: boolean,
	equipped: boolean,
	skinId: string?,
	glyph: string?,
	glyphColor: Color3?,
	action: Action,
	-- Set for a skin sold for Robux that the player does not own: the buy button shows instead of the action.
	price: number?,
}
type Cosmetic = { id: string, name: string, blurb: string, tier: string, unlockLevel: number? }
type Tab = { button: GuiButton, image: string, color: Color3, scale: UIScale }
type Details = {
	info: GuiObject,
	name: TextLabel?,
	tier: TextLabel?,
	tierChip: GuiObject?,
	blurb: TextLabel?,
	glyph: TextLabel?,
	status: TextLabel?,
	lockIcon: GuiObject?,
	ownedIcon: GuiObject?,
}

local CustomizeController = {}

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local actionJanitor = Janitor.new()
local root: GuiObject? = nil
local list: ScrollingFrame? = nil
local template: GuiObject? = nil
local summaryText: TextLabel? = nil
local activeImage: string? = nil
local details: Details? = nil
local tabs: { [TabId]: Tab } = {}
local currentTab: TabId = "Skins"
local cosmetics: { [string]: any }? = nil
local selected: { [TabId]: string } = {}
local shown: { Option } = {}
local cards: { [string]: GuiObject } = {}
local shownKey: string? = nil
local equipping: string? = nil
local buyButton: GuiButton? = nil
local buying: string? = nil
local zoomTween: Tween? = nil
local restore: { fov: number, cframe: CFrame }? = nil
local drag = { active = false, lastX = 0, travelled = 0 }

local function tabInfo(tab: TabId): TabInfo
	for _, info in TABS do
		if info.id == tab then
			return info
		end
	end
	return TABS[1]
end

local function cosmeticList(kind: CardKit.CosmeticKind): { Cosmetic }
	local items: { Cosmetic } = {}
	if kind == "Skin" then
		for _, skin in SkinConfig.Skins do
			table.insert(items, {
				id = skin.id,
				name = skin.name,
				blurb = if skin.extra then `{skin.description} {skin.extra}` else skin.description,
				tier = skin.tier :: string,
				unlockLevel = skin.unlockLevel,
			})
		end
	else
		for _, blast in ExplosionConfig.Explosions do
			table.insert(items, {
				id = blast.id,
				name = blast.name,
				blurb = blast.description,
				tier = blast.tier :: string,
				unlockLevel = blast.unlockLevel,
			})
		end
	end
	return items
end

local function optionsFor(tab: TabId): { Option }
	local data = cosmetics
	if not data then
		return {}
	end
	local info = tabInfo(tab)
	local isSkin = info.kind == "Skin"
	local rows = data[if isSkin then "skins" else "explosions"]
	local owns: { [string]: boolean } = {}
	if type(rows) == "table" then
		for _, row in rows do
			if type(row) == "table" and type(row.id) == "string" then
				owns[row.id] = row.owned == true
			end
		end
	end
	local equippedId = if isSkin then data.equippedSkin else data.equippedExplosion
	local options = {}
	for _, item in cosmeticList(info.kind) do
		local owned = owns[item.id] == true
		local equipped = owned and equippedId == item.id
		local tierColor = SkinConfig.TierColors[item.tier :: any] or WHITE
		local product = if isSkin then PremiumShopConfig.SkinProducts[item.id] else nil
		local tierInfo = if product then PremiumShopConfig.SkinTiers[product.Tier] else nil
		local price = if product and not owned
			then ShopText.RobuxPrice(product.Product, if tierInfo then tierInfo.Robux else 0)
			else nil
		local status: string, badge: string, action: Action
		if equipped then
			status, badge = "EQUIPPED", string.upper(item.tier)
			action = { text = "EQUIPPED", active = false, run = function() end }
		elseif owned then
			status, badge = "OWNED", string.upper(item.tier)
			action = {
				text = "EQUIP",
				active = true,
				run = function()
					equipping = item.id
					EquipLoadout:Fire({ kind = info.kind, id = item.id })
				end,
			}
		elseif price then
			status, badge = `BUY OR WIN FROM {info.crates}`, Format.Robux(price)
			action = { text = "BUY", active = true, run = function() end }
		elseif item.unlockLevel then
			status, badge = `REACH LEVEL {item.unlockLevel}`, `LVL {item.unlockLevel}`
			action = { text = `LEVEL {item.unlockLevel}`, active = false, run = function() end }
		else
			status, badge = `WIN IT FROM {info.crates}`, "CRATE"
			action = {
				text = "GET",
				active = true,
				run = function()
					local shop = Loader.LobbyShopController
					if shop then
						shop:ShowCrates()
					end
				end,
			}
		end
		local glyph: string?, glyphColor: Color3? = nil, nil
		if not isSkin then
			glyph, glyphColor = CardKit.BlastGlyphs(item.id)
		end
		table.insert(options, {
			id = item.id,
			name = string.upper(item.name),
			badge = badge,
			tier = string.upper(item.tier),
			tierColor = tierColor,
			tint = if owned then tierColor else tierColor:Lerp(BLACK, LOCKED_DARKEN),
			blurb = item.blurb,
			status = status,
			owned = owned,
			equipped = equipped,
			skinId = if isSkin then item.id else nil,
			glyph = glyph,
			glyphColor = glyphColor,
			action = action,
			price = price,
		})
	end
	return options
end

local function selectedOption(): Option?
	local id = selected[currentTab]
	for _, option in shown do
		if option.id == id then
			return option
		end
	end
	for _, option in shown do
		if option.equipped then
			selected[currentTab] = option.id
			return option
		end
	end
	local first = shown[1]
	if first then
		selected[currentTab] = first.id
	end
	return first
end

local function paintCard(card: GuiObject, option: Option)
	if card:IsA("ImageButton") then
		card.ImageColor3 = option.tint
	end
	CardKit.SetText(card, "name_text", option.name)
	CardKit.SetText(card, "level_text", option.badge)
	local icon = card:FindFirstChild("option_icon", true)
	local pictured = CardKit.SkinIcon(icon, option.skinId)
	if pictured and icon and icon:IsA("ImageLabel") then
		icon.ImageColor3 = if option.owned then WHITE else LOCKED_VIEW
	end
	local view = card:FindFirstChild("option_view", true)
	if view and view:IsA("ViewportFrame") then
		local skinId = option.skinId
		view.Visible = not pictured and skinId ~= nil and CardKit.ShowTank(view, skinId, CARD_TANK_DISTANCE)
		view.ImageColor3 = if option.owned then WHITE else LOCKED_VIEW
	end
	local glyph = CardKit.Text(card, "glyph_text")
	if glyph then
		glyph.Visible = option.glyph ~= nil
		glyph.Text = option.glyph or ""
		glyph.TextColor3 = option.glyphColor or WHITE
		glyph.TextTransparency = if option.owned then 0 else LOCKED_GLYPH
	end
	CardKit.Show(card, "lock_icon", not option.owned)
end

local function paintHighlights(current: Option?)
	for _, option in shown do
		local card = cards[option.id]
		if not card then
			continue
		end
		local stroke = card:FindFirstChild("select_stroke")
		if stroke and stroke:IsA("UIStroke") then
			stroke.Enabled = current ~= nil and option.id == current.id
		end
		CardKit.Show(card, "equipped_icon", option.equipped)
		if option.equipped and option.id == equipping then
			equipping = nil
			UiMotion.Pop(card, EQUIP_POP)
		end
	end
end

local function setText(label: TextLabel?, text: string, color: Color3?)
	if not label then
		return
	end
	label.Text = text
	if color then
		label.TextColor3 = color
	end
end

local function paintDetails(option: Option?)
	actionJanitor:Cleanup()
	local ui, frame = details, root
	if not ui or not frame then
		return
	end
	local price = if option then option.price else nil
	ui.info.Visible = option ~= nil
	CardKit.Show(frame, "action_button", option ~= nil and price == nil)
	buying = if option and price then option.id else nil
	local buy = buyButton
	if buy then
		buy.Visible = price ~= nil
		CardKit.SetText(buy, "button_text", if price then `BUY {Format.Comma(price)}` else "")
	end
	if not option then
		return
	end
	setText(ui.name, option.name)
	-- The rarity reads as a chip in the tier colour when the panel has one, else as coloured text.
	if ui.tierChip then
		setText(ui.tier, option.tier)
		ui.tierChip.BackgroundColor3 = option.tierColor
	else
		setText(ui.tier, option.tier, option.tierColor)
	end
	setText(ui.blurb, option.blurb)
	setText(ui.status, option.status)
	if ui.lockIcon then
		ui.lockIcon.Visible = not option.owned
	end
	if ui.ownedIcon then
		ui.ownedIcon.Visible = option.owned
	end
	CardKit.SetButton(frame, option.action.text, option.action.active, option.action.run, actionJanitor)
	local glyph = ui.glyph
	if glyph then
		glyph.Visible = option.glyph ~= nil
		glyph.Text = option.glyph or ""
		glyph.TextColor3 = option.glyphColor or WHITE
	end
end

local function previewTank(option: Option?)
	local lobbyTank = Loader.LobbyTankController
	if lobbyTank then
		lobbyTank:Preview(if option then option.skinId else nil)
	end
end

local function paintSummary()
	local label = summaryText
	if not label then
		return
	end
	local owned = 0
	for _, option in shown do
		if option.owned then
			owned += 1
		end
	end
	label.Text = if #shown == 0 then "LOADING..." else `{tabInfo(currentTab).label} OWNED: {owned}/{#shown}`
end

local function rebuildCards()
	local scroller, card = list, template
	if not scroller or not card then
		return
	end
	local parts = { currentTab }
	for _, option in shown do
		table.insert(parts, `{option.id}:{option.owned}:{option.badge}`)
	end
	local key = table.concat(parts, ",")
	if key == shownKey then
		return
	end
	shownKey = key
	cardJanitor:Cleanup()
	table.clear(cards)
	for index, option in shown do
		local clone = CardKit.Clone(card, scroller, index, cardJanitor)
		paintCard(clone, option)
		cards[option.id] = clone
		if clone:IsA("GuiButton") then
			cardJanitor:Add(clone.Activated:Connect(function()
				CustomizeController:Select(option.id)
			end), "Disconnect")
		end
	end
end

-- Cards are only rebuilt when what they show changes; a new selection or equip only repaints the highlights.
function CustomizeController:Refresh()
	if not root or not root.Visible then
		return
	end
	shown = optionsFor(currentTab)
	paintSummary()
	rebuildCards()
	local option = selectedOption()
	paintHighlights(option)
	paintDetails(option)
	previewTank(option)
end

local function scrollTo(id: string?)
	local scroller = list
	local card = if id then cards[id] else nil
	if not scroller or not card then
		return
	end
	local left = card.AbsolutePosition.X - scroller.AbsolutePosition.X
	local right = left + card.AbsoluteSize.X
	local window = scroller.AbsoluteWindowSize.X
	if left >= 0 and right <= window then
		return
	end
	local target = scroller.CanvasPosition.X + left - (window - card.AbsoluteSize.X) / 2
	local limit = math.max(0, scroller.AbsoluteCanvasSize.X - window)
	TweenService:Create(scroller, SCROLL, { CanvasPosition = Vector2.new(math.clamp(target, 0, limit), 0) }):Play()
end

-- Freshly rebuilt cards are only laid out on the next frame, so a scroll right after a rebuild waits for it.
local function scrollSoon(id: string?)
	task.spawn(function()
		RunService.Heartbeat:Wait()
		scrollTo(id)
	end)
end

function CustomizeController:Select(id: string)
	if selected[currentTab] == id then
		return
	end
	selected[currentTab] = id
	CustomizeController:Refresh()
	scrollTo(id)
	local ui = details
	if ui and ui.name then
		UiMotion.Pop(ui.name, NAME_POP)
	end
end

local function step(delta: number)
	local count = #shown
	if count == 0 then
		return
	end
	local index = 1
	for i, option in shown do
		if option.id == selected[currentTab] then
			index = i
		end
	end
	CustomizeController:Select(shown[(index - 1 + delta) % count + 1].id)
end

local function paintTabs()
	local info = TweenInfo.new(TAB_SECONDS, Enum.EasingStyle.Quad)
	for id, tab in tabs do
		local active = id == currentTab
		local outline = tab.button:FindFirstChild(ACTIVE_OUTLINE_NAME)
		if outline and outline:IsA("UIStroke") then
			outline.Enabled = active
		end
		if tab.button:IsA("ImageButton") then
			if activeImage then
				tab.button.Image = if active then activeImage else tab.image
			else
				local color = if active then tab.color else tab.color:Lerp(BLACK, INACTIVE_TAB_DARKEN)
				TweenService:Create(tab.button, info, { ImageColor3 = color }):Play()
			end
		end
		TweenService:Create(tab.scale, info, { Scale = if active then 1 else INACTIVE_TAB_SCALE }):Play()
	end
end

local function staggerCards()
	local scroller = list
	if scroller then
		UiMotion.Stagger(CardKit.Cards(scroller))
	end
end

local function selectTab(id: TabId)
	currentTab = id
	paintTabs()
	if list then
		list.CanvasPosition = Vector2.zero
	end
	CustomizeController:Refresh()
	scrollSoon(selected[currentTab])
	staggerCards()
end

local function zoomTo(camera: Camera, fov: number, cframe: CFrame?): Tween
	if zoomTween then
		zoomTween:Cancel()
	end
	local goal: { [string]: any } = { FieldOfView = fov }
	if cframe then
		goal.CFrame = cframe
	end
	local tween = TweenService:Create(camera, ZOOM, goal)
	zoomTween = tween
	tween:Play()
	return tween
end

-- The tank's middle, height and longest reach across (its footprint's diagonal, so any turn fits): it stands on its
-- marker, sized by its own model when that is built.
local function tankBounds(): (Vector3?, number, number)
	local spot = Maps.LobbyPlayerTank()
	if not spot then
		return nil, 0, 0
	end
	local view = Workspace:FindFirstChild(TANK_VIEW_NAME)
	local mesh = view and view:FindFirstChildOfClass("Model")
	local size = if mesh then mesh:GetExtentsSize() else Vector3.new(spot.Size.X, spot.Size.X * 0.6, spot.Size.Z)
	local base = spot.Position - Vector3.new(0, spot.Size.Y / 2, 0)
	return base + Vector3.new(0, size.Y / 2, 0), size.Y, math.sqrt(size.X * size.X + size.Z * size.Z)
end

-- Keeps the lobby view's direction and moves the camera so the tank fills TankFill of the screen's height with its
-- middle at TankScreen.
local function framing(camera: Camera, fov: number): CFrame?
	local frame = root
	local fill = frame and frame:GetAttribute(TANK_FILL_ATTRIBUTE)
	local screen = frame and frame:GetAttribute(TANK_SCREEN_ATTRIBUTE)
	local center, height, reach = tankBounds()
	if type(fill) ~= "number" or fill <= 0 or typeof(screen) ~= "Vector2" or not center then
		return nil
	end
	local orientation = camera.CFrame.Rotation
	local tanHalf = math.tan(math.rad(fov / 2))
	local viewport = camera.ViewportSize
	local aspect = viewport.X / math.max(1, viewport.Y)
	local distance = math.max(height / (fill * 2 * tanHalf), reach / (TANK_WIDTH_SHARE * 2 * tanHalf * aspect))
	local viewHeight = 2 * distance * tanHalf
	local viewWidth = viewHeight * aspect
	local aim = center
		- orientation.RightVector * (screen.X - 0.5) * viewWidth
		+ orientation.UpVector * (screen.Y - 0.5) * viewHeight
	return CFrame.new(aim - orientation.LookVector * distance) * orientation
end

local function zoomIn()
	local fov = root and root:GetAttribute(CAMERA_FOV_ATTRIBUTE)
	local camera = Workspace.CurrentCamera
	if type(fov) ~= "number" or not camera or camera.CameraType ~= Enum.CameraType.Scriptable then
		return
	end
	restore = restore or { fov = camera.FieldOfView, cframe = camera.CFrame }
	zoomTo(camera, fov, framing(camera, fov))
end

-- A camera that has moved on meanwhile (a match taking it over) keeps the view it was given.
local function zoomOut()
	local fov = root and root:GetAttribute(CAMERA_FOV_ATTRIBUTE)
	local saved, camera = restore, Workspace.CurrentCamera
	restore = nil
	if not saved or not camera or type(fov) ~= "number" then
		return
	end
	local current = camera.FieldOfView
	local takenOver = camera.CameraType ~= Enum.CameraType.Scriptable
		or current < math.min(saved.fov, fov) - 0.01
		or current > math.max(saved.fov, fov) + 0.01
	if takenOver then
		if zoomTween then
			zoomTween:Cancel()
		end
		return
	end
	zoomTo(camera, saved.fov, saved.cframe)
end

local function open()
	local frame = root
	if not frame then
		return
	end
	frame.Visible = true
	table.clear(selected)
	RequestCosmetics:Fire({})
	paintTabs()
	if list then
		list.CanvasPosition = Vector2.zero
	end
	CustomizeController:Refresh()
	staggerCards()
	zoomIn()
	scrollSoon(selected[currentTab])
end

local function slides(): { UiMotion.Slide }
	local list: { UiMotion.Slide } = {}
	local frame = root
	for name, from in SLIDES do
		local part = frame and frame:FindFirstChild(name)
		if part and part:IsA("GuiObject") then
			table.insert(list, { target = part, from = from, delay = #list * SLIDE_STEP })
		end
	end
	return list
end

local function close()
	zoomOut()
	if root then
		root.Visible = false
	end
	drag.active = false
	local lobbyTank = Loader.LobbyTankController
	if lobbyTank then
		lobbyTank:Preview(nil)
		lobbyTank:ResetSpin()
	end
end

function CustomizeController:Show(tab: string?)
	for _, info in TABS do
		if info.id == tab then
			currentTab = info.id
		end
	end
	if LobbyPanels.Current() == PANEL_NAME then
		selectTab(currentTab)
		return
	end
	local lobby = Loader.LobbyController
	if lobby then
		lobby:OpenDesigned(PANEL_NAME)
	end
end

local function bindTabs(frame: Instance)
	local tabsFrame = frame:FindFirstChild("tabs", true)
	local image = tabsFrame and tabsFrame:GetAttribute(ACTIVE_IMAGE_ATTRIBUTE)
	activeImage = if type(image) == "string" and image ~= "" then image else nil
	for _, info in TABS do
		local button = frame:FindFirstChild(info.button, true)
		if not button or not button:IsA("GuiButton") then
			continue
		end
		-- Its own UIScale also keeps UiMotion's hover grow off the tab, as on the Settings tabs.
		local scale = button:FindFirstChildOfClass("UIScale")
		if not scale then
			local created = Instance.new("UIScale")
			created.Name = "Tab"
			created.Parent = button
			scale = created
		end
		tabs[info.id] = {
			button = button,
			image = if button:IsA("ImageButton") then button.Image else "",
			color = if button:IsA("ImageButton") then button.ImageColor3 else WHITE,
			scale = scale :: UIScale,
		}
		janitor:Add(button.Activated:Connect(function()
			selectTab(info.id)
		end), "Disconnect")
	end
end

local function bindSlices(art: Instance)
	local width = art:GetAttribute(SLICE_WIDTH_ATTRIBUTE)
	if not art:IsA("ImageLabel") or type(width) ~= "number" or width <= 0 then
		return
	end
	local function fit()
		if art.AbsoluteSize.X > 0 then
			art.SliceScale = art.AbsoluteSize.X / width
		end
	end
	fit()
	janitor:Add(art:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit), "Disconnect")
end

local function bindDetails(frame: Instance): Details?
	local info = frame:FindFirstChild("info_card")
	if not info or not info:IsA("GuiObject") then
		warn(`[CustomizeController] {GUI_NAME}/{ROOT_NAME} is missing info_card`)
		return nil
	end
	for direction, buttonName in { [-1] = "left_button", [1] = "right_button" } do
		local arrow = frame:FindFirstChild(buttonName, true)
		if arrow and arrow:IsA("GuiButton") then
			janitor:Add(arrow.Activated:Connect(function()
				step(direction)
			end), "Disconnect")
		end
	end
	return {
		info = info,
		name = CardKit.Text(info, "name_text"),
		tier = CardKit.Text(info, "tier_text"),
		tierChip = info:FindFirstChild("tier_chip", true) :: GuiObject?,
		blurb = CardKit.Text(info, "blurb_text"),
		glyph = CardKit.Text(info, "glyph_text"),
		status = CardKit.Text(info, "status_text"),
		lockIcon = info:FindFirstChild("lock_icon", true) :: GuiObject?,
		ownedIcon = info:FindFirstChild("owned_icon", true) :: GuiObject?,
	}
end

-- The first authored card becomes the template, kept out of the panel so UiMotion never binds it (a clone of a bound
-- button gets no hover feedback); the other samples are only there to show the strip in Studio.
local function captureTemplate(scroller: ScrollingFrame): GuiObject?
	local found: GuiObject? = nil
	for _, item in scroller:GetChildren() do
		if item:IsA("GuiObject") and item:FindFirstChild(CARD_MARKER) then
			if not found or item.LayoutOrder < found.LayoutOrder then
				found = item
			end
		end
	end
	if not found then
		return nil
	end
	local card = found:Clone()
	for _, item in scroller:GetChildren() do
		if item:IsA("GuiObject") and item:FindFirstChild(CARD_MARKER) then
			item:Destroy()
		end
	end
	local view = card:FindFirstChild(CARD_MARKER)
	local sampleModels: { Instance } = if view then view:GetChildren() else {}
	for _, item in sampleModels do
		if item:IsA("Model") or item:IsA("Camera") then
			item:Destroy()
		end
	end
	return card
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local scroller = frame and frame:FindFirstChild("list", true)
	if not frame or not frame:IsA("GuiObject") or not scroller or not scroller:IsA("ScrollingFrame") then
		warn(`[CustomizeController] {GUI_NAME}/{ROOT_NAME} is missing its list`)
		return false
	end
	local card = captureTemplate(scroller)
	if not card then
		warn(`[CustomizeController] {GUI_NAME}/{ROOT_NAME}/list has no card holding {CARD_MARKER}`)
		return false
	end
	janitor:Add(card, "Destroy")
	frame.Visible = false
	root = frame
	list = scroller
	template = card
	summaryText = CardKit.Text(frame, "summary_text")
	details = bindDetails(frame)
	bindTabs(frame)
	for _, art in frame:GetDescendants() do
		bindSlices(art)
	end
	-- Bound before the first open, so cards cloned in get their press scale before the stagger adds its own.
	UiMotion.Buttons(frame)
	-- Cards are sized from the strip's height, which the automatic canvas size does not follow, so the canvas
	-- width is set from the laid-out cards instead.
	local layout = scroller:FindFirstChildOfClass("UIListLayout")
	local padding = scroller:FindFirstChildOfClass("UIPadding")
	if layout then
		local function fitCanvas()
			local edges = if padding then padding.PaddingLeft.Offset + padding.PaddingRight.Offset else 0
			scroller.CanvasSize = UDim2.fromOffset(layout.AbsoluteContentSize.X + edges, 0)
		end
		fitCanvas()
		janitor:Add(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitCanvas), "Disconnect")
	end
	local buy = frame:FindFirstChild("buy_button")
	if buy and buy:IsA("GuiButton") then
		buyButton = buy
		janitor:Add(buy.Activated:Connect(function()
			if buying then
				PromptProduct:Fire({ kind = "skin", id = buying })
			end
		end), "Disconnect")
	end
	local closeButton = frame:FindFirstChild("close", true)
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

-- The lobby tank has no button of its own, so a click on it in the world opens the panel.
local function isPress(input: InputObject): boolean
	local kind = input.UserInputType
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

-- While the garage is open, dragging across the world (not over its panels) spins the tank.
local function onWorldPress(input: InputObject, processed: boolean)
	local frame = root
	if processed or not isPress(input) or not frame or not frame.Visible then
		return
	end
	drag.active, drag.lastX, drag.travelled = true, input.Position.X, 0
end

local function onWorldMove(input: InputObject)
	local kind = input.UserInputType
	if not drag.active or (kind ~= Enum.UserInputType.MouseMovement and kind ~= Enum.UserInputType.Touch) then
		return
	end
	local dx = input.Position.X - drag.lastX
	drag.lastX = input.Position.X
	drag.travelled += math.abs(dx)
	local lobbyTank = Loader.LobbyTankController
	if lobbyTank then
		lobbyTank:Spin(-dx * DRAG_RADIANS_PER_PIXEL)
	end
end

local function onWorldClick(input: InputObject, processed: boolean)
	if not isPress(input) then
		return
	end
	local dragged = drag.travelled > DRAG_CLICK_PIXELS
	drag.active, drag.travelled = false, 0
	if processed or dragged then
		return
	end
	local lobbyTank = Loader.LobbyTankController
	if lobbyTank and lobbyTank:HitTest(Vector2.new(input.Position.X, input.Position.Y)) then
		LobbyPanels.Toggle(PANEL_NAME)
	end
end

function CustomizeController:Init() end

function CustomizeController:Start()
	if not bind() then
		return
	end
	janitor:Add(cardJanitor, "Destroy")
	janitor:Add(actionJanitor, "Destroy")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		cosmetics = data
		CustomizeController:Refresh()
	end), "Disconnect")
	janitor:Add(UserInputService.InputBegan:Connect(onWorldPress), "Disconnect")
	janitor:Add(UserInputService.InputChanged:Connect(onWorldMove), "Disconnect")
	janitor:Add(UserInputService.InputEnded:Connect(onWorldClick), "Disconnect")
	ShopText.OnPricesChanged(function()
		CustomizeController:Refresh()
	end)
	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
		slides = slides,
		sharp = true,
	})
end

return CustomizeController
