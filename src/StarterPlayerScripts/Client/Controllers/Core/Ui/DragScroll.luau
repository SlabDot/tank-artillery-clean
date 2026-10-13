--!strict
-- Lets a mouse drag a ScrollingFrame like a finger does (touch already scrolls natively), with a short glide after
-- the release.
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")

-- Pixels the mouse must travel before a press becomes a drag, so a plain click still presses buttons.
local DRAG_THRESHOLD = 6
-- How quickly the glide after a release slows down (per second), and the speed at which it stops.
local GLIDE_DECAY = 6
local GLIDE_STOP = 20

local DragScroll = {}

local function shown(frame: GuiObject): boolean
	local node: Instance? = frame
	while node do
		if node:IsA("GuiObject") and not node.Visible then
			return false
		elseif node:IsA("LayerCollector") then
			return node.Enabled
		end
		node = node.Parent
	end
	return false
end

local function under(frame: GuiObject, point: Vector2): boolean
	local corner, size = frame.AbsolutePosition, frame.AbsoluteSize
	return point.X >= corner.X and point.X <= corner.X + size.X and point.Y >= corner.Y and point.Y <= corner.Y + size.Y
end

-- Whether `frame` has anything to scroll along `axes` right now.
local function overflows(frame: ScrollingFrame, axes: Vector2): boolean
	local spare = (frame.AbsoluteCanvasSize - frame.AbsoluteWindowSize) * axes
	return frame.ScrollingEnabled and (spare.X > 1 or spare.Y > 1)
end

-- A press over a list inside another list drags only the inner one.
local function innerScrollerAt(frame: ScrollingFrame, point: Vector2): boolean
	for _, inner in frame:GetDescendants() do
		if inner:IsA("ScrollingFrame") and shown(inner) and under(inner, point) and overflows(inner, Vector2.one) then
			return true
		end
	end
	return false
end

local function clamped(frame: ScrollingFrame, position: Vector2): Vector2
	local most = frame.AbsoluteCanvasSize - frame.AbsoluteWindowSize
	return Vector2.new(math.clamp(position.X, 0, math.max(most.X, 0)), math.clamp(position.Y, 0, math.max(most.Y, 0)))
end

-- Returns a function that detaches it again.
function DragScroll.Attach(frame: ScrollingFrame): () -> ()
	local janitor = Janitor.new()
	local pressAt: Vector2? = nil
	local startCanvas = Vector2.zero
	local dragging = false
	local lastPoint = Vector2.zero
	local lastAt = 0
	local velocity = Vector2.zero
	local glide: RBXScriptConnection? = nil
	local axes = Vector2.new(
		if frame.ScrollingDirection == Enum.ScrollingDirection.Y then 0 else 1,
		if frame.ScrollingDirection == Enum.ScrollingDirection.X then 0 else 1
	)

	local function stopGlide()
		if glide then
			glide:Disconnect()
			glide = nil
		end
	end

	local function finish()
		pressAt = nil
		if not dragging then
			return
		end
		dragging = false
		-- Put back after the release has been handled, so letting go over a button never presses it.
		task.defer(function()
			frame.Interactable = true
		end)
		stopGlide()
		glide = RunService.RenderStepped:Connect(function(dt: number)
			velocity *= math.exp(-GLIDE_DECAY * dt)
			if velocity.Magnitude < GLIDE_STOP then
				stopGlide()
				return
			end
			frame.CanvasPosition = clamped(frame, frame.CanvasPosition - velocity * dt)
		end)
	end

	janitor:Add(UserInputService.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		local point = Vector2.new(input.Position.X, input.Position.Y)
		if not shown(frame) or not under(frame, point) or not overflows(frame, axes) or innerScrollerAt(frame, point) then
			return
		end
		stopGlide()
		pressAt, startCanvas = point, frame.CanvasPosition
		lastPoint, lastAt, velocity = point, os.clock(), Vector2.zero
	end), "Disconnect")
	janitor:Add(UserInputService.InputChanged:Connect(function(input: InputObject)
		local from = pressAt
		if not from or input.UserInputType ~= Enum.UserInputType.MouseMovement then
			return
		end
		local point = Vector2.new(input.Position.X, input.Position.Y)
		local moved = (point - from) * axes
		if not dragging and moved.Magnitude < DRAG_THRESHOLD then
			return
		end
		-- A control inside the list (a volume slider) turns scrolling off while it drags.
		if not frame.ScrollingEnabled then
			pressAt = nil
			return
		end
		if not dragging then
			dragging = true
			frame.Interactable = false
		end
		frame.CanvasPosition = clamped(frame, startCanvas - moved)
		local now = os.clock()
		if now > lastAt then
			velocity = (point - lastPoint) * axes / (now - lastAt)
		end
		lastPoint, lastAt = point, now
	end), "Disconnect")
	janitor:Add(UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			finish()
		end
	end), "Disconnect")
	janitor:Add(stopGlide, true)
	janitor:Add(function()
		frame.Interactable = true
	end, true)
	return function()
		janitor:Destroy()
	end
end

return DragScroll
