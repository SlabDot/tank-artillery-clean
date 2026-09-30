--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local Awareness = require(ServerStorage.Modules.JoeAI.Awareness)
local ControllerRegistry = require(ServerStorage.Modules.JoeAI.ControllerRegistry)

local JoeStunnedPacket = Packet("JoeStunned")

local REACH_SLACK = 4
-- Alarms and objective machinery: Joe hears these wherever he is.
local GLOBAL_NOISE = "Scripted"

local JoeService = {}

local log = Log.new("JoeService")
local controller: any = nil
local model: Model? = nil
local stunsThisRound = 0
local stunsByPlayer: { [Player]: number } = {}
local immuneUntil: TimerKit.Timer? = nil

-- Joe's own hearing scales a 0-1 strength by his difficulty's range, so a kind's authored radius
-- is expressed as a fraction of the longest range any difficulty hears at.
local function noiseStrength(kind: string, loudness: number): number
	local profile = JoeConfig.Hearing[kind]
	if not profile then
		return math.clamp(loudness, 0, 1)
	end
	return math.clamp(profile.radius / JoeConfig.HearingReferenceRange, 0, 1)
end

-- Joe's eligible targets: in the round, and not hidden from him. A player he watched climb into
-- a spot is not concealed, so he keeps coming.
local function targetable(player: Player): boolean
	if not Loader.RoundService:IsInRound(player) then
		return false
	end
	if Loader.CatchService:IsInGrace(player) then
		return false
	end
	local HidingService = Loader.HidingService
	return not (HidingService and HidingService:IsConcealed(player))
end

local function spawnPart(): BasePart?
	local part = Loader.HouseService:JoeSpawn()
	if not part then
		log:Warn("no JoeSpawn in the house; Joe starts the round wherever he stood")
	end
	return part
end

-- True means this grab ends the player's round, which is what tells the jumpscare to finish them.
local function onCaught(player: Player): boolean
	return Loader.CatchService:RegisterCatch(player)
end

local function bind(joeModel: Model, bound: any)
	controller = bound
	model = joeModel
	bound:SetTargetFilter(targetable)
	bound:SetCaughtHandler(onCaught)
	if Loader.RoundService:GetPhase() == "Active" then
		bound:Wake(spawnPart())
	else
		bound:Sleep()
	end
end

function JoeService:Model(): Model?
	return model
end

function JoeService:Controller(): any
	return controller
end

function JoeService:Position(): Vector3?
	local rig = model
	local root = rig and rig:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

-- Every stun goes through here so the per-round, per-player and immunity caps hold no matter
-- which system caused it. `from` is where the stunning player stood; nil skips the reach check.
function JoeService:Stun(player: Player?, cause: GameEvents.StunCause, from: Vector3?): (boolean, string?)
	if not controller or Loader.RoundService:GetPhase() ~= "Active" then
		return false, "NoJoe"
	end
	if immuneUntil and not TimerKit.IsDone(immuneUntil) then
		return false, "Immune"
	end
	if stunsThisRound >= JoeConfig.Stun.MaxPerRound then
		return false, "RoundCap"
	end
	if player and (stunsByPlayer[player] or 0) >= JoeConfig.Stun.MaxPerPlayer then
		return false, "PlayerCap"
	end
	local position: Vector3? = self:Position()
	if from and (not position or (position - from).Magnitude > GameConfig.Interaction.Reach + REACH_SLACK) then
		return false, "OutOfReach"
	end

	local seconds = JoeConfig.Stun[cause]
	if type(seconds) == "number" and player then
		seconds *= Loader.ClassService:Perk(player, "StunDurationMul")
	end
	if type(seconds) ~= "number" or not controller:Stun(seconds) then
		return false, "Busy"
	end

	stunsThisRound += 1
	if player then
		stunsByPlayer[player] = (stunsByPlayer[player] or 0) + 1
	end
	immuneUntil = TimerKit.Start(seconds + JoeConfig.Stun.ImmunitySeconds)
	GameEvents.JoeStunned:Fire(player, cause, seconds)
	JoeStunnedPacket:Fire({ seconds = seconds, cause = cause })
	log:Info("Joe stunned for %ds by %s (%s)", seconds, if player then player.Name else "the house", cause)
	return true, nil
end

-- Whether Joe is actively after someone, which is what decides if he saw a player hide.
function JoeService:IsHunting(): boolean
	return controller ~= nil and controller.state == "chasing"
end

function JoeService:Init() end

function JoeService:Start()
	GameEvents.NoiseEmitted:Connect(function(player: Player?, kind: string, position: Vector3, loudness: number)
		if player then
			local strength = noiseStrength(kind, loudness) * Loader.ClassService:Perk(player, "NoiseMul")
			Awareness.ReportNoise(player, position, strength, kind == GLOBAL_NOISE)
		end
	end)

	GameEvents.RoundStarted:Connect(function()
		stunsThisRound = 0
		table.clear(stunsByPlayer)
		immuneUntil = nil
		if controller then
			controller:Wake(spawnPart())
		end
	end)
	GameEvents.RoundEnded:Connect(function()
		if controller then
			controller:Sleep()
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		stunsByPlayer[player] = nil
	end)
	ControllerRegistry.Observe(bind)
end

return JoeService
