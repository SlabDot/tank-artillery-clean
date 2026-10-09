--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local TankModel = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("TankModel"))
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))

local SKIN_ATTRIBUTE = "SkinId"
local VIEW_NAME = "PlayerTankView"
local AIM_ANGLE = 35
local AIM_SWAY = 12
local AIM_SPEED = 0.7
-- A new skin swaps in like a drop: the old tank is yanked up out of view, the new one falls in spinning, lands
-- with a bounce and a dust puff, rocks on its tracks and raises its cannon.
local LIFT_SECONDS = 0.2
local LIFT_HEIGHT = 24
local LIFT_TURN = math.pi / 2
local DROP_SECONDS = 0.45
local DROP_TURNS = 1
local BOUNCE_SECONDS = 0.25
local BOUNCE_HEIGHT = 0.6
local LAND_PITCH = math.rad(5)
local LAND_ROCK_SECONDS = 1.5
local SWAP_RAISE_DELAY = 0.1
local SWAP_RAISE_SECONDS = 0.5
local DUST_PUFFS = 10
local DUST_SIZE = 1.4
local DUST_GROW = 3.2
local DUST_SPREAD = 1.7
local DUST_RISE = 0.9
local DUST_SECONDS = 0.6
local DUST_COLOR = Color3.fromRGB(214, 196, 160)
local DRIVE_DISTANCE = 34
local DRIVE_SECONDS = 2.2
local SETTLE_PITCH = math.rad(4)
local SETTLE_DAMPING = 5
local SETTLE_FREQUENCY = 14
local RAISE_DELAY = 0.25
local RAISE_SECONDS = 0.7
local REST_ANGLE = 4
-- The tank stands three-quarter on: its cannon points to one side of the screen (-1 left, 1 right) and this far
-- toward the camera, so the barrel reads in profile instead of looming at the lens.
local SHOW_SIDE = -1
local SHOW_TOWARD_CAMERA = math.rad(35)
local SPIN_FOLLOW = 12
local LOADING_ATTRIBUTE = "LoadingScreenDone"
-- A press that moves further than this is a camera drag, not a click on the tank.
local CLICK_SLOP = 8

local LobbyTankController = {}

local janitor = Janitor.new()
local marker: BasePart? = nil
local view: TankModel.Model? = nil
local previewId: string? = nil
local swap = { at = -math.huge, from = 0, skinId = SkinConfig.Default, landed = true }
local introAt: number? = nil
local showYaw = 0
local spin = { current = 0, goal = 0, lastFrame = os.clock() }

local function equippedSkin(): string
	local id = Players.LocalPlayer:GetAttribute(SKIN_ATTRIBUTE)
	return if SkinConfig.Exists(id) then id :: string else SkinConfig.Default
end

local function shownSkin(): string
	return previewId or equippedSkin()
end

local function easeOut(t: number): number
	return 1 - (1 - math.clamp(t, 0, 1)) ^ 3
end

local function easeIn(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return clamped * clamped
end

-- Returns the skin swap's turn, height, nose pitch and how far the cannon has raised (0..1).
local function swapPose(now: number): (number, number, number, number)
	local t = now - swap.at
	if t < LIFT_SECONDS then
		local u = easeIn(t / LIFT_SECONDS)
		return u * LIFT_TURN, swap.from + (LIFT_HEIGHT - swap.from) * u, 0, 0
	end
	local fall = (t - LIFT_SECONDS) / DROP_SECONDS
	if fall < 1 then
		return (1 - fall) ^ 2 * math.pi * 2 * DROP_TURNS, LIFT_HEIGHT * (1 - easeIn(fall)), 0, 0
	end
	local landed = t - LIFT_SECONDS - DROP_SECONDS
	local bounce = if landed < BOUNCE_SECONDS then math.sin(landed / BOUNCE_SECONDS * math.pi) * BOUNCE_HEIGHT else 0
	local pitch = if landed < LAND_ROCK_SECONDS
		then -LAND_PITCH * math.exp(-landed * SETTLE_DAMPING) * math.sin(landed * SETTLE_FREQUENCY)
		else 0
	return 0, bounce, pitch, easeOut((landed - SWAP_RAISE_DELAY) / SWAP_RAISE_SECONDS)
end

local function puffDust(spot: BasePart)
	local ground = spot.CFrame * CFrame.new(0, -spot.Size.Y / 2, 0)
	local info = TweenInfo.new(DUST_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	for index = 1, DUST_PUFFS do
		local around = index / DUST_PUFFS * math.pi * 2
		local edge = Vector3.new(math.cos(around) * spot.Size.X / 2, 0.3, math.sin(around) * spot.Size.Z / 2)
		local puff = Instance.new("Part")
		puff.Name = "Dust"
		puff.Shape = Enum.PartType.Ball
		puff.Anchored = true
		puff.CanCollide = false
		puff.CanQuery = false
		puff.CanTouch = false
		puff.CastShadow = false
		puff.Material = Enum.Material.SmoothPlastic
		puff.Color = DUST_COLOR
		puff.Transparency = 0.2
		puff.Size = Vector3.one * DUST_SIZE
		puff.CFrame = ground * CFrame.new(edge)
		puff.Parent = Workspace
		local out = edge * Vector3.new(DUST_SPREAD, 1, DUST_SPREAD) + Vector3.new(0, DUST_RISE, 0)
		TweenService:Create(puff, info, {
			CFrame = ground * CFrame.new(out),
			Size = Vector3.one * DUST_GROW,
			Transparency = 1,
		}):Play()
		task.delay(DUST_SECONDS, puff.Destroy, puff)
	end
end

local function show()
	local spot = marker
	if not spot then
		return
	end
	local skinId = shownSkin()
	if not view then
		view = TankModel.Build(skinId, Workspace, VIEW_NAME, spot.Size.X)
		swap.skinId = skinId
		return
	end
	if swap.skinId == skinId then
		return
	end
	swap.skinId = skinId
	-- Mid-lift the new pick just replaces the one waiting to drop; otherwise the tank lifts from where it is.
	local now = os.clock()
	if now - swap.at >= LIFT_SECONDS then
		local _, height = swapPose(now)
		swap.from, swap.at, swap.landed = height, now, false
	end
end

local function flat(direction: Vector3): Vector3
	local level = Vector3.new(direction.X, 0, direction.Z)
	return if level.Magnitude > 0 then level.Unit else Vector3.xAxis
end

-- The turn about the marker's up axis that points the tank's cannon (its +X) to the SHOW_SIDE of the view, leaning
-- toward the camera.
local function yawFor(spot: BasePart): number
	local view = Maps.LobbyCameraView()
	if not view then
		return 0
	end
	local wanted = (
		flat(view.CFrame.RightVector) * SHOW_SIDE * math.cos(SHOW_TOWARD_CAMERA)
		- flat(view.CFrame.LookVector) * math.sin(SHOW_TOWARD_CAMERA)
	).Unit
	local forward = flat(spot.CFrame.XVector)
	return math.atan2(forward:Cross(wanted).Y, forward:Dot(wanted))
end

-- The tank waits off its spot behind the loading screen, then rolls in, rocks on the brake and raises the cannon.
-- Returns how far back along the track it is, the nose pitch, and how far the cannon has raised (0..1).
local function intro(now: number): (number, number, number)
	local started = introAt
	if not started then
		return -DRIVE_DISTANCE, 0, 0
	end
	local t = now - started
	local back = -DRIVE_DISTANCE * (1 - easeOut(t / DRIVE_SECONDS))
	local stopped = t - DRIVE_SECONDS
	local pitch = if stopped > 0
		then -SETTLE_PITCH * math.exp(-stopped * SETTLE_DAMPING) * math.sin(stopped * SETTLE_FREQUENCY)
		else 0
	local raise = easeOut((stopped - RAISE_DELAY) / RAISE_SECONDS)
	return back, pitch, raise
end

-- The marker is the tank's footprint: its bottom face is the ground and its length is the track length.
-- The tank lives in Workspace, not the Lobby folder, so streaming the lobby out never deletes it.
local function animate()
	local spot = marker
	if spot and not spot.Parent then
		spot = Maps.LobbyPlayerTank()
		marker = spot
		if spot then
			spot.Transparency = 1
		end
	end
	local model = view
	if not model or not spot then
		return
	end
	local now = os.clock()
	local dt = math.min(now - spin.lastFrame, 0.1)
	spin.lastFrame = now
	spin.current += (spin.goal - spin.current) * (1 - math.exp(-SPIN_FOLLOW * dt))
	local turn, height, landPitch, swapRaise = swapPose(now)
	if now - swap.at >= LIFT_SECONDS and model.skinId ~= swap.skinId then
		TankModel.SetSkin(model, swap.skinId)
	end
	if not swap.landed and now - swap.at >= LIFT_SECONDS + DROP_SECONDS then
		swap.landed = true
		puffDust(spot)
	end
	local back, pitch, raise = intro(now)
	local yaw = showYaw + spin.current + turn
	model.origin = spot.CFrame * CFrame.new(0, -spot.Size.Y / 2, 0) * CFrame.Angles(0, yaw, pitch + landPitch)
	local aim = AIM_ANGLE + math.sin(now * AIM_SPEED) * AIM_SWAY
	local angle = REST_ANGLE + (aim - REST_ANGLE) * math.min(raise, swapRaise)
	TankModel.Pose(model, Vector3.new(back, height, 0), 0, 0, angle, false)
end

-- The tank's parts are not queryable, so a click is tested against its box projected onto the screen.
function LobbyTankController:HitTest(point: Vector2): boolean
	local model, camera = view, Workspace.CurrentCamera
	local mesh = if model then model.instance:FindFirstChildOfClass("Model") else nil
	if not mesh or not camera then
		return false
	end
	local box, size = mesh:GetBoundingBox()
	local low, high = Vector2.new(math.huge, math.huge), Vector2.new(-math.huge, -math.huge)
	for _, x in { -0.5, 0.5 } do
		for _, y in { -0.5, 0.5 } do
			for _, z in { -0.5, 0.5 } do
				local screen, onScreen = camera:WorldToScreenPoint(box * (size * Vector3.new(x, y, z)))
				if not onScreen then
					return false
				end
				local flat = Vector2.new(screen.X, screen.Y)
				low, high = low:Min(flat), high:Max(flat)
			end
		end
	end
	return point.X >= low.X and point.X <= high.X and point.Y >= low.Y and point.Y <= high.Y
end

-- Turns the tank by `radians` on top of its standing angle, as when a viewer drags it round.
function LobbyTankController:Spin(radians: number)
	spin.goal += radians
end

-- Eases the tank back to its standing angle the short way round.
function LobbyTankController:ResetSpin()
	local turns = math.floor(spin.current / (math.pi * 2) + 0.5)
	spin.current -= turns * math.pi * 2
	spin.goal = 0
end

-- Shows `skinId` on the lobby tank without equipping it; nil goes back to the equipped skin.
function LobbyTankController:Preview(skinId: string?)
	previewId = if skinId and SkinConfig.Exists(skinId) then skinId else nil
	show()
end

local function isPointer(input: InputObject): boolean
	local kind = input.UserInputType
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

-- The tank has no button of its own, so a click on it in the world opens the Weapons panel's TANKS tab.
local function bindClick()
	local pressedAt: Vector3? = nil
	janitor:Add(UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		pressedAt = if not processed and isPointer(input) then input.Position else nil
	end), "Disconnect")
	janitor:Add(UserInputService.InputEnded:Connect(function(input: InputObject, processed: boolean)
		local start = pressedAt
		pressedAt = nil
		if processed or not start or not isPointer(input) or (input.Position - start).Magnitude > CLICK_SLOP then
			return
		end
		local point = Vector2.new(input.Position.X, input.Position.Y)
		if LobbyPanels.Current() == nil and LobbyTankController:HitTest(point) then
			Loader.WeaponsPanelController:Show("Tanks")
		end
	end), "Disconnect")
end

local function awaitMarker(): BasePart
	local found = Maps.LobbyPlayerTank()
	while not found do
		Workspace.DescendantAdded:Wait()
		found = Maps.LobbyPlayerTank()
	end
	return found
end

function LobbyTankController:Init() end

function LobbyTankController:Start()
	local spot = awaitMarker()
	spot.Transparency = 1
	marker = spot
	showYaw = yawFor(spot)
	show()
	local player = Players.LocalPlayer
	local function startIntro()
		if not introAt and player:GetAttribute(LOADING_ATTRIBUTE) == true then
			introAt = os.clock()
		end
	end
	janitor:Add(player:GetAttributeChangedSignal(LOADING_ATTRIBUTE):Connect(startIntro), "Disconnect")
	startIntro()
	janitor:Add(player:GetAttributeChangedSignal(SKIN_ATTRIBUTE):Connect(show), "Disconnect")
	janitor:Add(RunService.RenderStepped:Connect(animate), "Disconnect")
	bindClick()
end

return LobbyTankController
