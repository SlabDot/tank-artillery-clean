--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)

export type Wipe = {
	root: GuiObject,
	left: GuiObject,
	right: GuiObject,
	pop: UIScale?,
	token: number,
}

-- The left door is anchored on its right edge and the right door on its left edge, so both meet at the middle.
local LEFT_OPEN = UDim2.fromScale(0, 0)
local RIGHT_OPEN = UDim2.fromScale(1, 0)
local SHUT = UDim2.fromScale(0.5, 0)
local EMBLEM_OUT = 0.6

local ScreenWipe = {}

local function tween(
	target: Instance,
	seconds: number,
	props: { [string]: any },
	style: Enum.EasingStyle,
	direction: Enum.EasingDirection
): Tween
	local created = TweenService:Create(target, TweenInfo.new(seconds, style, direction), props)
	created:Play()
	return created
end

-- `root` is the authored frame holding `left_door`, `right_door` and an optional `emblem` with a UIScale.
function ScreenWipe.Bind(root: GuiObject): Wipe?
	local left, right = root:FindFirstChild("left_door"), root:FindFirstChild("right_door")
	if not left or not left:IsA("GuiObject") or not right or not right:IsA("GuiObject") then
		return nil
	end
	local emblem = root:FindFirstChild("emblem")
	root.Visible = false
	return {
		root = root,
		left = left,
		right = right,
		pop = emblem and emblem:FindFirstChildOfClass("UIScale"),
		token = 0,
	}
end

-- The doors slide in from the screen edges; `onShut` runs once they meet, while the emblem pops in.
function ScreenWipe.Close(wipe: Wipe, seconds: number, onShut: () -> ())
	wipe.token += 1
	local token = wipe.token
	wipe.left.Position, wipe.right.Position = LEFT_OPEN, RIGHT_OPEN
	local pop = wipe.pop
	if pop then
		pop.Scale = 0
	end
	wipe.root.Visible = true
	Sfx.Play("Transition_Close")
	local quad, inward = Enum.EasingStyle.Quad, Enum.EasingDirection.In
	tween(wipe.left, seconds, { Position = SHUT }, quad, inward)
	tween(wipe.right, seconds, { Position = SHUT }, quad, inward).Completed:Once(function()
		if wipe.token ~= token then
			return
		end
		Sfx.Play("Transition_Slam")
		if pop then
			tween(pop, seconds, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		end
		onShut()
	end)
end

function ScreenWipe.Open(wipe: Wipe, seconds: number, onOpen: () -> ())
	wipe.token += 1
	local token = wipe.token
	Sfx.Play("Transition_Open")
	if wipe.pop then
		tween(wipe.pop, seconds * EMBLEM_OUT, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	end
	local quad, outward = Enum.EasingStyle.Quad, Enum.EasingDirection.Out
	tween(wipe.left, seconds, { Position = LEFT_OPEN }, quad, outward)
	tween(wipe.right, seconds, { Position = RIGHT_OPEN }, quad, outward).Completed:Once(function()
		if wipe.token == token then
			wipe.root.Visible = false
			onOpen()
		end
	end)
end

return ScreenWipe
