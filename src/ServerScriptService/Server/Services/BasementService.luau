--!strict
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local Awareness = require(ServerStorage.Modules.JoeAI.Awareness)

local Notify = Packet("Notify")

local HATCH_TAG = "JoeHatch"
local PROMPT_NAME = "HatchPrompt"
local ALARM_NOISE = "Scripted"
local HATCH_NOISE = "Door"
local REACH_SLACK = 4
local ARRIVAL_LIFT = 3
local STREAM_TIMEOUT = 3
local TICK_SECONDS = 1
local CALM_STATES = { roaming = true, idle = true, activity = true }

type Hatch = {
	id: string,
	top: BasePart?,
	bottom: BasePart?,
}

local BasementService = {}

local log = Log.new("BasementService")
local janitor = Janitor.new()
local hatches: { [string]: Hatch } = {}
local prompts: { [ProximityPrompt]: BasePart } = {}
local lastUse: { [Player]: number } = {}
local followToken = 0
local calmSeconds = 0

local function isBelow(position: Vector3): boolean
	return position.Y < RoundConfig.Basement.DepthY
end

local function otherEnd(part: BasePart): BasePart?
	local hatch = hatches[tostring(part:GetAttribute("HatchId"))]
	if not hatch then
		return nil
	end
	return if part == hatch.top then hatch.bottom else hatch.top
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function emit(player: Player, kind: string, position: Vector3)
	local profile = JoeConfig.Hearing[kind]
	GameEvents.NoiseEmitted:Fire(player, kind :: any, position, if profile then profile.loudness else 0.2)
end

function BasementService:JoeInBasement(): boolean
	local position = Loader.JoeService:Position()
	return position ~= nil and isBelow(position)
end

-- Joe takes the hatch after a short beat, arriving at `arrival` with a house-wide cue at `cue`
-- so he goes straight for what drew him. Only the latest request stands.
function BasementService:_sendJoe(arrival: BasePart, player: Player?, cue: Vector3)
	followToken += 1
	local token = followToken
	task.delay(RoundConfig.Basement.JoeFollowDelay, function()
		if token ~= followToken or Loader.RoundService:GetPhase() ~= "Active" then
			return
		end
		local controller = Loader.JoeService:Controller()
		if not controller or not controller:Relocate(arrival.Position) then
			return
		end
		calmSeconds = 0
		log:Info("Joe took the hatch to the %s", if isBelow(arrival.Position) then "basement" else "house")
		if player and player.Parent and Loader.RoundService:IsInRound(player) then
			Awareness.ReportNoise(player, cue, 1, true)
		end
		if isBelow(arrival.Position) then
			for _, member in Loader.RoundService:GetPlayers() do
				local root = rootOf(member)
				if root and isBelow(root.Position) then
					Notify:FireClient(member, { text = "The hatch creaks. Joe is coming down.", kind = "error" })
				end
			end
		end
	end)
end

function BasementService:_climb(player: Player, from: BasePart)
	local to = otherEnd(from)
	local root = rootOf(player)
	if not to or not root or not Loader.RoundService:IsInRound(player) then
		return
	end
	if (root.Position - from.Position).Magnitude > GameConfig.Interaction.Reach + REACH_SLACK then
		return
	end
	local now = os.clock()
	if now - (lastUse[player] or -math.huge) < RoundConfig.Basement.HatchCooldownSeconds then
		return
	end
	lastUse[player] = now

	local arrival = to.CFrame + Vector3.new(0, ARRIVAL_LIFT, 0)
	pcall(function()
		player:RequestStreamAroundAsync(arrival.Position, STREAM_TIMEOUT)
	end)
	local character = player.Character
	if not character or not character.Parent then
		return
	end
	emit(player, HATCH_NOISE, from.Position)
	character:PivotTo(arrival)
	emit(player, HATCH_NOISE, to.Position)

	local controller = Loader.JoeService:Controller()
	local joe = Loader.JoeService:Position()
	local hunted = controller and Loader.JoeService:IsHunting() and controller.perception:GetTargetPlayer() == player
	if hunted and joe and (joe - from.Position).Magnitude <= RoundConfig.Basement.JoeFollowRadius then
		self:_sendJoe(to, player, to.Position)
	end
end

function BasementService:_tick()
	if Loader.RoundService:GetPhase() ~= "Active" or not self:JoeInBasement() then
		calmSeconds = 0
		return
	end
	local controller = Loader.JoeService:Controller()
	if not controller or not CALM_STATES[controller.state] then
		calmSeconds = 0
		return
	end
	calmSeconds += TICK_SECONDS
	if calmSeconds < RoundConfig.Basement.JoeReturnCalmSeconds then
		return
	end
	calmSeconds = 0
	for _, hatch in hatches do
		if hatch.top and controller:Relocate(hatch.top.Position) then
			log:Info("Joe climbed back up from the basement")
			return
		end
	end
end

function BasementService:_setup()
	janitor:Cleanup()
	table.clear(prompts)
	followToken += 1
	calmSeconds = 0
	for _, hatch in hatches do
		for _, part in { hatch.top, hatch.bottom } do
			if not part then
				continue
			end
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = PROMPT_NAME
			prompt.ActionText = if part == hatch.top then "Climb down" else "Climb up"
			prompt.ObjectText = "Basement hatch"
			prompt.HoldDuration = RoundConfig.Basement.HatchHoldSeconds
			prompt.MaxActivationDistance = GameConfig.Interaction.Reach
			prompt.RequiresLineOfSight = false
			prompt.Parent = part
			janitor:Add(prompt, "Destroy")
			prompts[prompt] = part
		end
	end
end

function BasementService:Init() end

function BasementService:Start()
	for _, part in Maps.TaggedParts(HATCH_TAG) do
		local id = tostring(part:GetAttribute("HatchId"))
		local hatch: Hatch = hatches[id] or { id = id }
		hatches[id] = hatch
		if part:GetAttribute("Side") == "Bottom" then
			hatch.bottom = part
		else
			hatch.top = part
		end
	end
	for id, hatch in hatches do
		if not hatch.top or not hatch.bottom then
			log:Warn("hatch '%s' needs both a Top and a Bottom %s part", id, HATCH_TAG)
		end
	end

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local part = prompts[prompt]
		if part then
			self:_climb(player, part)
		end
	end)

	-- An alarm below the house brings Joe down to it, wherever he is.
	GameEvents.NoiseEmitted:Connect(function(player: Player?, kind: string, position: Vector3)
		if kind ~= ALARM_NOISE or not isBelow(position) or self:JoeInBasement() then
			return
		end
		for _, hatch in hatches do
			if hatch.bottom then
				self:_sendJoe(hatch.bottom, player, position)
				return
			end
		end
	end)

	GameEvents.RoundStarted:Connect(function()
		self:_setup()
	end)
	GameEvents.RoundEnded:Connect(function()
		janitor:Cleanup()
		table.clear(prompts)
		followToken += 1
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastUse[player] = nil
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

return BasementService
