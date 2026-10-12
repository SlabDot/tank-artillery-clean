--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local LobbyPanels = require("../../Lobby/LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")
local ArenaArsenal = require("../../Arena/View/ArenaArsenal")
local WeaponView = require("./WeaponView")
local WeaponsPanelEntries = require("./WeaponsPanelEntries")
local Kit = require("./WeaponsPanelKit")
local WeaponsPanelActions = require("./WeaponsPanelActions")
local WeaponsPanelDetails = require("./WeaponsPanelDetails")
local WeaponsPanelRange = require("./WeaponsPanelRange")
local WeaponsPanelStrip = require("./WeaponsPanelStrip")
local WeaponsPanelTabs = require("./WeaponsPanelTabs")
local WeaponsPanelUpgrade = require("./WeaponsPanelUpgrade")
local ShopText = require("../Views/ShopText")

local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")
local FunnelStep = Packet("FunnelStep")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local UpgradeResult = Packet("UpgradeResult")

local PANEL_NAME = "Weapons"
local GUI_NAME = "LobbyWeapons"
local ROOT_NAME = "Weapons"
-- Each part of the screen slides in from (and back out to) this offset from its edge.
local SLIDES: { [string]: UDim2 } = {
	info_slot = UDim2.fromScale(-0.45, 0),
	dock = UDim2.fromScale(0, 0.35),
	action_button = UDim2.fromScale(0.35, 0),
	crate_button = UDim2.fromScale(0.35, 0),
	close = UDim2.fromScale(0, -0.2),
}
local SLIDE_STEP = 0.05
local POLICY_ATTRIBUTE = "PaidRandomAllowed"

type Entry = WeaponsPanelEntries.Entry

local WeaponsPanelController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local countLabel: TextLabel? = nil
local currentTab = "Weapons"
local cosmetics: { [string]: any } = {}
local entries: { Entry } = {}
local selected: { [string]: string } = {}
-- Set by Show: the panel opens on what was asked for, not on what needs attention.
local openTarget = false
local openId: string? = nil

local function entryById(id: string?): Entry?
	for _, entry in entries do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

local function selectedEntry(): Entry?
	return entryById(selected[currentTab])
end

local function paintDetails(entry: Entry?)
	WeaponsPanelActions.Paint(entry)
	WeaponsPanelDetails.Paint(entry)
end

local function selectEntry(id: string)
	selected[currentTab] = id
	local kind = Kit.SEEN_KINDS[currentTab]
	if kind then
		Loader.SeenController:Mark(kind, id)
	end
	WeaponsPanelStrip.MarkSelected()
	paintDetails(entryById(id))
end

local function pick(id: string)
	if selected[currentTab] == id then
		return
	end
	selectEntry(id)
	if currentTab == "Weapons" then
		FunnelStep:Fire({ funnel = "Upgrade", step = "WeaponPicked" })
	end
	WeaponsPanelStrip.Focus(id)
	WeaponsPanelDetails.PopName()
end

local function step(delta: number)
	local count = #entries
	if count == 0 then
		return
	end
	local index = 1
	for i, entry in entries do
		if entry.id == selected[currentTab] then
			index = i
		end
	end
	pick(entries[(index - 1 + delta) % count + 1].id)
end

local function onCardClicked(entry: Entry)
	if selected[currentTab] == entry.id then
		local action = entry.info.onAction
		if action then
			action()
		end
		return
	end
	pick(entry.id)
end

local function render()
	local frame = root
	if not frame or not frame.Visible then
		return
	end
	local count: string
	if currentTab == "Explosions" then
		entries, count = WeaponsPanelEntries.Explosions(cosmetics)
	elseif currentTab == "Emotes" then
		entries, count = WeaponsPanelEntries.Emotes()
	elseif currentTab == "Tanks" then
		entries, count = WeaponsPanelEntries.Tanks(cosmetics)
	else
		entries, count = WeaponsPanelEntries.Weapons()
	end
	Kit.SetText(countLabel, count)
	WeaponsPanelStrip.Fill(entries)
	WeaponsPanelTabs.PaintBadges()
	local current = selected[currentTab]
	if not entryById(current) then
		local first = entries[1]
		current = if first then first.id else nil
		for _, entry in entries do
			if not entry.dimmed then
				current = entry.id
				break
			end
		end
	end
	if current then
		selectEntry(current)
	else
		paintDetails(nil)
	end
end

local function selectTab(id: string)
	currentTab = id
	WeaponsPanelTabs.Paint(id)
	WeaponsPanelStrip.ScrollHome()
	render()
	WeaponsPanelStrip.Settle()
end

local function open()
	local frame = root
	if not frame then
		return
	end
	frame.Visible = true
	RequestArsenal:Fire({})
	RequestCosmetics:Fire({})
	FunnelStep:Fire({ funnel = "Upgrade", step = "PanelOpened" })
	-- Opened from the HUD it goes straight to the first weapon waiting to be upgraded, else the first new one; opened
	-- on a tab, to that tab's first new item.
	local function focusFirst(tab: string, list: { Entry }, test: (string) -> boolean): boolean
		for _, entry in list do
			if test(entry.id) then
				currentTab = tab
				selected[tab] = entry.id
				return true
			end
		end
		return false
	end
	if not openTarget then
		local weapons = WeaponsPanelEntries.Weapons()
		if not focusFirst("Weapons", weapons, Kit.UpgradeReady) then
			focusFirst("Weapons", weapons, function(id)
				return Kit.IsNew("Weapons", id)
			end)
		end
	elseif not openId and Kit.SEEN_KINDS[currentTab] then
		local tab = currentTab
		local list = if tab == "Tanks" then WeaponsPanelEntries.Tanks(cosmetics)
			elseif tab == "Explosions" then WeaponsPanelEntries.Explosions(cosmetics)
			else WeaponsPanelEntries.Weapons()
		focusFirst(tab, list, function(id)
			return Kit.IsNew(tab, id)
		end)
	end
	openTarget, openId = false, nil
	selectTab(currentTab)
end

local function slides(): { UiMotion.Slide }
	local list: { UiMotion.Slide } = {}
	local frame = root
	for name, from in SLIDES do
		local part = Kit.GuiOf(frame, name)
		if part then
			table.insert(list, { target = part, from = from, delay = #list * SLIDE_STEP })
		end
	end
	return list
end

local function close()
	WeaponsPanelUpgrade.StopPointing()
	if root then
		root.Visible = false
	end
	WeaponsPanelDetails.Reset()
	WeaponsPanelStrip.Reset()
	WeaponsPanelRange.Sync(nil, currentTab)
end

local function connectButton(frame: Instance, name: string, onClick: () -> ())
	local button = Kit.Child(frame, name)
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

local function selectedWeapon(): string?
	return selected.Weapons
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	WeaponsPanelUpgrade.BindPointer(gui)
	local frame = gui:FindFirstChild(ROOT_NAME)
	local scroller = Kit.Child(frame, "list")
	local card = Kit.GuiOf(frame, "info_card")
	if not frame or not frame:IsA("GuiObject") or not scroller or not scroller:IsA("ScrollingFrame") or not card then
		warn(`[WeaponsPanelController] {GUI_NAME}/{ROOT_NAME} is missing its list or info_card`)
		return false
	end
	local stripBound = WeaponsPanelStrip.Bind(scroller, janitor, {
		tab = function()
			return currentTab
		end,
		selectedId = function()
			return selected[currentTab]
		end,
		entry = entryById,
		onClick = onCardClicked,
	})
	if not stripBound then
		warn(`[WeaponsPanelController] {GUI_NAME}/{ROOT_NAME}/list has no card holding weapon_name`)
		return false
	end
	frame.Visible = false
	root = frame
	WeaponsPanelRange.Bind(frame, PANEL_NAME, janitor)
	countLabel = Kit.TextOf(frame, "summary_text")
	WeaponsPanelDetails.Bind(frame, card, janitor, {
		tab = function()
			return currentTab
		end,
		selectedWeapon = selectedWeapon,
	})
	WeaponsPanelUpgrade.Bind(frame, card, {
		janitor = janitor,
		selectedWeapon = selectedWeapon,
		weaponsOpen = function()
			return currentTab == "Weapons"
		end,
		panelOpen = function()
			return root ~= nil and root.Visible
		end,
		popCard = WeaponsPanelStrip.Pop,
		render = render,
	})
	WeaponsPanelActions.Bind(frame, countLabel, janitor, selectedEntry)
	WeaponsPanelTabs.Bind(Kit.Child(frame, "tabs"), janitor, selectTab)
	for _, connection in WeaponView.FitSlices(frame) do
		janitor:Add(connection, "Disconnect")
	end
	local fit = WeaponView.FitCanvas(scroller)
	if fit then
		janitor:Add(fit, "Disconnect")
	end
	UiMotion.Buttons(frame)
	connectButton(frame, "left_button", function()
		step(-1)
	end)
	connectButton(frame, "right_button", function()
		step(1)
	end)
	connectButton(frame, "close", function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	return true
end

-- Opens the panel on a tab (Tanks, Weapons, Explosions or Emotes), with `id` picked if given.
function WeaponsPanelController:Show(tab: string, id: string?)
	if id then
		selected[tab] = id
	end
	if LobbyPanels.Current() == PANEL_NAME then
		selectTab(tab)
		return
	end
	openTarget, openId = true, id
	currentTab = tab
	local lobby = Loader.LobbyController
	if lobby then
		lobby:OpenDesigned(PANEL_NAME)
	end
end

function WeaponsPanelController:ShowWeapon(weaponId: string)
	self:Show("Weapons", weaponId)
end

function WeaponsPanelController:ShowSkin(skinId: string)
	self:Show("Tanks", skinId)
end

function WeaponsPanelController:ShowExplosion(explosionId: string)
	self:Show("Explosions", explosionId)
end

-- The button under the picked card (EQUIP, UPGRADE, BUY...), for the lobby guide to point at.
function WeaponsPanelController:ActionButton(): GuiObject?
	return WeaponsPanelActions.Button()
end

-- Opens `weaponId` and points at how to level it: its UPGRADE button when the XP is in, else its XP bar, for
-- a few seconds (or until the panel closes).
function WeaponsPanelController:PointUpgrade(weaponId: string)
	self:Show("Weapons", weaponId)
	WeaponsPanelUpgrade.Point()
end

function WeaponsPanelController:UpgradeButton(): GuiObject?
	return WeaponsPanelUpgrade.Button()
end

function WeaponsPanelController:Init() end

function WeaponsPanelController:Start()
	if not bind() then
		return
	end
	janitor:Add(ArsenalSnapshot.OnClientEvent:Connect(function(data: any)
		ArenaArsenal.Apply(data)
		render()
	end), "Disconnect")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			cosmetics = data
			render()
		end
	end), "Disconnect")
	janitor:Add(Loader.WeaponLevelsController.Changed:Connect(render) :: any, "Disconnect")
	-- Stars show on every card and beside the name, so a mastery change repaints the lot.
	janitor:Add(Loader.MasteryController.Changed:Connect(render) :: any, "Disconnect")
	janitor:Add(Loader.CollectionController.Changed:Connect(function()
		WeaponsPanelDetails.PaintProgress(selectedEntry())
	end) :: any, "Disconnect")
	-- Deferred: opening a card marks it seen, which fires this from inside the selection.
	janitor:Add(Loader.SeenController.Changed:Connect(function()
		task.defer(function()
			WeaponsPanelTabs.PaintBadges()
			WeaponsPanelStrip.PaintBadges(currentTab)
		end)
	end) :: any, "Disconnect")
	janitor:Add(UpgradeResult.OnClientEvent:Connect(WeaponsPanelUpgrade.OnResult), "Disconnect")
	janitor:Add(Players.LocalPlayer:GetAttributeChangedSignal(POLICY_ATTRIBUTE):Connect(render), "Disconnect")
	ShopText.OnPricesChanged(render)

	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
		slides = slides,
		-- The weapon range plays in the world in the middle of the screen, so the world stays unblurred.
		sharp = true,
		tabs = function(delta: number)
			local nextTab = WeaponsPanelTabs.Next(currentTab, delta)
			if nextTab ~= currentTab then
				selectTab(nextTab)
			end
		end,
	})
end

return WeaponsPanelController
