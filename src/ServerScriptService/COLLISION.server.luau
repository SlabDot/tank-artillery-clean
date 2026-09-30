--!strict
--!optimize 2

-- // Roblox Services

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")

-- // Types

type PlayerBinding = {
	character: Model?,
	characterAddedConnection: RBXScriptConnection,
	descendantAddedConnection: RBXScriptConnection?,
}

-- // Variables

local playerBindings: {[Player]: PlayerBinding} = {}

-- // Local Methods

local function ensureGroup(name: string)
	pcall(function()
		PhysicsService:RegisterCollisionGroup(name)
	end)
end

local function assignPart(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CollisionGroup = "Players"
	end
end

local function bindCharacter(binding: PlayerBinding, character: Model)
	if binding.descendantAddedConnection then
		binding.descendantAddedConnection:Disconnect()
	end

	binding.character = character
	binding.descendantAddedConnection = character.DescendantAdded:Connect(assignPart)
	for _, instance in character:GetDescendants() do
		assignPart(instance)
	end
end

local function bindPlayer(player: Player)
	if playerBindings[player] then
		return
	end

	local binding: PlayerBinding
	binding = {
		character = nil,
		characterAddedConnection = player.CharacterAdded:Connect(function(character)
			bindCharacter(binding, character)
		end),
		descendantAddedConnection = nil,
	} :: PlayerBinding
	playerBindings[player] = binding

	if player.Character then
		bindCharacter(binding, player.Character)
	end
end

local function unbindPlayer(player: Player)
	local binding = playerBindings[player]
	if not binding then
		return
	end

	binding.characterAddedConnection:Disconnect()
	if binding.descendantAddedConnection then
		binding.descendantAddedConnection:Disconnect()
	end
	playerBindings[player] = nil
end

-- // Main

ensureGroup("Players")
ensureGroup("Joe")
PhysicsService:CollisionGroupSetCollidable("Players", "Joe", false)

Players.PlayerAdded:Connect(bindPlayer)
Players.PlayerRemoving:Connect(unbindPlayer)

for _, player in Players:GetPlayers() do
	bindPlayer(player)
end
