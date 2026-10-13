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
-- Kept small beside Roblox's own buttons: Settings is a bare gear (named by its hover caption), Daily a gift with a
-- short label.
local IMAGE_SCALE = 0.7
local TEXT_SIZE = 15
-- The daily gift's notice wears the lobby badges' green (Core/Badge) instead of TopbarPlus's white dot.
local NOTICE_TOP = Color3.fromRGB(120, 235, 90)
local NOTICE_BOTTOM = Color3.fromRGB(30, 165, 60)
local NOTICE_INK = Color3.fromRGB(21, 23, 28)
local NOTICE_FONT = Font.new("rbxasset://fonts/families/LuckiestGuy.json")

-- Settings and the daily reward live in Roblox's own top bar, on the right, so the lobby HUD keeps its space for
-- play and progress. Both hide during a match (a practice match runs on the lobby server too): the match HUD has its
-- own settings button, and two gears read as a bug. Both step aside while a full-screen panel takes the band.
local TopbarController = {}

local function button(label: string, image: string, order: number, iconOnly: boolean, onClick: () -> ()): any
	local icon = Icon.new()
	icon:setImage(image)
	icon:setImageScale(IMAGE_SCALE)
	if iconOnly then
		icon:setCaption(label)
	else
		icon:setLabel(label)
		icon:setTextSize(TEXT_SIZE)
	end
	icon:setOrder(order)
	icon:align("Right")
	icon:oneClick(true)
	icon:bindEvent("selected", onClick)
	return icon
end

local function paintNotice(notice: Instance)
	if not notice:IsA("GuiObject") then
		return
	end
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
		{ "Notice", "BackgroundColor3", Color3.new(1, 1, 1) },
		{ "Notice", "BackgroundTransparency", 0 },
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
	local settings = button("Settings", SETTINGS_IMAGE, 2, not onMatchServer, function()
		LobbyPanels.Toggle("Settings")
	end)
	-- The daily reward is claimed in the lobby shop, which a match server does not show.
	if onMatchServer then
		stepAside(settings)
		return
	end
	local daily = button("Daily", DAILY_IMAGE, 1, false, function()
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
