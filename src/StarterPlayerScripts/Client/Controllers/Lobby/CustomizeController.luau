--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local CardKit = require(script.Parent:WaitForChild("CardKit"))
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local ClassSnapshot = Packet("ClassSnapshot")
local RequestClasses = Packet("RequestClasses")
local EquipClass = Packet("EquipClass")
local UnlockClass = Packet("UnlockClass")
local ClassResult = Packet("ClassResult")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local EquipLoadout = Packet("EquipLoadout")

local PANEL_NAME = "Customize"
local GUI_NAME = "LobbyTanks"
local ROOT_NAME = "Customize"
local LOADING = "LOADING..."
local EMPTY = "NOTHING HERE YET"

type TabId = "tanks" | "skins" | "blasts"
type TabUi = { button: GuiButton, outline: UIStroke?, scroll: ScrollingFrame, template: GuiObject }

local TAB_PARTS: { { id: TabId, button: string, scroll: string, template: string } } = {
	{ id = "tanks", button = "tab_tanks", scroll = "tanks_scroll", template = "tank_card" },
	{ id = "skins", button = "tab_skins", scroll = "skins_scroll", template = "skin_card" },
	{ id = "blasts", button = "tab_blasts", scroll = "blasts_scroll", template = "blast_card" },
}

local CustomizeController = {}

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local root: GuiObject? = nil
local emptyText: TextLabel? = nil
local tabs: { [TabId]: TabUi } = {}
local currentTab: TabId = "tanks"
local classes: { [string]: any }? = nil
local cosmetics: { [string]: any }? = nil

local function previewSkin(skinId: string?)
	local lobbyTank = Loader.LobbyTankController
	if lobbyTank then
		lobbyTank:Preview(skinId)
	end
end

local function classDetail(class: { [string]: any }): string
	if class.owned == true then
		return `LVL {tonumber(class.level) or 1}`
	end
	return string.upper(tostring(class.requirement or class.blurb or ""))
end

local function renderTanks(tab: TabUi): number
	local data = classes
	local list = if data and type(data.classes) == "table" then data.classes else {}
	local count = 0
	for index, class in list do
		if type(class) ~= "table" or type(class.id) ~= "string" then
			continue
		end
		count += 1
		local classId = class.id
		local owned = class.owned == true
		local locked = not owned and class.locked == true
		local card = CardKit.Clone(tab.template, tab.scroll, index, cardJanitor)
		CardKit.SetText(card, "name_text", string.upper(tostring(class.name or classId)))
		CardKit.SetText(card, "detail_text", classDetail(class))
		CardKit.SetImage(card, "icon", ImagesConfig.Tank(classId), locked)
		CardKit.Show(card, "lock_icon", locked)
		if data and classId == data.equipped then
			CardKit.SetButton(card, "EQUIPPED", false, function() end, cardJanitor)
		elseif owned then
			CardKit.SetButton(card, "EQUIP", true, function()
				EquipClass:Fire({ classId = classId })
			end, cardJanitor)
		elseif locked then
			CardKit.SetButton(card, "LOCKED", false, function() end, cardJanitor)
		else
			local price = tonumber(class.price) or 0
			CardKit.SetButton(card, Format.Comma(price), true, function()
				UnlockClass:Fire({ classId = classId })
			end, cardJanitor)
		end
	end
	return count
end

local function unlockText(unlockLevel: number?): string
	return if unlockLevel then `LEVEL {unlockLevel}` else "FROM CRATES"
end

local function renderCosmetics(tab: TabUi, kind: CardKit.CosmeticKind, rows: any): number
	if type(rows) ~= "table" then
		return 0
	end
	local count = 0
	for _, row in rows do
		if type(row) ~= "table" or type(row.id) ~= "string" then
			continue
		end
		local look = CardKit.CosmeticLook(kind, row.id)
		if not look then
			continue
		end
		count += 1
		local id = row.id
		local owned, equipped = row.owned == true, row.equipped == true
		local config: any = if kind == "Skin" then SkinConfig.Get(id) else ExplosionConfig.Get(id)
		local card = CardKit.Clone(tab.template, tab.scroll, count, cardJanitor)
		CardKit.SetText(card, "name_text", string.upper(look.name))
		CardKit.SetText(card, "tier_text", string.upper(look.tier), look.tierColor)
		CardKit.SetText(card, "detail_text", if owned then string.upper(kind) else unlockText(config.unlockLevel))
		CardKit.PaintSwatch(card, look.outer, look.inner)
		CardKit.Show(card, "lock_icon", not owned)
		if equipped then
			CardKit.SetButton(card, "EQUIPPED", false, function() end, cardJanitor)
		elseif owned then
			CardKit.SetButton(card, "EQUIP", true, function()
				if kind == "Skin" then
					previewSkin(id)
				end
				EquipLoadout:Fire({ kind = kind, id = id })
			end, cardJanitor)
		else
			CardKit.SetButton(card, "LOCKED", false, function() end, cardJanitor)
		end
		-- Any skin, owned or not, can be tried on the lobby tank; equipping is still the server's call.
		if kind == "Skin" then
			CardKit.OnClick(card, function()
				previewSkin(id)
			end, cardJanitor)
		end
	end
	return count
end

local function render()
	cardJanitor:Cleanup()
	local count = 0
	local loaded = false
	for id, tab in tabs do
		local shown = id == currentTab
		tab.scroll.Visible = shown
		if tab.outline then
			tab.outline.Enabled = shown
		end
		if not shown then
			continue
		end
		if id == "tanks" then
			loaded = classes ~= nil
			count = renderTanks(tab)
		else
			loaded = cosmetics ~= nil
			local data = cosmetics or {}
			count = if id == "skins"
				then renderCosmetics(tab, "Skin", data.skins)
				else renderCosmetics(tab, "Explosion", data.explosions)
		end
	end
	local empty = emptyText
	if empty then
		empty.Text = if loaded then EMPTY else LOADING
		empty.Visible = not loaded or count == 0
	end
end

local function selectTab(id: TabId)
	currentTab = id
	if id ~= "skins" then
		previewSkin(nil)
	end
	render()
	local tab = tabs[id]
	if tab then
		UiMotion.Stagger(CardKit.Cards(tab.scroll))
	end
end

local function open()
	if not root then
		return
	end
	root.Visible = true
	RequestClasses:Fire({})
	RequestCosmetics:Fire({})
	selectTab("tanks")
end

local function close()
	previewSkin(nil)
	if root then
		root.Visible = false
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	if not frame or not frame:IsA("GuiObject") or not background then
		warn(`[CustomizeController] {GUI_NAME}/{ROOT_NAME}/background is missing`)
		return false
	end
	frame.Visible = false
	root = frame
	emptyText = CardKit.Text(background, "empty_text")
	for _, part in TAB_PARTS do
		local button = background:FindFirstChild(part.button, true)
		local scroll = background:FindFirstChild(part.scroll)
		local template = scroll and scroll:FindFirstChild(part.template)
		if not button or not button:IsA("GuiButton") or not scroll or not scroll:IsA("ScrollingFrame") then
			warn(`[CustomizeController] {GUI_NAME} is missing {part.button} or {part.scroll}`)
			continue
		end
		if not template or not template:IsA("GuiObject") then
			warn(`[CustomizeController] {GUI_NAME} is missing {part.scroll}/{part.template}`)
			continue
		end
		template.Visible = false
		local outline = button:FindFirstChild("ActiveOutline")
		tabs[part.id] = {
			button = button,
			outline = if outline and outline:IsA("UIStroke") then outline else nil,
			scroll = scroll,
			template = template,
		}
		local id = part.id
		janitor:Add(button.Activated:Connect(function()
			if currentTab ~= id then
				selectTab(id)
			end
		end), "Disconnect")
	end
	local closeButton = background:FindFirstChild("close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

local function refreshIfShowing()
	if root and root.Visible then
		render()
	end
end

function CustomizeController:Init() end

function CustomizeController:Start()
	if not bind() then
		return
	end
	janitor:Add(cardJanitor, "Destroy")
	janitor:Add(ClassSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		classes = data
		refreshIfShowing()
	end), "Disconnect")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		cosmetics = data
		refreshIfShowing()
	end), "Disconnect")
	janitor:Add(ClassResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.ok == true then
			return
		end
		local notifications = Loader.NotificationController
		if notifications then
			notifications:Show(tostring(data.reason or "That didn't work"), "error")
		end
	end), "Disconnect")
	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
	})
end

return CustomizeController
