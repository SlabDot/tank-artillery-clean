--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Maps = require(ReplicatedStorage.Shared.Util.Match.Maps)

local GLIDE = TweenInfo.new(1.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

local LobbyCameraController = {}

local janitor = Janitor.new()
local cameraJanitor = Janitor.new()
local view: BasePart? = nil
local glided = false
local glide: Tween? = nil

local function stopGlide()
	if glide then
		glide:Cancel()
		glide = nil
	end
end

-- Only the hand-off from the loading screen glides; coming back from a match cuts straight to the view.
local function enterLobby(camera: Camera, target: CFrame)
	stopGlide()
	local fromLoading = not glided and Players.LocalPlayer:GetAttribute("LoadingScreenDone") ~= true
	glided = true
	if not fromLoading then
		camera.CFrame = target
		return
	end
	local tween = TweenService:Create(camera, GLIDE, { CFrame = target })
	glide = tween
	tween:Play()
end

local function awaitView(): BasePart
	local found = Maps.LobbyCameraView()
	while not found do
		Workspace.DescendantAdded:Wait()
		found = Maps.LobbyCameraView()
	end
	return found
end

-- There is no character, so a Custom camera has nothing to follow. Whoever hands the camera back
-- (the loading screen, the arena leaving) sets Custom, and that is the cue to show the lobby again.
local function holdLobbyView(camera: Camera)
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		stopGlide()
	end
	if not view or camera.CameraType ~= Enum.CameraType.Custom then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	enterLobby(camera, view.CFrame)
end

local function bindCamera()
	cameraJanitor:Cleanup()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	cameraJanitor:Add(camera:GetPropertyChangedSignal("CameraType"):Connect(function()
		holdLobbyView(camera)
	end), "Disconnect")
	holdLobbyView(camera)
end

function LobbyCameraController:Init() end

function LobbyCameraController:Start()
	view = awaitView()
	janitor:Add(cameraJanitor, "Destroy")
	janitor:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera), "Disconnect")
	bindCamera()
end

return LobbyCameraController
