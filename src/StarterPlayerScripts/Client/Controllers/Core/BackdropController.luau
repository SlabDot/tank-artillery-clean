--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer

-- Card art marked `Backdrop` idles: a background with a `BackdropSize` drifts inside the card (a zoomed ImageRect
-- over the source's pixels), an authored `shine` overlay sweeps a glint across now and then, and the card's ray glow
-- turns slowly. The shop and inventory turn their own glows (ShopMotion.Idle, InventoryController), so those are skipped.
local ATTRIBUTE = "Backdrop"
local SIZE_ATTRIBUTE = "BackdropSize"
local SHINE_NAME = "shine"
local GLOW_NAMES = { glow = true, card_glow = true, swirl = true }
local SELF_TURNING_GUIS = { "LobbyShop", "LobbyInventory" }
local ZOOM = 0.8
local DRIFT_MIN, DRIFT_MAX = 5, 8
local SHINE_SECONDS = 0.9
local SHINE_GAP_MIN, SHINE_GAP_MAX = 2.5, 6
local SHINE_FROM = Vector2.new(-1, 0)
local SHINE_TO = Vector2.new(1, 0)
local GLOW_TURN_SECONDS = 14

local BackdropController = {}

local bound: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local random = Random.new()

local function corner(room: Vector2): Vector2
	return Vector2.new(math.floor(random:NextNumber() * room.X), math.floor(random:NextNumber() * room.Y))
end

-- ImageLabel and ImageButton share these properties but not a type.
local function drift(image: Instance, size: Vector2)
	local target = image :: any
	local window = Vector2.new(math.floor(size.X * ZOOM), math.floor(size.Y * ZOOM))
	local room = size - window
	target.ImageRectSize = window
	target.ImageRectOffset = corner(room)
	local info = TweenInfo.new(
		random:NextNumber(DRIFT_MIN, DRIFT_MAX),
		Enum.EasingStyle.Sine,
		Enum.EasingDirection.InOut,
		-1,
		true
	)
	TweenService:Create(image, info, { ImageRectOffset = corner(room) }):Play()
end

local function shine(image: Instance)
	local overlay = image:FindFirstChild(SHINE_NAME)
	local gradient = overlay and overlay:FindFirstChildOfClass("UIGradient")
	if not gradient then
		return
	end
	local sweep = gradient :: UIGradient
	local info = TweenInfo.new(SHINE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	task.spawn(function()
		task.wait(random:NextNumber(0, SHINE_GAP_MAX))
		while image.Parent do
			sweep.Offset = SHINE_FROM
			TweenService:Create(sweep, info, { Offset = SHINE_TO }):Play()
			task.wait(SHINE_SECONDS + random:NextNumber(SHINE_GAP_MIN, SHINE_GAP_MAX))
		end
	end)
end

local function turnGlows(image: Instance)
	for _, name in SELF_TURNING_GUIS do
		if image:FindFirstAncestor(name) then
			return
		end
	end
	local info = TweenInfo.new(GLOW_TURN_SECONDS, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1)
	for _, child in image:GetChildren() do
		if GLOW_NAMES[child.Name] and child:IsA("GuiObject") then
			child.Rotation = 0
			TweenService:Create(child, info, { Rotation = 360 }):Play()
		end
	end
end

local function bind(instance: Instance)
	if bound[instance] or instance:GetAttribute(ATTRIBUTE) ~= true then
		return
	end
	if not instance:IsA("ImageLabel") and not instance:IsA("ImageButton") then
		return
	end
	bound[instance] = true
	local size = instance:GetAttribute(SIZE_ATTRIBUTE)
	if typeof(size) == "Vector2" and size.X > 0 and size.Y > 0 then
		drift(instance, size)
	end
	shine(instance)
	turnGlows(instance)
end

function BackdropController:Init() end

function BackdropController:Start()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	playerGui.DescendantAdded:Connect(bind)
	for _, instance in playerGui:GetDescendants() do
		bind(instance)
	end
end

return BackdropController
