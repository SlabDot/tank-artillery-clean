--!strict
-- The grey behind a small popup (an authored `popup_shade` button beside the popup's root): it dims the panel under
-- the popup, swallows the clicks meant for it, and closes the popup when tapped. The wheel isn't a click, so while it
-- shows every scrolling list outside the popup's own gui is locked too, or the shop behind would scroll instead.
local TweenService = game:GetService("TweenService")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local SHADE_NAME = "popup_shade"
local FADE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

export type Shade = { show: () -> (), hide: () -> () }

local PopupShade = {}

local log = Log.new("PopupShade")

-- Turns scrolling off in every list outside `gui`; the returned function turns back on the ones it turned off.
local function lockScrolling(gui: Instance): () -> ()
	local locked: { ScrollingFrame } = {}
	local playerGui = gui.Parent
	local lists: { Instance } = if playerGui then playerGui:GetDescendants() else {}
	for _, list in lists do
		if list:IsA("ScrollingFrame") and list.ScrollingEnabled and not list:IsDescendantOf(gui) then
			list.ScrollingEnabled = false
			table.insert(locked, list)
		end
	end
	return function()
		for _, list in locked do
			list.ScrollingEnabled = true
		end
	end
end

function PopupShade.Bind(gui: Instance, close: () -> (), janitor: Janitor.Janitor): Shade
	local found = gui:FindFirstChild(SHADE_NAME)
	if not found or not found:IsA("GuiButton") then
		log:WarnOnce(
			gui.Name,
			"%s has no %s button; the panel under the popup stays clickable",
			gui.Name,
			SHADE_NAME
		)
		return { show = function() end, hide = function() end }
	end
	local shade: GuiButton = found
	local rest = shade.BackgroundTransparency
	local shown = false
	local unlock: (() -> ())? = nil
	shade.Visible = false
	janitor:Add(shade.Activated:Connect(close), "Disconnect")
	janitor:Add(function()
		if unlock then
			unlock()
		end
	end, true)
	return {
		show = function()
			shown = true
			if not unlock then
				unlock = lockScrolling(gui)
			end
			shade.BackgroundTransparency = 1
			shade.Visible = true
			TweenService:Create(shade, FADE, { BackgroundTransparency = rest }):Play()
		end,
		hide = function()
			shown = false
			if unlock then
				unlock()
				unlock = nil
			end
			local fade = TweenService:Create(shade, FADE, { BackgroundTransparency = 1 })
			fade.Completed:Connect(function()
				if not shown then
					shade.Visible = false
				end
			end)
			fade:Play()
		end,
	}
end

return PopupShade
