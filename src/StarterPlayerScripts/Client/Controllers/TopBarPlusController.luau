--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService     = game:GetService("SocialService")
local Players           = game:GetService("Players")

local Loader            = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local UIKit             = require(ReplicatedStorage.Shared.Util.UIKit)

local TopBarPlusController = {}

local Icon: any = nil
local player = Players.LocalPlayer

-- HUDController is the single owner of panel visibility; setting .Visible here too desyncs the icon.
local function hud(): any
	return Loader.HUDController
end

local function setPanel(name: string, open: boolean)
	local H = hud()
	if not H then return end
	if open then
		if typeof(H.OpenPanel) == "function" then pcall(function() H:OpenPanel(name) end) end
	else
		if typeof(H.ClosePanel) == "function" then pcall(function() H:ClosePanel(name) end) end
	end
end

local function resolveFrame(playerGui: Instance, name: string): GuiObject?
	-- UIKit.Panel finds both homes: a panel's own ScreenGui and a plain Frame under HUD.Center.
	local panel = UIKit.Panel(playerGui, name, 0)
	return panel and panel.Frame or nil
end

function TopBarPlusController:Init()
	local ok, mod = pcall(function()
		local packages = ReplicatedStorage:FindFirstChild("Packages")
		local topbar = packages and packages:FindFirstChild("TopbarPlus")
		return topbar and require(topbar)
	end)
	if ok and mod then
		Icon = mod
	else
		warn("[TopBarPlusController] TopbarPlus unavailable; controller is a no-op")
	end
end

function TopBarPlusController:Start()
	if not Icon then return end

	local playerGui = player:WaitForChild("PlayerGui", 30)
	if not playerGui then return end

	-- Resolved by name at press time, so a HUD that loads after Start still binds.
	local SETTINGS_PANEL = "Settings"

	local function makeIcon(name: string, image: any, caption: string, order: number)
		local ok, icon = pcall(function()
			local i = Icon.new()
			if i.setName then i:setName(name) end
			if i.setImage then i:setImage(image) end
			if caption and i.setCaption then i:setCaption(caption) end
			if i.setOrder then i:setOrder(order) end
			if i.setRight then i:setRight() elseif i.setAlignment then i:setAlignment("right") end
			return i
		end)
		return ok and icon or nil
	end

	local settingsIcon = makeIcon("SettingsIcon", "rbxassetid://6031280882", "Settings", 2)

	local function wire(icon: any, panelName: string)
		if not icon then return end
		pcall(function()
			-- TopbarPlus toggles selected/deselected per press, so "selected" must
			-- OPEN and "deselected" must CLOSE. OpenPanel already closes whatever
			-- else was up, so single-panel behaviour is free.
			icon:bindEvent("selected", function()
				setPanel(panelName, true)
			end)
			icon:bindEvent("deselected", function()
				setPanel(panelName, false)
			end)
		end)

		-- External opens/closes (the panel's own X, another controller's OpenPanel)
		-- keep the icon's state in sync by watching the panel itself. Redundant select/deselect calls are harmless:
		-- the property doesn't change again, so there's no signal loop.
		task.spawn(function()
			local pg = player:WaitForChild("PlayerGui", 30)
			if not pg then return end
			local f: GuiObject? = nil
			for _ = 1, 120 do
				f = resolveFrame(pg, panelName)
				if f then break end
				task.wait(0.5)
			end
			if not f then
				warn(("[TopBarPlusController] no '%s' panel — its icon will do nothing"):format(panelName))
				return
			end
			f:GetPropertyChangedSignal("Visible"):Connect(function()
				if (f :: GuiObject).Visible then
					pcall(function() icon:select() end)
				else
					pcall(function() icon:deselect() end)
				end
			end)
		end)
	end

	wire(settingsIcon, SETTINGS_PANEL)

	pcall(function()
		local feedback = Icon.new()
		if feedback.setName then feedback:setName("Feedback") end
		if feedback.setImage then feedback:setImage(89866927060973) end
		if feedback.setOrder then feedback:setOrder(3) end
		if feedback.oneClick then feedback:oneClick(true) end
		if feedback.setAlignment then feedback:setAlignment("right") elseif feedback.setRight then feedback:setRight() end
		if feedback.selected then
			feedback.selected:Connect(function()
				pcall(function() SocialService:PromptFeedbackSubmissionAsync() end)
			end)
		end
	end)
end

return TopBarPlusController
