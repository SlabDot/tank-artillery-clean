--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local EscapeState = Packet("EscapeState")
local PlayerEscapedPacket = Packet("PlayerEscaped")
local Notify = Packet("Notify")

local EXIT_TAG = "JoeEscape"
local TICK_SECONDS = 0.2

local EscapeService = {}

local log = Log.new("EscapeService")
local exits: { BasePart } = {}
local progress: { [Player]: number } = {}
local graceTimer: TimerKit.Timer? = nil
local announcedOpen = false

local function sendProgress(player: Player, seconds: number, exit: BasePart?)
	EscapeState:FireClient(player, {
		exitUid = if exit then exit:GetFullName() else nil,
		progress = math.clamp(seconds / RoundConfig.Timing.EscapeHoldSeconds, 0, 1),
	})
end

local function resetProgress(player: Player)
	if progress[player] then
		progress[player] = nil
		sendProgress(player, 0, nil)
	end
end

local function exitNear(position: Vector3): BasePart?
	for _, exit in exits do
		if (exit.Position - position).Magnitude <= RoundConfig.Exits.ZoneRadius then
			return exit
		end
	end
	return nil
end

local function setExitsLit(lit: boolean)
	for _, exit in exits do
		exit:SetAttribute("Open", lit)
	end
end

function EscapeService:_escape(player: Player)
	progress[player] = nil
	sendProgress(player, 0, nil)

	local RoundService = Loader.RoundService
	local secondsLeft = RoundService:SecondsRemaining()
	GameEvents.PlayerEscaped:Fire(player, secondsLeft)
	PlayerEscapedPacket:Fire({ userId = player.UserId, timeSurvived = RoundConfig.Phases.Active - secondsLeft })
	log:Info("%s escaped with %ds left", player.Name, secondsLeft)

	if graceTimer then
		return
	end
	graceTimer = TimerKit.Start(RoundConfig.Timing.EscapeGraceSeconds)
	for _, member in RoundService:GetPlayers() do
		if member ~= player and member.Parent and RoundService:IsInRound(member) then
			Notify:FireClient(member, {
				text = `{player.DisplayName} escaped! {RoundConfig.Timing.EscapeGraceSeconds}s to get out`,
				kind = "info",
			})
		end
	end
end

function EscapeService:_tick()
	local RoundService = Loader.RoundService
	local ObjectiveService = Loader.ObjectiveService
	if RoundService:GetPhase() ~= "Active" then
		return
	end

	if graceTimer and TimerKit.IsDone(graceTimer) then
		RoundService:EndRound("Escaped")
		return
	end

	if not ObjectiveService:ExitsOpen() then
		return
	end
	if not announcedOpen then
		announcedOpen = true
		if RoundConfig.Exits.BroadcastWhenUnlocked then
			setExitsLit(true)
		end
		if #exits == 0 then
			log:Warn("the exits opened but no %s parts exist in the house; nobody can escape", EXIT_TAG)
		end
	end

	for _, player in RoundService:GetPlayers() do
		if not RoundService:IsInRound(player) then
			resetProgress(player)
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local exit = if root and root:IsA("BasePart") then exitNear(root.Position) else nil
		if not exit then
			resetProgress(player)
			continue
		end

		local held = (progress[player] or 0) + TICK_SECONDS
		progress[player] = held
		if held >= RoundConfig.Timing.EscapeHoldSeconds then
			self:_escape(player)
		else
			sendProgress(player, held, exit)
		end
	end
end

function EscapeService:_reset()
	for player in progress do
		if player.Parent then
			sendProgress(player, 0, nil)
		end
	end
	table.clear(progress)
	setExitsLit(false)
	graceTimer = nil
	announcedOpen = false
end

function EscapeService:Init() end

function EscapeService:Start()
	GameEvents.RoundStarted:Connect(function()
		self:_reset()
		exits = Maps.TaggedParts(EXIT_TAG)
		if #exits < RoundConfig.Exits.Count then
			log:Warn("expected %d %s exits, found %d", RoundConfig.Exits.Count, EXIT_TAG, #exits)
		end
		setExitsLit(false)
	end)

	GameEvents.RoundEnded:Connect(function()
		self:_reset()
	end)

	-- A grab interrupts an escape in progress; the player has to stand in the zone again.
	GameEvents.PlayerGrabbed:Connect(function(player: Player)
		resetProgress(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		progress[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			local ok, err = pcall(function()
				self:_tick()
			end)
			if not ok then
				log:Error("tick failed: %s", tostring(err))
			end
		end
	end)
end

return EscapeService
