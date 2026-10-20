--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Icon = require("@game/ReplicatedStorage/Packages/TopbarPlus")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")
local LobbyPanels = require("../LobbyPanels")

local SETTINGS_IMAGE = "rbxassetid://109868242251283"
local DAILY_IMAGE = "rbxassetid://87230805366854"
local DAILY_CHECK_SECONDS = 1
local IN_MATCH_ATTRIBUTE = "InMatch"
-- Kept small beside Roblox's own buttons: a bare gear and a bare gift, each named by its hover caption.
local IMAGE_SCALE = 0.7
-- The daily gift's notice wears the lobby badges' green (Core/Badge) instead of TopbarPlus's white dot.
local NOTICE_TOP = Color3.fromRGB(120, 235, 90)
local NOTICE_BOTTOM = Color3.fromRGB(30, 165, 60)
local NOTICE_INK = Color3.fromRGB(21, 23, 28)
local NOTICE_FONT = Font.new("rbxasset://fonts/families/LuckiestGuy.json")

-- Settings and the daily reward live in Roblox's own top bar, on the right, so the lobby HUD keeps its space for
-- play and progress. Both hide during a match (a practice match runs on the lobby server too): the match HUD has its
-- own settings button, and two gears read as a bug. Both step aside while a full-screen panel takes the band.
local TopbarController = {}

local function button(label: string, image: string, order: number, onClick: () -> ()): any
	local icon = Icon.new()
	icon:setImage(image)
	icon:setImageScale(IMAGE_SCALE)
	icon:setCaption(label)
	icon:setOrder(order)
	icon:align("Right")
	icon:oneClick(true)
	icon:bindEvent("selected", onClick)
	return icon
end

-- TopbarPlus draws the notice outside the widget and leaves a see-through stand-in named Notice inside it. Painting
-- (or theming) that stand-in turns it into a green square clipped by the widget, so only the real one is painted.
local function realNotice(item: Instance): GuiObject?
	local original = item:FindFirstChild("OriginalInstance")
	local notice = if original and original:IsA("ObjectValue") then original.Value else item
	return if notice and notice:IsA("GuiObject") then notice else nil
end

local function paintNotice(item: Instance)
	local notice = realNotice(item)
	if not notice then
		return
	end
	notice.BackgroundColor3 = Color3.new(1, 1, 1)
	notice.BackgroundTransparency = 0
	if not notice:FindFirstChild("NoticeGradient") then
		local gradient = Instance.new("UIGradient")
		gradient.Name = "NoticeGradient"
		gradient.Rotation = 90
		gradient.Color = ColorSequence.new(NOTICE_TOP, NOTICE_BOTTOM)
		gradient.Parent = notice
	end
	local edge = notice:FindFirstChildOfClass("UIStroke")
	if edge then
		edge.Color = NOTICE_INK
		edge.Thickness = 2
	end
	local label = notice:FindFirstChild("NoticeLabel")
	if label and label:IsA("TextLabel") and not label:FindFirstChild("NoticeInk") then
		local ink = Instance.new("UIStroke")
		ink.Name = "NoticeInk"
		ink.Color = NOTICE_INK
		ink.Thickness = 1.5
		ink.Parent = label
	end
end

-- TopbarPlus builds the notice only when it first shows, so it is painted as it appears.
local function styleNotice(icon: any)
	local theme: { { any } } = {
		{ "NoticeLabel", "TextColor3", Color3.new(1, 1, 1) },
		{ "NoticeLabel", "FontFace", NOTICE_FONT },
	}
	icon:modifyTheme(theme)
	local widget = icon.widget
	if not widget then
		return
	end
	local existing = widget:FindFirstChild("Notice", true)
	if existing then
		paintNotice(existing)
	end
	widget.DescendantAdded:Connect(function(item: Instance)
		if item.Name == "Notice" then
			task.defer(paintNotice, item)
		elseif item.Name == "NoticeLabel" and item.Parent then
			task.defer(paintNotice, item.Parent)
		end
	end)
end

local function watchDaily(icon: any)
	local noticed = false
	-- TopbarPlus clears a notice on the icon's first click by default; this one stays until the reward is claimed.
	local claimed = Instance.new("BindableEvent")
	task.spawn(function()
		while true do
			local shop = Loader.LobbyShopController
			local ready = shop ~= nil and shop:DailyReady()
			if ready and not noticed then
				icon:notify(claimed.Event)
			elseif not ready and noticed then
				claimed:Fire()
			end
			noticed = ready
			task.wait(DAILY_CHECK_SECONDS)
		end
	end)
end

function TopbarController:Init() end

local function stepAside(settings: any, daily: any?)
	local player = Players.LocalPlayer
	local function refresh()
		local open = not LobbyPanels.IsFullScreen(LobbyPanels.Current())
		local inMatch = player:GetAttribute(IN_MATCH_ATTRIBUTE) == true
		settings:setEnabled(open and not inMatch)
		if daily then
			daily:setEnabled(open and not inMatch)
		end
	end
	LobbyPanels.Changed:Connect(refresh)
	player:GetAttributeChangedSignal(IN_MATCH_ATTRIBUTE):Connect(refresh)
	refresh()
end

function TopbarController:Start()
	local onMatchServer = ServerRole.IsMatchServer()
	local settings = button("Settings", SETTINGS_IMAGE, 2, function()
		LobbyPanels.Toggle("Settings")
	end)
	-- The daily reward is claimed in the lobby shop, which a match server does not show.
	if onMatchServer then
		stepAside(settings)
		return
	end
	local daily = button("Daily", DAILY_IMAGE, 1, function()
		local shop = Loader.LobbyShopController
		if shop then
			shop:ShowDaily()
		end
	end)
	styleNotice(daily)
	watchDaily(daily)
	stepAside(settings, daily)
end

return TopbarController
