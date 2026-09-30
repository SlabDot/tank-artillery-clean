--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)

local HungerState = Packet("HungerState")
local RequestHungerState = Packet("RequestHungerState")

local HungerService = {}

local log = Log.new("HungerService")
local hunger: { [Player]: number } = {}
local starving: { [Player]: boolean } = {}
local lastSent: { [Player]: string } = {}

local function config()
	return GameConfig.Hunger
end

local function valueOf(player: Player): number
	local current = hunger[player]
	if current == nil then
		current = config().StartAt
		hunger[player] = current
	end
	return current
end

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.Health > 0 then humanoid else nil
end

local function isInRound(player: Player): boolean
	local RoundService = Loader.RoundService
	return RoundService ~= nil and RoundService:IsInRound(player)
end

local function push(player: Player, force: boolean?)
	if not player.Parent then
		return
	end

	local value = valueOf(player)
	local inRound = isInRound(player)
	local stamp = `{math.floor(value)}|{tostring(starving[player] == true)}|{tostring(inRound)}`
	if not force and lastSent[player] == stamp then
		return
	end
	lastSent[player] = stamp

	HungerState:FireClient(player, {
		hunger = value,
		max = config().Max,
		starving = starving[player] == true,
		canSprint = HungerService:CanSprint(player),
		inRound = inRound,
	})
end

-- Starving is sticky: it takes hold at zero and only lifts once the player has eaten back up
-- to SprintUnlockAt, so one apple does not undo the penalty for a fraction of a second.
local function applyStarving(player: Player)
	local settings = config()
	local value = valueOf(player)
	local wasStarving = starving[player] == true
	local nowStarving = if wasStarving then value < settings.SprintUnlockAt else value <= 0

	if nowStarving == wasStarving then
		return
	end
	starving[player] = nowStarving

	local SprintService = Loader.SprintService
	if SprintService then
		SprintService:Refresh(player)
	end
	log:Debug("%s is %s", player.Name, if nowStarving then "starving" else "no longer starving")
end

function HungerService:Get(player: Player): number
	return valueOf(player)
end

function HungerService:IsStarving(player: Player): boolean
	return starving[player] == true
end

function HungerService:CanSprint(player: Player): boolean
	return not self:IsStarving(player)
end

-- Returns how much hunger was actually restored, which is zero at a full bar. Callers treat
-- zero as a rejected use so a full player never burns a charge of food.
function HungerService:Feed(player: Player, amount: number): number
	if amount <= 0 then
		return 0
	end

	local settings = config()
	local before = valueOf(player)
	local after = math.min(settings.Max, before + amount)
	hunger[player] = after
	applyStarving(player)
	push(player, true)
	return after - before
end

function HungerService:Drain(player: Player, amount: number)
	if amount <= 0 then
		return
	end
	hunger[player] = math.max(0, valueOf(player) - amount)
	applyStarving(player)
	push(player)
end

function HungerService:Reset(player: Player)
	hunger[player] = config().StartAt
	if starving[player] then
		starving[player] = false
		local SprintService = Loader.SprintService
		if SprintService then
			SprintService:Refresh(player)
		end
	end
	push(player, true)
end

function HungerService:ResetAll()
	for _, player in Players:GetPlayers() do
		self:Reset(player)
	end
end

-- Drain scales with how fast the character is actually moving rather than a sprint flag, so
-- SprintService raising WalkSpeed makes players hungrier without this service knowing about it.
function HungerService:_multiplierFor(humanoid: Humanoid): number
	local settings = config()
	local root = humanoid.RootPart
	local speed = if root then Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
		else 0

	local walk = GameConfig.Movement.PlayerWalkSpeed
	if speed < 1 then
		return settings.IdleMultiplier
	end
	if speed <= walk + 1 then
		return 1
	end

	local over = math.clamp((speed - walk) / math.max(1, GameConfig.Movement.PlayerSprintSpeed - walk), 0, 1)
	return 1 + (settings.SprintMultiplier - 1) * over
end

function HungerService:_tick(delta: number)
	local settings = config()
	for _, player in Players:GetPlayers() do
		if not isInRound(player) then
			push(player)
			continue
		end

		local humanoid = humanoidOf(player)
		if not humanoid then
			continue
		end
		self:Drain(player, settings.DrainPerSecond * self:_multiplierFor(humanoid) * delta)
	end
end

function HungerService:Init() end

function HungerService:Start()
	PacketGuard.connect(RequestHungerState, "RequestHungerState", 1, function(player)
		push(player, true)
	end)

	Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function()
			push(player, true)
		end)
	end)

	GameEvents.RoundStarted:Connect(function()
		self:ResetAll()
	end)

	GameEvents.RoundEnded:Connect(function()
		self:ResetAll()
	end)

	Players.PlayerRemoving:Connect(function(player)
		hunger[player] = nil
		starving[player] = nil
		lastSent[player] = nil
	end)

	task.spawn(function()
		local settings = config()
		while true do
			task.wait(settings.TickSeconds)
			local ok, err = pcall(function()
				self:_tick(settings.TickSeconds)
			end)
			if not ok then
				log:Error("tick failed: %s", tostring(err))
			end
		end
	end)
end

return HungerService
