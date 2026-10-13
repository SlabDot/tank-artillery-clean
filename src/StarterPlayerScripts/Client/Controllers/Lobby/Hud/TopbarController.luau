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

local function watchDaily(icon: any)
	local noticed = false
	task.spawn(function()
		while true do
			local shop = Loader.LobbyShopController
			local ready = shop ~= nil and shop:DailyReady()
			if ready and not noticed then
				icon:notify()
			elseif not ready and noticed then
				icon:clearNotices()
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
	watchDaily(daily)
	stepAside(settings, daily)
end

return TopbarController
