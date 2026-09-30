--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local HudKit = require(ReplicatedStorage.Shared.Util.HudKit)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local PullRetry = require(ReplicatedStorage.Shared.Util.PullRetry)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local UIKit = require(ReplicatedStorage.Shared.Util.UIKit)
local UIAnim = require(script.Parent:WaitForChild("UIAnim"))

local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")

local RESUBJECT_GAP = 0.5

local SpectateController = {}

local log = Log.new("SpectateController")
local player = Players.LocalPlayer

local nameLabel: TextLabel? = nil

local targets: { Player } = {}
local watchedUserId: number? = nil
local spectating = false
-- Close is "stop watching", not "close a window": it holds until the next match, so the strip
-- cannot pop back on the next broadcast.
local stopped = false
local matchId = -1
local answered = false
local nextSubjectCheck = 0
local refreshChrome: () -> () = function() end

local function humanoidOf(target: Player?): Humanoid?
	local character = target and target.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid:IsA("Humanoid") then humanoid else nil
end

local function watched(): Player?
	if not watchedUserId then
		return nil
	end
	for _, target in targets do
		if target.UserId == watchedUserId then
			return target
		end
	end
	return nil
end

local function applyCamera()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	local subject = if spectating then humanoidOf(watched()) else nil
	subject = subject or humanoidOf(player)
	if not subject then
		return
	end
	if camera.CameraSubject ~= subject then
		camera.CameraSubject = subject
	end
	camera.CameraType = Enum.CameraType.Custom
end

local function paint()
	local target = watched()
	if nameLabel then
		UIKit.SetText(nameLabel, if target then target.DisplayName else "")
	end
	refreshChrome()
end

local function setSpectating(on: boolean)
	if spectating == on then
		paint()
		return
	end
	spectating = on
	applyCamera()
	paint()
	Loader.HotbarController:SetHidden(on)
end

function SpectateController:IsSpectating(): boolean
	return spectating
end

function SpectateController:Watching(): Player?
	return watched()
end

function SpectateController:Cycle(step: number)
	local count = #targets
	if count == 0 then
		return
	end

	local current = 0
	for i, target in targets do
		if target.UserId == watchedUserId then
			current = i
			break
		end
	end

	watchedUserId = targets[((current - 1 + step) % count) + 1].UserId
	applyCamera()
	paint()
end

function SpectateController:Stop()
	stopped = true
	setSpectating(false)
end

function SpectateController:Init() end

function SpectateController:Start()
	local spectate = HudKit.Panel("Spectate")
	if not spectate then
		log:Warn("Main.Spectate not found; controller idle")
		return
	end
	spectate.Visible = false
	refreshChrome = UIAnim.Chrome(spectate, function()
		return spectating
	end)

	local plate = spectate:FindFirstChild("Watching")
	nameLabel = if plate then plate:FindFirstChildWhichIsA("TextLabel") else nil

	HudKit.Button(spectate:FindFirstChild("Next"), function()
		self:Cycle(1)
	end)
	HudKit.Button(spectate:FindFirstChild("Previous"), function()
		self:Cycle(-1)
	end)
	HudKit.Button(spectate:FindFirstChild("Close"), function()
		self:Stop()
	end)

	-- A fresh character is a fresh Humanoid, so the camera has to be pointed at it again.
	player.CharacterAdded:Connect(function()
		task.defer(applyCamera)
	end)

	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		answered = true

		if data.matchId ~= matchId then
			matchId = data.matchId
			stopped = false
			watchedUserId = nil
		end

		-- AliveUserIds sorts, so cycling means the same thing twice in a row.
		table.clear(targets)
		for _, userId in RoundView.AliveUserIds(data, player.UserId) do
			local other = Players:GetPlayerByUserId(userId)
			if other then
				table.insert(targets, other)
			end
		end

		local status = RoundView.StatusOf(data, player.UserId)
		local dead = status == "Caught" or status == "Escaped"
		if not watched() then
			watchedUserId = if targets[1] then targets[1].UserId else nil
		end

		setSpectating(
			RoundConfig.Spectate.Enabled
				and not stopped
				and dead
				and data.phase == "Active"
				and watchedUserId ~= nil
		)
	end)

	-- A target's character can stream in (or respawn) after the camera was pointed at it, which
	-- leaves the spectator watching their own corpse until something re-points it.
	RunService.Heartbeat:Connect(function()
		if not spectating then
			return
		end
		local now = os.clock()
		if now < nextSubjectCheck then
			return
		end
		nextSubjectCheck = now + RESUBJECT_GAP
		applyCamera()
	end)

	PullRetry.Run(RequestRoundState, function()
		return answered
	end, "SpectateController")
end

return SpectateController
