--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local Icon = require(ReplicatedStorage.Packages.TopbarPlus)
local ServerRole = require(ReplicatedStorage.Shared.Util.ServerRole)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))

local SETTINGS_IMAGE = "rbxassetid://109868242251283"
local DAILY_IMAGE = "rbxassetid://124866648656243"
local DAILY_CHECK_SECONDS = 1

-- Settings and the daily reward live in Roblox's own top bar, on the right, so the lobby HUD keeps its space for
-- play and progress.
local TopbarController = {}

local function button(label: string, image: string, order: number, onClick: () -> ()): any
	local icon = Icon.new()
	icon:setImage(image)
	icon:setLabel(label)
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

function TopbarController:Start()
	button("Settings", SETTINGS_IMAGE, 2, function()
		LobbyPanels.Toggle("Settings")
	end)
	-- The daily reward is claimed in the lobby shop, which a match server does not show.
	if ServerRole.IsMatchServer() then
		return
	end
	local daily = button("Daily", DAILY_IMAGE, 1, function()
		local shop = Loader.LobbyShopController
		if shop then
			shop:ShowDaily()
		end
	end)
	watchDaily(daily)
end

return TopbarController
