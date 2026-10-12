--!strict
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local LobbyPanels = require("../../Lobby/LobbyPanels")
local Badge = require("../../Core/Ui/Badge")
local Kit = require("./WeaponsPanelKit")

-- Set on the tabs frame in Studio: the art the open tab and the other tabs swap to.
local ACTIVE_IMAGE_ATTRIBUTE = "ActiveImage"
local INACTIVE_IMAGE_ATTRIBUTE = "InactiveImage"
local ACTIVE_OUTLINE_NAME = "ActiveOutline"
local INACTIVE_TAB_DARKEN = 0.35
local INACTIVE_TAB_SCALE = 0.92
local TAB_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Quad)
local TABS = {
	{ button = "tab_tanks", id = "Tanks" },
	{ button = "tab_weapons", id = "Weapons" },
	{ button = "tab_explosions", id = "Explosions" },
	{ button = "tab_emotes", id = "Emotes" },
}

type Tab = { id: string, button: GuiButton, color: Color3, scale: UIScale }

local WeaponsPanelTabs = {}

local tabs: { Tab } = {}
local activeImage: string? = nil
local inactiveImage: string? = nil

function WeaponsPanelTabs.Bind(tabsFrame: Instance?, janitor: Janitor.Janitor, onSelect: (id: string) -> ())
	if not tabsFrame then
		return
	end
	local active, inactive = tabsFrame:GetAttribute(ACTIVE_IMAGE_ATTRIBUTE), tabsFrame:GetAttribute(INACTIVE_IMAGE_ATTRIBUTE)
	activeImage = if type(active) == "string" and active ~= "" then active else nil
	inactiveImage = if type(inactive) == "string" and inactive ~= "" then inactive else nil
	for _, spec in TABS do
		local button = tabsFrame:FindFirstChild(spec.button)
		if not button or not button:IsA("GuiButton") then
			continue
		end
		-- Its own UIScale also keeps UiMotion's hover grow off the tab, as on the garage tabs.
		local scale = button:FindFirstChildOfClass("UIScale")
		if not scale then
			local created = Instance.new("UIScale")
			created.Name = "Tab"
			created.Parent = button
			scale = created
		end
		table.insert(tabs, {
			id = spec.id,
			button = button,
			color = if button:IsA("ImageButton") then button.ImageColor3 else Kit.WHITE,
			scale = scale :: UIScale,
		})
		janitor:Add(button.Activated:Connect(function()
			onSelect(spec.id)
		end), "Disconnect")
	end
end

function WeaponsPanelTabs.Paint(currentTab: string)
	for _, tab in tabs do
		local active = tab.id == currentTab
		local outline = tab.button:FindFirstChild(ACTIVE_OUTLINE_NAME)
		if outline and outline:IsA("UIStroke") then
			outline.Enabled = active
		end
		if tab.button:IsA("ImageButton") then
			local image = if active then activeImage else inactiveImage
			if image then
				tab.button.Image = image
			else
				local color = if active then tab.color else tab.color:Lerp(Kit.BLACK, INACTIVE_TAB_DARKEN)
				TweenService:Create(tab.button, TAB_TWEEN, { ImageColor3 = color }):Play()
			end
		end
		TweenService:Create(tab.scale, TAB_TWEEN, { Scale = if active then 1 else INACTIVE_TAB_SCALE }):Play()
	end
end

function WeaponsPanelTabs.PaintBadges()
	for _, tab in tabs do
		local kind = Kit.SEEN_KINDS[tab.id]
		local count = if kind then Loader.SeenController:Count(kind) else 0
		if tab.id == "Weapons" then
			count += Loader.WeaponLevelsController:ReadyCount()
		end
		Badge.Set(Kit.BadgeOf(tab.button), count)
	end
end

-- The shown tab `step` places along from `currentTab`, for the panel's tab keys.
function WeaponsPanelTabs.Next(currentTab: string, step: number): string
	local ids, shown = {}, {}
	for _, tab in tabs do
		table.insert(ids, tab.id)
		shown[tab.id] = tab.button.Visible
	end
	return LobbyPanels.Step(ids, currentTab, step, function(id)
		return shown[id]
	end)
end

return WeaponsPanelTabs
