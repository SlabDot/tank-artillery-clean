--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local Icon = require(ReplicatedStorage.Packages.TopbarPlus)
local ServerRole = require(ReplicatedStorage.Shared.Util.Match.ServerRole)
local LobbyPanels = require(script.Parent.Parent:WaitForChild("LobbyPanels"))

local SETTINGS_IMAGE = "rbxassetid://109868242251283"
local DAILY_IMAGE = "rbxassetid://87230805366854"
local DAILY_CHECK_SECONDS = 1
-- Kept small beside Roblox's own buttons: Settings is a bare gear (named by its hover caption), Daily a gift with a
-- short label.
local IMAGE_SCALE = 0.7
local TEXT_SIZE = 15

-- Settings and the daily reward live in Roblox's own top bar, on the right, so the lobby HUD keeps its space for
-- play and progress. A full-screen panel takes the top bar's band too, so they step aside while one is open.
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

local function stepAside(icons: { any })
	LobbyPanels.Changed:Connect(function(name: string?)
		local shown = not LobbyPanels.IsFullScreen(name)
		for _, icon in icons do
			icon:setEnabled(shown)
		end
	end)
end

function TopbarController:Start()
	local settings = button("Settings", SETTINGS_IMAGE, 2, true, function()
		LobbyPanels.Toggle("Settings")
	end)
	-- The daily reward is claimed in the lobby shop, which a match server does not show.
	if ServerRole.IsMatchServer() then
		stepAside({ settings })
		return
	end
	local daily = button("Daily", DAILY_IMAGE, 1, false, function()
		local shop = Loader.LobbyShopController
		if shop then
			shop:ShowDaily()
		end
	end)
	watchDaily(daily)
	stepAside({ settings, daily })
end

return TopbarController
