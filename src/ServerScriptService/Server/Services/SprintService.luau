--!strict
-- Sprinting. There is no stamina resource: the cost of running is hunger, which drains faster on
-- its own because HungerService scales drain by the character's real speed.
--
-- This service is the ONLY writer of a player's Humanoid.WalkSpeed. Sprinting and starving both
-- want that property, so they are resolved in one place (_speedFor) instead of racing each other;
-- HungerService owns the starving flag and asks for a Refresh when it flips.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)

local SprintIntent = Packet("SprintIntent")

local MIN_INTENT_GAP = 0.05

local SprintService = {}

local log = Log.new("SprintService")
local sprinting: { [Player]: boolean } = {}
local lastIntentAt: { [Player]: number } = {}

local function humanoidOf(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid:IsA("Humanoid") and humanoid.Health > 0 then humanoid else nil
end

local function isStarving(player: Player): boolean
	local HungerService = Loader.HungerService
	return HungerService ~= nil and HungerService:IsStarving(player) == true
end

function SprintService:IsSprinting(player: Player): boolean
	return sprinting[player] == true
end

function SprintService:CanSprint(player: Player): boolean
	return not isStarving(player)
end

function SprintService:_speedFor(player: Player): number
	local movement = GameConfig.Movement
	if isStarving(player) then
		return movement.PlayerWalkSpeed * GameConfig.Hunger.StarvingWalkSpeedMultiplier
	end
	local ClassService = Loader.ClassService
	local walk = movement.PlayerWalkSpeed * (if ClassService then ClassService:Perk(player, "WalkSpeedMul") else 1)
	if sprinting[player] then
		return movement.PlayerSprintSpeed * (if ClassService then ClassService:Perk(player, "SprintSpeedMul") else 1)
	end
	return walk
end

-- Called by HungerService when the starving flag flips, and on every respawn: a fresh character
-- comes back at the stock WalkSpeed with no memory of the penalty it was under.
function SprintService:Refresh(player: Player)
	local humanoid = humanoidOf(player)
	if humanoid then
		humanoid.WalkSpeed = self:_speedFor(player)
	end
end

function SprintService:_set(player: Player, wants: boolean)
	local allowed = wants and self:CanSprint(player)
	if allowed == (sprinting[player] == true) then
		return
	end
	sprinting[player] = allowed
	self:Refresh(player)
end

function SprintService:Stop(player: Player)
	self:_set(player, false)
end

function SprintService:Init() end

function SprintService:Start()
	-- Not behind PacketGuard: a dropped sprint release would leave the player sprinting with no
	-- way to stop. Validated and rate-limited here instead.
	SprintIntent.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.sprinting) ~= "boolean" then
			return
		end
		local now = os.clock()
		if now - (lastIntentAt[player] or 0) < MIN_INTENT_GAP then
			return
		end
		lastIntentAt[player] = now
		self:_set(player, data.sprinting)
	end)

	local function watch(player: Player)
		local function onCharacter(character: Model)
			sprinting[player] = false
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid and humanoid:IsA("Humanoid") then
				humanoid.Died:Connect(function()
					self:Stop(player)
				end)
			end
			self:Refresh(player)
		end

		player.CharacterAdded:Connect(onCharacter)
		if player.Character then
			task.spawn(onCharacter, player.Character)
		end
	end

	-- Ignite can land after a player is already in, so PlayerAdded alone would miss them.
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerAdded:Connect(watch)

	Players.PlayerRemoving:Connect(function(player)
		sprinting[player] = nil
		lastIntentAt[player] = nil
	end)

	log:Debug("sprint speed %d, walk %d", GameConfig.Movement.PlayerSprintSpeed, GameConfig.Movement.PlayerWalkSpeed)
end

return SprintService
