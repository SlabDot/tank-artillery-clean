--!strict
--[[
	HUD rails that slide off their own screen edge while any panel is open, and fly in
	when the loading screen hands the HUD over.

	A rail's home is watched rather than captured once: some rails are re-seated at
	runtime by their own controllers. A re-seat while the rail is parked updates the
	home and keeps it parked; `animating` gates the watcher off during our own tweens.
]]

local TweenService = game:GetService("TweenService")

local UIAnim = require(script.Parent.Parent:WaitForChild("UIAnim"))

-- Out accelerates away; in decelerates with a small overshoot, which is safe because the
-- rail travels to a position off its own edge and never collides with a neighbour.
local SIDE_TWEEN_IN = TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local SIDE_TWEEN_OUT = TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local SIDE_STAGGER = 0.035
local HUD_ENTRANCE_DELAY = 0.2

type Direction = "up" | "down" | "left" | "right"

type Rail = {
	frame: GuiObject,
	origPos: UDim2,
	offPos: UDim2,
	direction: Direction,
	animating: boolean,
	token: number,
}

local SideRails = {}

local rails: { Rail } = {}
local railsHidden = false
-- Held until the HUD is revealed, so the initial "nothing is open" broadcast can't fly
-- the rails in while the HUD is still disabled.
local entranceHeld = false

local function offscreenPos(rail: Rail): UDim2
	local pos = rail.origPos
	local dir = rail.direction
	if dir == "up" then
		return UDim2.new(pos.X.Scale, pos.X.Offset, -1.2, 0)
	elseif dir == "down" then
		return UDim2.new(pos.X.Scale, pos.X.Offset, 1.6, 0)
	elseif dir == "left" then
		return UDim2.new(-1.2, 0, pos.Y.Scale, pos.Y.Offset)
	end
	return UDim2.new(1.6, 0, pos.Y.Scale, pos.Y.Offset)
end

function SideRails.Register(frame: Instance?, direction: Direction)
	if not (frame and frame:IsA("GuiObject")) then return end
	local rail: Rail = {
		frame = frame,
		origPos = frame.Position,
		offPos = frame.Position,
		direction = direction,
		animating = false,
		token = 0,
	}
	rail.offPos = offscreenPos(rail)
	table.insert(rails, rail)

	frame:GetPropertyChangedSignal("Position"):Connect(function()
		if rail.animating then return end
		local pos = frame.Position
		if railsHidden then
			if pos ~= rail.offPos then
				rail.origPos = pos
				rail.offPos = offscreenPos(rail)
				rail.animating = true
				frame.Position = rail.offPos
				rail.animating = false
			end
		else
			rail.origPos = pos
			rail.offPos = offscreenPos(rail)
		end
	end)
end

local function slideRails(info: TweenInfo, target: (Rail) -> UDim2)
	for index, rail in ipairs(rails) do
		rail.token += 1
		local myToken = rail.token
		task.delay((index - 1) * SIDE_STAGGER, function()
			if rail.token ~= myToken or not rail.frame.Parent then return end
			rail.animating = true
			local tween = TweenService:Create(rail.frame, info, { Position = target(rail) })
			tween.Completed:Once(function()
				-- A newer slide owns the flag; clearing it here would let that slide's frames
				-- be misread as an owner re-seat.
				if rail.token == myToken then
					rail.animating = false
				end
			end)
			tween:Play()
		end)
	end
end

function SideRails.Hide()
	if railsHidden then return end
	railsHidden = true
	slideRails(SIDE_TWEEN_IN, function(rail)
		rail.offPos = offscreenPos(rail)
		return rail.offPos
	end)
end

function SideRails.Show()
	if entranceHeld then return end
	if not railsHidden then return end
	railsHidden = false
	slideRails(SIDE_TWEEN_OUT, function(rail)
		return rail.origPos
	end)
end

-- Parks the rails off screen (HUD.Enabled is still false, so nothing is visible) and
-- brings them in after the reveal, unless a panel is already up, in which case the
-- panel-state broadcast brings them in when it closes.
function SideRails.PlayEntrance(hud: ScreenGui)
	if #rails == 0 then return end

	entranceHeld = true
	railsHidden = true
	for _, rail in ipairs(rails) do
		rail.token += 1
		rail.offPos = offscreenPos(rail)
		rail.animating = true
		rail.frame.Position = rail.offPos
		rail.animating = false
	end

	local function reveal()
		entranceHeld = false
		if UIAnim.AnyPanelOpen() then return end
		SideRails.Show()
	end

	if hud.Enabled then
		task.delay(HUD_ENTRANCE_DELAY, reveal)
		return
	end
	local conn: RBXScriptConnection
	conn = hud:GetPropertyChangedSignal("Enabled"):Connect(function()
		if not hud.Enabled then return end
		conn:Disconnect()
		task.delay(HUD_ENTRANCE_DELAY, reveal)
	end)
end

return SideRails
