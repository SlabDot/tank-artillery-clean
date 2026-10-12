--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local OnScreen = require(script.Parent:WaitForChild("OnScreen"))

local LocalPlayer = Players.LocalPlayer

-- Card art marked `Backdrop` idles: a background with a `BackdropSize` drifts inside the card (a zoomed ImageRect
-- over the source's pixels), an authored `shine` overlay sweeps a glint across now and then, and the card's ray glow
-- turns slowly. The shop and inventory turn their own glows (ShopMotion.Idle, InventoryController), so those are skipped.
-- Only cards on screen animate: one sweep checks them all a few times a second and pauses the rest, because a long
-- list (the level road holds two hundred of these) would otherwise animate every hidden card, every frame.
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
local CHECK_SECONDS = 0.25

type Entry = {
	image: GuiObject,
	tweens: { Tween },
	shine: UIGradient?,
	nextShine: number,
	playing: boolean,
}

local BackdropController = {}

local entries: { [Instance]: Entry } = setmetatable({}, { __mode = "k" }) :: any
local random = Random.new()
local shineInfo = TweenInfo.new(SHINE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

local function corner(room: Vector2): Vector2
	return Vector2.new(math.floor(random:NextNumber() * room.X), math.floor(random:NextNumber() * room.Y))
end

-- ImageLabel and ImageButton share these properties but not a type.
local function drift(image: Instance, size: Vector2): Tween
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
	return TweenService:Create(image, info, { ImageRectOffset = corner(room) })
end

local function glowTweens(image: Instance, into: { Tween })
	for _, name in SELF_TURNING_GUIS do
		if image:FindFirstAncestor(name) then
			return
		end
	end
	local info = TweenInfo.new(GLOW_TURN_SECONDS, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1)
	for _, child in image:GetChildren() do
		if GLOW_NAMES[child.Name] and child:IsA("GuiObject") then
			child.Rotation = 0
			table.insert(into, TweenService:Create(child, info, { Rotation = 360 }))
		end
	end
end

local function setPlaying(entry: Entry, playing: boolean)
	if entry.playing == playing then
		return
	end
	entry.playing = playing
	for _, tween in entry.tweens do
		if playing then
			tween:Play()
		else
			tween:Pause()
		end
	end
end

local function sweep(now: number)
	for image, entry in entries do
		if not image.Parent then
			entries[image] = nil
			continue
		end
		local shown = OnScreen.Check(entry.image)
		setPlaying(entry, shown)
		local gradient = entry.shine
		if shown and gradient and now >= entry.nextShine then
			entry.nextShine = now + SHINE_SECONDS + random:NextNumber(SHINE_GAP_MIN, SHINE_GAP_MAX)
			gradient.Offset = SHINE_FROM
			TweenService:Create(gradient, shineInfo, { Offset = SHINE_TO }):Play()
		end
	end
end

local function bind(instance: Instance)
	if entries[instance] or instance:GetAttribute(ATTRIBUTE) ~= true then
		return
	end
	if not instance:IsA("ImageLabel") and not instance:IsA("ImageButton") then
		return
	end
	local tweens: { Tween } = {}
	local size = instance:GetAttribute(SIZE_ATTRIBUTE)
	if typeof(size) == "Vector2" and size.X > 0 and size.Y > 0 then
		table.insert(tweens, drift(instance, size))
	end
	glowTweens(instance, tweens)
	local overlay = instance:FindFirstChild(SHINE_NAME)
	entries[instance] = {
		image = instance :: GuiObject,
		tweens = tweens,
		shine = overlay and overlay:FindFirstChildOfClass("UIGradient"),
		nextShine = os.clock() + random:NextNumber(0, SHINE_GAP_MAX),
		playing = false,
	}
end

function BackdropController:Init() end

function BackdropController:Start()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	playerGui.DescendantAdded:Connect(bind)
	for _, instance in playerGui:GetDescendants() do
		bind(instance)
	end
	task.spawn(function()
		while true do
			sweep(os.clock())
			task.wait(CHECK_SECONDS)
		end
	end)
end

return BackdropController
