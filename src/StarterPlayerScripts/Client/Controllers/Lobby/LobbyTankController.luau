--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local TankModel = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("TankModel"))

local SKIN_ATTRIBUTE = "SkinId"
local VIEW_NAME = "PlayerTankView"
local AIM_ANGLE = 35
local AIM_SWAY = 12
local AIM_SPEED = 0.7
local HOP_SECONDS = 0.45
local HOP_HEIGHT = 1.6
local SPIN_SECONDS = 0.6

local LobbyTankController = {}

local janitor = Janitor.new()
local marker: BasePart? = nil
local view: TankModel.Model? = nil
local previewId: string? = nil
local swappedAt = -math.huge

local function equippedSkin(): string
	local id = Players.LocalPlayer:GetAttribute(SKIN_ATTRIBUTE)
	return if SkinConfig.Exists(id) then id :: string else SkinConfig.Default
end

local function shownSkin(): string
	return previewId or equippedSkin()
end

local function show()
	local spot = marker
	if not spot then
		return
	end
	local skinId = shownSkin()
	if view then
		if view.skinId == skinId then
			return
		end
		TankModel.SetSkin(view, skinId)
	else
		view = TankModel.Build(skinId, Workspace, VIEW_NAME, spot.Size.X)
	end
	swappedAt = os.clock()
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
	local since = now - swappedAt
	local hop = if since < HOP_SECONDS then math.sin(since / HOP_SECONDS * math.pi) * HOP_HEIGHT else 0
	local turn = if since < SPIN_SECONDS then (1 - since / SPIN_SECONDS) ^ 2 * math.pi * 2 else 0
	model.origin = spot.CFrame * CFrame.new(0, -spot.Size.Y / 2, 0) * CFrame.Angles(0, turn, 0)
	local angle = AIM_ANGLE + math.sin(now * AIM_SPEED) * AIM_SWAY
	TankModel.Pose(model, Vector3.new(0, hop, 0), 0, 0, angle, false)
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

-- Shows `skinId` on the lobby tank without equipping it; nil goes back to the equipped skin.
function LobbyTankController:Preview(skinId: string?)
	previewId = if skinId and SkinConfig.Exists(skinId) then skinId else nil
	show()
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
	show()
	janitor:Add(Players.LocalPlayer:GetAttributeChangedSignal(SKIN_ATTRIBUTE):Connect(show), "Disconnect")
	janitor:Add(RunService.RenderStepped:Connect(animate), "Disconnect")
end

return LobbyTankController
