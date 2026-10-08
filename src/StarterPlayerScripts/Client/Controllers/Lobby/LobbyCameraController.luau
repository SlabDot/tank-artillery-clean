--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)

local LobbyCameraController = {}

local janitor = Janitor.new()
local cameraJanitor = Janitor.new()
local view: BasePart? = nil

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
	if not view or camera.CameraType ~= Enum.CameraType.Custom then
		return
	end
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = view.CFrame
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
