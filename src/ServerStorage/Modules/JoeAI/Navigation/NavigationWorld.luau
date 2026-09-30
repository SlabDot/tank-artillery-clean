--!strict
--!optimize 2

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Parent.Config)

export type ProbeContext = {
	Raycast: RaycastParams,
	Overlap: OverlapParams,
	Forbidden: OverlapParams?,
	Revision: number,
}

export type Agent = {
	_character: Model,
	_collisionGroup: string,
	_context: ProbeContext?,
	GetContext: (self: Agent) -> ProbeContext,
	Destroy: (self: Agent) -> (),
}

type ModifierRecord = {
	Part: BasePart?,
	PassThrough: boolean,
	Forbidden: boolean,
	Connections: { RBXScriptConnection },
}

local MODIFIER_CLASS = "PathfindingModifier"

local NavigationWorld = {}

local Agent = {}
Agent.__index = Agent

local records: { [PathfindingModifier]: ModifierRecord } = {}
local passThroughParts: { [BasePart]: number } = {}
local forbiddenParts: { [BasePart]: number } = {}
local characters: { Instance } = {}
local charactersDirty = true
local revision = 1
local started = false

local function bump()
	revision += 1
end

local function isForbiddenLabel(label: string): boolean
	return Config.AgentParameters.Costs[label] == math.huge
end

local function resolvePart(modifier: PathfindingModifier): BasePart?
	local ancestor = modifier.Parent

	while ancestor and ancestor ~= Workspace do
		if ancestor:IsA("BasePart") then
			return ancestor
		end

		ancestor = ancestor.Parent
	end

	return nil
end

local function adjust(set: { [BasePart]: number }, part: BasePart, delta: number): boolean
	local count = (set[part] or 0) + delta

	if count <= 0 then
		local existed = set[part] ~= nil
		set[part] = nil
		return existed
	end

	set[part] = count
	return count == delta
end

local function untrack(record: ModifierRecord)
	local part = record.Part

	if not part then
		return
	end

	local changed = false

	if record.PassThrough then
		changed = adjust(passThroughParts, part, -1) or changed
	end

	if record.Forbidden then
		changed = adjust(forbiddenParts, part, -1) or changed
	end

	record.Part = nil

	if changed then
		bump()
	end
end

local function track(modifier: PathfindingModifier, record: ModifierRecord)
	local part = modifier:IsDescendantOf(Workspace) and resolvePart(modifier) or nil
	record.Part = part
	record.PassThrough = modifier.PassThrough
	record.Forbidden = isForbiddenLabel(modifier.Label)

	if not part then
		return
	end

	local changed = false

	if record.PassThrough then
		changed = adjust(passThroughParts, part, 1) or changed
	end

	if record.Forbidden then
		changed = adjust(forbiddenParts, part, 1) or changed
	end

	if changed then
		bump()
	end
end

local function refresh(modifier: PathfindingModifier)
	local record = records[modifier]

	if not record then
		return
	end

	untrack(record)
	track(modifier, record)
end

local function unregister(modifier: PathfindingModifier)
	local record = records[modifier]

	if not record then
		return
	end

	records[modifier] = nil
	untrack(record)

	for _, connection in record.Connections do
		connection:Disconnect()
	end
end

local function register(modifier: PathfindingModifier)
	if records[modifier] then
		return
	end

	local record: ModifierRecord = {
		Part = nil,
		PassThrough = false,
		Forbidden = false,
		Connections = {},
	}
	records[modifier] = record

	local function changed()
		refresh(modifier)
	end

	local function ancestryChanged()
		if modifier:IsDescendantOf(Workspace) then
			refresh(modifier)
		else
			unregister(modifier)
		end
	end

	table.insert(record.Connections, modifier:GetPropertyChangedSignal("PassThrough"):Connect(changed))
	table.insert(record.Connections, modifier:GetPropertyChangedSignal("Label"):Connect(changed))
	table.insert(record.Connections, modifier.AncestryChanged:Connect(ancestryChanged))
	track(modifier, record)
end

local function markCharactersDirty()
	charactersDirty = true
	bump()
end

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(markCharactersDirty)
	player.CharacterRemoving:Connect(markCharactersDirty)
	markCharactersDirty()
end

local function getCharacters(): { Instance }
	if charactersDirty then
		table.clear(characters)

		for _, player in Players:GetPlayers() do
			local character = player.Character

			if character then
				table.insert(characters, character)
			end
		end

		charactersDirty = false
	end

	return characters
end

local function start()
	if started then
		return
	end

	started = true

	Workspace.DescendantAdded:Connect(function(instance: Instance)
		if instance:IsA(MODIFIER_CLASS) then
			register(instance)
		end
	end)
	Players.PlayerAdded:Connect(watchPlayer)
	Players.PlayerRemoving:Connect(markCharactersDirty)

	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end

	for _, instance in Workspace:GetDescendants() do
		if instance:IsA(MODIFIER_CLASS) then
			register(instance)
		end
	end
end

local function buildContext(agent: Agent): ProbeContext
	local exclusions: { Instance } = { agent._character }

	for _, character in getCharacters() do
		if character ~= agent._character then
			table.insert(exclusions, character)
		end
	end

	for part in passThroughParts do
		table.insert(exclusions, part)
	end

	local raycast = RaycastParams.new()
	raycast.FilterType = Enum.RaycastFilterType.Exclude
	raycast.FilterDescendantsInstances = exclusions
	raycast.RespectCanCollide = true
	raycast.IgnoreWater = true
	raycast.CollisionGroup = agent._collisionGroup

	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = exclusions
	overlap.RespectCanCollide = true
	overlap.CollisionGroup = agent._collisionGroup

	local forbidden: OverlapParams? = nil

	if next(forbiddenParts) then
		local parts: { Instance } = {}

		for part in forbiddenParts do
			table.insert(parts, part)
		end

		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = parts
		params.RespectCanCollide = false
		forbidden = params
	end

	return {
		Raycast = raycast,
		Overlap = overlap,
		Forbidden = forbidden,
		Revision = revision,
	}
end

function Agent.GetContext(self: Agent): ProbeContext
	local context = self._context

	if not context or context.Revision ~= revision then
		context = buildContext(self)
		self._context = context
	end

	return context
end

function Agent.Destroy(self: Agent)
	self._context = nil
end

function NavigationWorld.CreateAgent(character: Model, collisionGroup: string?): Agent
	start()

	return setmetatable({
		_character = character,
		_collisionGroup = collisionGroup or "Default",
		_context = nil,
	}, Agent) :: any
end

return table.freeze(NavigationWorld)
