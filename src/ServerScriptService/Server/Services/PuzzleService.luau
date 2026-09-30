--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)

local Notify = Packet("Notify")

local LASER_TAG = "JoeLaser"
local ALARM_TAG = "JoeAlarm"
local ALARM_OBJECTIVE = "LaserButton"
local ALARM_NOISE = "Scripted"
local FLASH_COLOR = Color3.fromRGB(255, 40, 40)
local FLASH_PERIOD = 0.35

type Look = {
	color: Color3,
	material: Enum.Material,
}

local PuzzleService = {}

local log = Log.new("PuzzleService")
local janitor = Janitor.new()
local lastTrip: { [Player]: number } = {}
local flashToken = 0
-- Captured once, so a second flash starting mid-flash never saves the red as the original.
local baseLooks: { [BasePart]: Look } = {}

local function alarmParts(): { BasePart }
	local parts: { BasePart } = {}
	for _, alarm in Maps.Tagged(ALARM_TAG) do
		if alarm:IsA("BasePart") then
			table.insert(parts, alarm)
		end
		for _, descendant in alarm:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(parts, descendant)
			end
		end
	end
	return parts
end

function PuzzleService:FlashAlarms()
	flashToken += 1
	local token = flashToken
	local looks: { [BasePart]: Look } = {}
	for _, part in alarmParts() do
		baseLooks[part] = baseLooks[part] or { color = part.Color, material = part.Material }
		looks[part] = baseLooks[part]
	end
	task.spawn(function()
		local lit = false
		local deadline = os.clock() + RoundConfig.Puzzles.AlarmFlashSeconds
		while os.clock() < deadline and token == flashToken do
			lit = not lit
			for part, look in looks do
				part.Color = if lit then FLASH_COLOR else look.color
				part.Material = if lit then Enum.Material.Neon else look.material
			end
			task.wait(FLASH_PERIOD)
		end
		for part, look in looks do
			part.Color = look.color
			part.Material = look.material
		end
	end)
end

function PuzzleService:_raiseAlarm(player: Player, position: Vector3)
	local profile = JoeConfig.Hearing[ALARM_NOISE]
	GameEvents.NoiseEmitted:Fire(player, ALARM_NOISE :: any, position, profile.loudness)
	self:FlashAlarms()
end

function PuzzleService:_onLaserTouched(laser: BasePart, hit: BasePart)
	-- A killed laser is hidden by ObjectiveService; an invisible beam must not still trip.
	if laser.Transparency >= 1 then
		return
	end
	local character = hit:FindFirstAncestorOfClass("Model")
	local player = character and Players:GetPlayerFromCharacter(character)
	if not player or not Loader.RoundService:IsInRound(player) then
		return
	end
	local now = os.clock()
	if now - (lastTrip[player] or -math.huge) < RoundConfig.Puzzles.LaserAlarmCooldown then
		return
	end
	lastTrip[player] = now

	self:_raiseAlarm(player, laser.Position)
	Notify:FireClient(player, { text = "You tripped the laser alarm! Joe heard that.", kind = "error" })
	log:Info("%s tripped a laser", player.Name)
end

function PuzzleService:_setup()
	janitor:Cleanup()
	table.clear(lastTrip)
	for _, laser in Maps.TaggedParts(LASER_TAG) do
		-- The beams are thin enough to step through; CanTouch stays on so crossing one is heard.
		laser.CanTouch = true
		janitor:Add(laser.Touched:Connect(function(hit: BasePart)
			self:_onLaserTouched(laser, hit)
		end), "Disconnect")
	end
end

function PuzzleService:Init() end

function PuzzleService:Start()
	GameEvents.RoundStarted:Connect(function()
		self:_setup()
	end)
	GameEvents.RoundEnded:Connect(function()
		janitor:Cleanup()
		flashToken += 1
	end)
	GameEvents.ObjectiveCompleted:Connect(function(_player: Player, objectiveId: string)
		if objectiveId == ALARM_OBJECTIVE then
			self:FlashAlarms()
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastTrip[player] = nil
	end)
end

return PuzzleService
