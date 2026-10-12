--!strict
-- Whether a piece of UI can be seen right now: shown all the way up, its ScreenGui on, on the screen, and inside every
-- clipping frame (a scrolling list) it sits in. Idle animations ask this so cards scrolled out of view cost nothing.
local Workspace = game:GetService("Workspace")

local OnScreen = {}

local function overlaps(min: Vector2, max: Vector2, otherMin: Vector2, otherMax: Vector2): boolean
	return min.X < otherMax.X and max.X > otherMin.X and min.Y < otherMax.Y and max.Y > otherMin.Y
end

function OnScreen.Check(gui: GuiObject): boolean
	local camera = Workspace.CurrentCamera
	local min = gui.AbsolutePosition
	local max = min + gui.AbsoluteSize
	if not camera or not overlaps(min, max, Vector2.zero, camera.ViewportSize) then
		return false
	end
	local node: Instance? = gui
	while node do
		if node:IsA("GuiObject") then
			if not node.Visible then
				return false
			end
			if node ~= gui and node.ClipsDescendants then
				local clipMin = node.AbsolutePosition
				if not overlaps(min, max, clipMin, clipMin + node.AbsoluteSize) then
					return false
				end
			end
		elseif node:IsA("LayerCollector") then
			return node.Enabled
		end
		node = node.Parent
	end
	return false
end

-- Keeps `shown` filled with the items of `all` on screen, re-checked every `seconds`. Returns the stop function.
function OnScreen.Track(all: { GuiObject }, shown: { GuiObject }, seconds: number): () -> ()
	local running = true
	task.spawn(function()
		while running do
			table.clear(shown)
			for _, item in all do
				if item.Parent and OnScreen.Check(item) then
					table.insert(shown, item)
				end
			end
			task.wait(seconds)
		end
	end)
	return function()
		running = false
	end
end

return OnScreen
