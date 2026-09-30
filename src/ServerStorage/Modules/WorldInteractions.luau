--!strict
--!optimize 2
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.SharedModules.InteractionConfig)
local ThrowPhysics = require(ReplicatedStorage.SharedModules.ThrowPhysics)
local InteractionGeometry = require(ReplicatedStorage.SharedModules.InteractionGeometry)
local Awareness = require(script.Parent.JoeAI.Awareness)
local CarryRecord = require(script.Parent.CarryRecord)

type CarryRecord = CarryRecord.CarryRecord

local records: { [Model]: CarryRecord } = {}
local held: { [Player]: CarryRecord } = {}
local lastRequest: { [Player]: number } = {}
local characterConnections: { [Player]: RBXScriptConnection } = {}
local mainRemote: RemoteEvent
local storage: Folder
local started = false

local WorldInteractions = {}

local function feedback(player: Player, message: string)
	mainRemote:FireClient(player, "world/feedback", message)
end

local function getCharacter(player: Player): (Model?, Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local head = character and character:FindFirstChild("Head")
	if
		player.Parent ~= Players
		or not character
		or not character:IsDescendantOf(Workspace)
		or not humanoid
		or humanoid.Health <= 0
		or not head
		or not head:IsA("BasePart")
		or not (head.Position.Magnitude < math.huge)
		or (humanoid.RootPart ~= nil and humanoid.RootPart.Anchored)
	then
		return nil, nil, nil
	end
	return character, humanoid, head
end

local function consumeRequest(player: Player): boolean
	local now = os.clock()
	if now - (lastRequest[player] or -math.huge) < Config.RequestInterval then
		return false
	end
	lastRequest[player] = now
	return true
end

local function canReach(player: Player, target: BasePart, container: Instance): boolean
	local character, _, head = getCharacter(player)
	if not character or not head or not target:IsDescendantOf(Workspace) then
		return false
	end
	local offset = target.Position - head.Position
	if offset.Magnitude > Config.InteractionRange then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true
	local hit = Workspace:Raycast(head.Position, offset, params)
	return not hit or hit.Instance == container or hit.Instance:IsDescendantOf(container)
end

local function stopImpacts(record: CarryRecord)
	for _, connection in record.impacts do
		connection:Disconnect()
	end
	table.clear(record.impacts)
end

local function removeTool(record: CarryRecord)
	local owner, tool = record.owner, record.tool
	record.owner, record.tool = nil, nil
	if owner then
		held[owner] = nil
	end
	if record.toolConnection then
		record.toolConnection:Disconnect()
		record.toolConnection = nil
	end
	if tool then
		tool:Destroy()
	end
end

local function returnHome(record: CarryRecord)
	record.revision += 1
	stopImpacts(record)
	removeTool(record)
	record.returnAt = nil
	record.availableAt = 0
	for _, state in record.parts do
		state.part.Anchored = true
		state.part.AssemblyLinearVelocity = Vector3.zero
		state.part.AssemblyAngularVelocity = Vector3.zero
		state.part.CanCollide = state.collide
		state.part.CanTouch = state.touch
		state.part.CanQuery = state.query
		state.part.Massless = state.massless
		state.part.CollisionGroup = state.group
	end
	record.model:PivotTo(record.homePivot)
	record.model.Parent = CarryRecord.WorldParent(record)
	for _, state in record.parts do
		state.part.Anchored = state.anchored
	end
	record.prompt.Enabled = true
end

local function pickUp(player: Player, record: CarryRecord)
	if
		not consumeRequest(player)
		or record.owner
		or os.clock() < record.availableAt
		or not canReach(player, record.root, record.model)
	then
		return
	end
	if held[player] then
		feedback(player, "Drop your carried object first.")
		return
	end
	local _, humanoid = getCharacter(player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not humanoid or not backpack then
		return
	end
	-- No yielding between validation and reservation: two players cannot claim one object.
	record.owner = player
	held[player] = record
	record.revision += 1
	record.returnAt = nil
	stopImpacts(record)
	record.prompt.Enabled = false
	local ok, result = pcall(CarryRecord.MakeTool, record)
	if not ok then
		returnHome(record)
		warn("[WorldInteractions] Cannot carry " .. record.model.Name .. ": " .. tostring(result))
		return
	end
	local tool = result :: Tool
	record.tool = tool
	record.model.Parent = storage
	record.toolConnection = tool.Destroying:Connect(function()
		if record.tool == tool then
			record.tool = nil
			returnHome(record)
		end
	end)
	tool.Parent = backpack
	humanoid:EquipTool(tool)
end

local function trackImpact(record: CarryRecord, player: Player, character: Model)
	local revision = record.revision
	local previousSpeed = record.root.AssemblyLinearVelocity.Magnitude
	table.insert(
		record.impacts,
		RunService.PreSimulation:Connect(function()
			previousSpeed = record.root.AssemblyLinearVelocity.Magnitude
		end)
	)
	for _, state in record.parts do
		table.insert(
			record.impacts,
			state.part.Touched:Connect(function(hit)
				if
					record.revision ~= revision
					or not hit.CanCollide
					or hit:IsDescendantOf(character)
					or hit:IsDescendantOf(record.model)
				then
					return
				end
				if previousSpeed >= Config.ImpactMinimumSpeed and player.Parent == Players then
					Awareness.ReportNoise(player, state.part.Position, record.noise)
				end
				stopImpacts(record)
			end)
		)
	end
	task.delay(5, function()
		if record.revision == revision then
			stopImpacts(record)
		end
	end)
end

local function bindPlayer(player: Player)
	if characterConnections[player] then
		return
	end
	characterConnections[player] = player.CharacterRemoving:Connect(function()
		local record = held[player]
		if record then
			returnHome(record)
		end
	end)
end

local function registerObject(instance: Instance)
	if not instance:IsA("Model") or not instance:IsDescendantOf(Workspace) or records[instance] then
		return
	end
	local record = CarryRecord.FromModel(instance)
	if not record then
		return
	end
	records[instance] = record
	record.prompt.Triggered:Connect(function(player)
		pickUp(player, record)
	end)
end

function WorldInteractions.OwnsTool(player: Player, tool: any): boolean
	local record = held[player]
	return record ~= nil and record.tool == tool
end

function WorldInteractions.Release(
	player: Player,
	tool: any,
	aimDirection: any,
	distance: any,
	drop: boolean
): boolean
	local record = held[player]
	if not record or record.tool ~= tool or not consumeRequest(player) then
		return false
	end
	local character, _, head = getCharacter(player)
	if not character or not head or tool.Parent ~= character then
		return false
	end
	if
		typeof(aimDirection) ~= "Vector3"
		or not (aimDirection.Magnitude >= 0.001 and aimDirection.Magnitude <= 1.1)
		or type(distance) ~= "number"
		or not (distance >= 0 and distance < math.huge)
	then
		return false
	end
	local direction = aimDirection.Unit
	local releaseFrame = InteractionGeometry.ReleaseFrame(
		head.Position,
		direction,
		record.size,
		record.rotation,
		{ character, record.model }
	)
	if not releaseFrame then
		feedback(player, "There is not enough space to release this object.")
		return false
	end
	local flat = Vector3.new(direction.X, 0, direction.Z)
	flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
	local velocity = if drop
		then flat * 3
		else ThrowPhysics.ComputeVelocity(
			direction,
			math.min(distance, ThrowPhysics.GetMaxDistance(record.weight)),
			flat,
			record.weight
		)
	record.revision += 1
	record.model:PivotTo(releaseFrame * record.boundsToPivot)
	for _, state in record.parts do
		state.part.Anchored = false
		state.part.CanCollide = true
		state.part.CanTouch = true
		state.part.CanQuery = true
		state.part.Massless = false
		state.part.CollisionGroup = "Default"
	end
	record.model.Parent = CarryRecord.WorldParent(record)
	-- Ignore the thrower's body briefly, without allowing the object through walls.
	for _, bodyPart in character:GetChildren() do
		if bodyPart:IsA("BasePart") then
			for _, state in record.parts do
				local constraint = Instance.new("NoCollisionConstraint")
				constraint.Part0, constraint.Part1 = bodyPart, state.part
				constraint.Parent = state.part
				Debris:AddItem(constraint, 0.5)
			end
		end
	end
	local canOwn, reason = record.root:CanSetNetworkOwnership()
	if not canOwn then
		returnHome(record)
		warn("[WorldInteractions] Cannot release " .. record.model.Name .. ": " .. tostring(reason))
		return false
	end
	record.root:SetNetworkOwner(nil)
	record.root.AssemblyLinearVelocity = velocity
	record.root.AssemblyAngularVelocity = Vector3.zero
	removeTool(record)
	record.availableAt = os.clock() + Config.PickupDelay
	record.returnAt = os.clock() + Config.ReturnAfterSeconds
	trackImpact(record, player, character)
	return true
end

function WorldInteractions.Start(remote: RemoteEvent)
	if started then
		return
	end
	started = true
	mainRemote = remote
	storage = Instance.new("Folder")
	storage.Name = "WorldCarryStorage"
	storage.Parent = ServerStorage
	for _, object in CollectionService:GetTagged(Config.CarryTag) do
		registerObject(object)
	end
	CollectionService:GetInstanceAddedSignal(Config.CarryTag):Connect(registerObject)
	Players.PlayerAdded:Connect(bindPlayer)
	Players.PlayerRemoving:Connect(function(player)
		local record = held[player]
		if record then
			returnHome(record)
		end
		if characterConnections[player] then
			characterConnections[player]:Disconnect()
		end
		characterConnections[player], lastRequest[player] = nil, nil
	end)
	for _, player in Players:GetPlayers() do
		bindPlayer(player)
	end
	local elapsed = 0
	RunService.Heartbeat:Connect(function(deltaTime)
		elapsed += deltaTime
		if elapsed < 0.25 then
			return
		end
		elapsed = 0
		local now = os.clock()
		for _, record in records do
			if not record.owner and record.returnAt then
				if
					now >= record.returnAt
					or record.root.Position.Y < Workspace.FallenPartsDestroyHeight + 80
				then
					returnHome(record)
				elseif now >= record.availableAt then
					record.prompt.Enabled = true
				end
			end
		end
	end)
end

return WorldInteractions
