--!strict
-- Pixel-sized pop-ups (hit words, combo banners, speech bubbles, the kill feed) are authored for a desktop screen;
-- on a phone the same pixels cover far more of it. Scale() is how much to shrink them for the current screen.
local Workspace = game:GetService("Workspace")

local REFERENCE_HEIGHT = 760
local MIN_SCALE = 0.55

local ScreenFit = {}

function ScreenFit.Scale(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 1
	end
	return math.clamp(camera.ViewportSize.Y / REFERENCE_HEIGHT, MIN_SCALE, 1)
end

return ScreenFit
