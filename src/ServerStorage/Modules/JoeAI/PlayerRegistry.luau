--!strict
--!optimize 2

-- // Roblox Services

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

-- // Imports

local Types = require(script.Parent.Types)

-- // Types

type TargetSnapshot = Types.TargetSnapshot

type PlayerRegistry = {
	players: {Player},
	playerSet: {[Player]: boolean},
	filter: ((Player) -> boolean)?,
	ignoredUntil: {[Player]: number},
	playerAddedConnection: RBXScriptConnection?,
	playerRemovingConnection: RBXScriptConnection?,
	started: boolean,
	AddPlayer: (self: PlayerRegistry, player: Player) -> (),
	RemovePlayer: (self: PlayerRegistry, player: Player) -> (),
	Start: (self: PlayerRegistry) -> (),
	SetFilter: (self: PlayerRegistry, filter: ((Player) -> boolean)?) -> (),
	Ignore: (self: PlayerRegistry, player: Player, seconds: number) -> (),
	IsEligible: (self: PlayerRegistry, player: Player) -> boolean,
	GetPlayers: (self: PlayerRegistry) -> {Player},
	GetSnapshot: (self: PlayerRegistry, player: Player) -> TargetSnapshot?,
	GetSnapshots: (self: PlayerRegistry) -> {TargetSnapshot},
	Destroy: (self: PlayerRegistry) -> (),
}

-- // Main

local PlayerRegistry = {}
PlayerRegistry.__index = PlayerRegistry

-- // Public Methods

function PlayerRegistry.new(): PlayerRegistry
	return setmetatable({
		players = {},
		playerSet = {},
		filter = nil,
		ignoredUntil = {},
		playerAddedConnection = nil,
		playerRemovingConnection = nil,
		started = false,
	}, PlayerRegistry) :: any
end

function PlayerRegistry.AddPlayer(self: PlayerRegistry, player: Player)
	if self.playerSet[player] then
		return
	end

	self.playerSet[player] = true
	table.insert(self.players, player)
end

function PlayerRegistry.RemovePlayer(self: PlayerRegistry, player: Player)
	if not self.playerSet[player] then
		return
	end

	self.playerSet[player] = nil
	self.ignoredUntil[player] = nil
	local index = table.find(self.players, player)
	if index then
		table.remove(self.players, index)
	end
end

function PlayerRegistry.Start(self: PlayerRegistry)
	if self.started then
		return
	end
	self.started = true

	self.playerAddedConnection = Players.PlayerAdded:Connect(function(player)
		self:AddPlayer(player)
	end)
	self.playerRemovingConnection = Players.PlayerRemoving:Connect(function(player)
		self:RemovePlayer(player)
	end)

	for _, player in Players:GetPlayers() do
		self:AddPlayer(player)
	end
end

function PlayerRegistry.SetFilter(self: PlayerRegistry, filter: ((Player) -> boolean)?)
	self.filter = filter
end

function PlayerRegistry.Ignore(self: PlayerRegistry, player: Player, seconds: number)
	self.ignoredUntil[player] = os.clock() + seconds
end

function PlayerRegistry.IsEligible(self: PlayerRegistry, player: Player): boolean
	if not self.playerSet[player] or player.Parent ~= Players then
		return false
	end
	local ignoredUntil = self.ignoredUntil[player]
	if ignoredUntil then
		if os.clock() < ignoredUntil then
			return false
		end
		self.ignoredUntil[player] = nil
	end
	local filter = self.filter
	return filter == nil or filter(player)
end

function PlayerRegistry.GetPlayers(self: PlayerRegistry): {Player}
	if not self.filter and next(self.ignoredUntil) == nil then
		return self.players
	end
	local eligible: {Player} = {}
	for _, player in self.players do
		if self:IsEligible(player) then
			table.insert(eligible, player)
		end
	end
	return eligible
end

function PlayerRegistry.GetSnapshot(self: PlayerRegistry, player: Player): TargetSnapshot?
	if not self:IsEligible(player) then
		return nil
	end

	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not character:IsDescendantOf(Workspace)
		or not rootPart or not rootPart:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil
	end

	local characterModel = character :: Model
	local baseRootPart = rootPart :: BasePart
	local characterHumanoid = humanoid :: Humanoid
	local position = baseRootPart.Position
	local velocity = baseRootPart.AssemblyLinearVelocity
	if not (position.Magnitude < math.huge and velocity.Magnitude < math.huge) then
		return nil
	end
	return {
		player = player,
		character = characterModel,
		rootPart = baseRootPart,
		humanoid = characterHumanoid,
		position = position,
		velocity = velocity,
	}
end

function PlayerRegistry.GetSnapshots(self: PlayerRegistry): {TargetSnapshot}
	local snapshots: {TargetSnapshot} = {}
	for _, player in self.players do
		local snapshot = self:GetSnapshot(player)
		if snapshot then
			table.insert(snapshots, snapshot)
		end
	end
	return snapshots
end

function PlayerRegistry.Destroy(self: PlayerRegistry)
	if self.playerAddedConnection then
		self.playerAddedConnection:Disconnect()
		self.playerAddedConnection = nil
	end
	if self.playerRemovingConnection then
		self.playerRemovingConnection:Disconnect()
		self.playerRemovingConnection = nil
	end

	table.clear(self.players)
	table.clear(self.playerSet)
	table.clear(self.ignoredUntil)
	self.filter = nil
	self.started = false
end

return PlayerRegistry
