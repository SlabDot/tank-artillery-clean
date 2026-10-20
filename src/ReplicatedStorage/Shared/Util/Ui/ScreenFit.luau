--!strict
-- Pixel-sized pop-ups (hit words, combo banners, speech bubbles, the kill feed) are authored for a desktop screen;
-- on a phone the same pixels cover far more of it. Scale() is how much to shrink them for the current screen.
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local REFERENCE_HEIGHT = 760
local MIN_SCALE = 0.55
-- A phone is held close but its screen is tiny, so the floor alone still leaves pop-ups covering too much of it.
local TOUCH_SCALE = 0.8

local ScreenFit = {}

function ScreenFit.TouchScale(): number
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	return if touchOnly then TOUCH_SCALE else 1
end

function ScreenFit.Scale(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 1
	end
	return math.clamp(camera.ViewportSize.Y / REFERENCE_HEIGHT, MIN_SCALE, 1) * ScreenFit.TouchScale()
end

return ScreenFit
