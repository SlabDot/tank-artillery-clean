--!strict
-- The grey behind a small popup (an authored `popup_shade` button beside the popup's root): it dims the panel under
-- the popup, swallows the clicks meant for it, and closes the popup when tapped.
local TweenService = game:GetService("TweenService")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")

local SHADE_NAME = "popup_shade"
local FADE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

export type Shade = { show: () -> (), hide: () -> () }

local PopupShade = {}

function PopupShade.Bind(gui: Instance, close: () -> (), janitor: Janitor.Janitor): Shade
	local found = gui:FindFirstChild(SHADE_NAME)
	if not found or not found:IsA("GuiButton") then
		warn(`[PopupShade] {gui.Name} has no {SHADE_NAME} button: the panel under the popup stays clickable`)
		return { show = function() end, hide = function() end }
	end
	local shade: GuiButton = found
	local rest = shade.BackgroundTransparency
	local shown = false
	shade.Visible = false
	janitor:Add(shade.Activated:Connect(close), "Disconnect")
	return {
		show = function()
			shown = true
			shade.BackgroundTransparency = 1
			shade.Visible = true
			TweenService:Create(shade, FADE, { BackgroundTransparency = rest }):Play()
		end,
		hide = function()
			shown = false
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
