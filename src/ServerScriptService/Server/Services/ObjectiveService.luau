--!strict
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local WorldLabel = require(ReplicatedStorage.Shared.Util.WorldLabel)

local ObjectiveSnapshot = Packet("ObjectiveSnapshot")
local RequestObjectives = Packet("RequestObjectives")
local ObjectiveResult = Packet("ObjectiveResult")
local SubmitCode = Packet("SubmitCode")
local Notify = Packet("Notify")

local NODE_TAG = "JoeObjective"
local PROP_TAG = "JoeObjectiveProp"
local CLUE_TAG = "JoeCodeClue"
local ID_ATTRIBUTE = "ObjectiveId"
local ON_COMPLETE_ATTRIBUTE = "OnComplete"
local PROMPT_NAME = "ObjectivePrompt"
local REACH_SLACK = 4
-- The client finishes the hold a frame or two before the server hears about it.
local HOLD_SLACK = 0.35
local MAX_CODE_LENGTH = 8

export type ObjectiveStatus = "Locked" | "Available" | "Done"

type Hold = {
	prompt: ProximityPrompt,
	startedAt: number,
}

type Code = {
	answer: string,
	sums: { { number } },
}

type SavedLook = {
	transparency: number,
	canCollide: boolean,
}

local ObjectiveService = {}

local log = Log.new("ObjectiveService")
local janitor = Janitor.new()
local byId: { [string]: RoundConfig.Objective } = {}
local done: { [string]: boolean } = {}
local prompts: { [ProximityPrompt]: string } = {}
local nodeParts: { [string]: BasePart } = {}
local holds: { [Player]: Hold } = {}
local codes: { [string]: Code } = {}
local retryAt: { [Player]: number } = {}
local savedLooks: { [BasePart]: SavedLook } = {}
local active = false
local keysRequired = 0
local keysFound = 0

for _, objective in RoundConfig.Objectives do
	byId[objective.id] = objective
	if objective.key then
		keysRequired += 1
	end
end

local function statusOf(objective: RoundConfig.Objective): ObjectiveStatus
	if done[objective.id] then
		return "Done"
	end
	for _, prerequisite in objective.requires do
		if not done[prerequisite] then
			return "Locked"
		end
	end
	return "Available"
end

local function snapshot(): { [string]: any }
	local list = {}
	for _, objective in RoundConfig.Objectives do
		table.insert(list, {
			id = objective.id,
			name = objective.name,
			kind = objective.kind,
			key = objective.key == true,
			state = statusOf(objective),
			requiresItem = objective.requiresItem,
		})
	end
	return {
		active = active,
		objectives = list,
		keysFound = keysFound,
		keysRequired = keysRequired,
		exitsOpen = ObjectiveService:ExitsOpen(),
	}
end

local function broadcast()
	ObjectiveSnapshot:Fire(snapshot())
end

local function notifyTeam(text: string, kind: string)
	for _, member in Loader.RoundService:GetPlayers() do
		if member.Parent then
			Notify:FireClient(member, { text = text, kind = kind })
		end
	end
end

local function refreshPrompts()
	for prompt, id in prompts do
		prompt.Enabled = statusOf(byId[id]) == "Available"
	end
end

local function firstPart(instance: Instance): BasePart?
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		return instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
	end
	return instance:FindFirstChildWhichIsA("BasePart", true)
end

local function inReach(player: Player, part: BasePart): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	return (root.Position - part.Position).Magnitude <= GameConfig.Interaction.Reach + REACH_SLACK
end

local function reject(player: Player, id: string, reason: string, text: string?)
	ObjectiveResult:FireClient(player, { objectiveId = id, ok = false, reason = reason })
	if text then
		Notify:FireClient(player, { text = text, kind = "error" })
	end
end

-- Props are the world half of an objective: a key that vanishes when taken, lasers that go dark.
-- Their authored look is saved the first time they change and put back when the round ends.
local function setShown(instance: Instance, shown: boolean)
	local parts: { BasePart } = {}
	if instance:IsA("BasePart") then
		table.insert(parts, instance)
	end
	for _, descendant in instance:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
		elseif descendant:IsA("Highlight") or descendant:IsA("Light") or descendant:IsA("ParticleEmitter") then
			(descendant :: any).Enabled = shown
		end
	end
	for _, part in parts do
		local saved = savedLooks[part]
		if not saved then
			saved = { transparency = part.Transparency, canCollide = part.CanCollide }
			savedLooks[part] = saved
		end
		part.Transparency = if shown then saved.transparency else 1
		part.CanCollide = if shown then saved.canCollide else false
	end
end

local function applyProps(objectiveId: string, completed: boolean)
	for _, prop in Maps.Tagged(PROP_TAG) do
		if prop:GetAttribute(ID_ATTRIBUTE) ~= objectiveId then
			continue
		end
		local showOnComplete = prop:GetAttribute(ON_COMPLETE_ATTRIBUTE) == "Show"
		setShown(prop, completed == showOnComplete)
	end
end

local function restoreProps()
	for part, saved in savedLooks do
		if part.Parent then
			part.Transparency = saved.transparency
			part.CanCollide = saved.canCollide
		end
	end
	table.clear(savedLooks)
	for _, prop in Maps.Tagged(PROP_TAG) do
		for _, descendant in prop:GetDescendants() do
			if descendant:IsA("Highlight") or descendant:IsA("Light") or descendant:IsA("ParticleEmitter") then
				(descendant :: any).Enabled = true
			end
		end
	end
end

local function newCode(): Code
	local max = RoundConfig.Puzzles.CodeAddendMax
	local sums = {}
	local answer = ""
	for _ = 1, 2 do
		local a, b = math.random(1, max), math.random(1, max)
		table.insert(sums, { a, b })
		answer ..= tostring(a + b)
	end
	return { answer = answer, sums = sums }
end

local function drawClue(part: BasePart, code: Code)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "CodeClue"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local lines = {}
	for _, sum in code.sums do
		table.insert(lines, `{sum[1]} + {sum[2]} = ?`)
	end
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = WorldLabel.Font
	label.TextScaled = true
	label.TextColor3 = WorldLabel.Face
	label.Text = table.concat(lines, "\n")
	label.Parent = gui
	gui.Parent = part
	janitor:Add(gui, "Destroy")
end

function ObjectiveService:ExitsOpen(): boolean
	return active and keysRequired > 0 and keysFound >= keysRequired
end

function ObjectiveService:IsComplete(objectiveId: string): boolean
	return done[objectiveId] == true
end

function ObjectiveService:KeysFound(): number
	return keysFound
end

function ObjectiveService:_complete(player: Player, objective: RoundConfig.Objective, position: Vector3)
	done[objective.id] = true
	if objective.key then
		keysFound += 1
	end

	local profile = JoeConfig.Hearing[objective.noise]
	if profile then
		GameEvents.NoiseEmitted:Fire(player, objective.noise :: any, position, profile.loudness)
	end
	applyProps(objective.id, true)
	if objective.unlocksDoor then
		Loader.DoorService:ReleaseById(objective.unlocksDoor)
	end

	GameEvents.ObjectiveCompleted:Fire(player, objective.id, keysFound)
	ObjectiveResult:FireClient(player, { objectiveId = objective.id, ok = true })
	log:Info("%s completed '%s' (keys %d/%d)", player.Name, objective.id, keysFound, keysRequired)

	refreshPrompts()
	broadcast()

	if objective.key and self:ExitsOpen() then
		Loader.DoorService:ReleaseExitDoors()
		notifyTeam(`All {keysRequired} keys! The balcony EXIT is open. Get out!`, "success")
	elseif objective.key then
		notifyTeam(`{player.DisplayName} found a key ({keysFound}/{keysRequired})`, "success")
	else
		notifyTeam(`{player.DisplayName}: {objective.name}`, "success")
	end
end

function ObjectiveService:_onHoldBegan(player: Player, prompt: ProximityPrompt)
	local id = prompts[prompt]
	if not id then
		return
	end
	holds[player] = { prompt = prompt, startedAt = os.clock() }

	local item = byId[id].requiresItem
	if item and not Loader.InventoryService:FindItem(player, item) then
		reject(player, id, "MissingItem", `You need a {item}`)
	end
end

function ObjectiveService:_onTriggered(player: Player, prompt: ProximityPrompt)
	local id = prompts[prompt]
	if not id or not active then
		return
	end
	local objective = byId[id]
	-- A code prompt only opens the keypad on the client; the answer arrives as SubmitCode.
	if objective.kind == "Code" then
		return
	end
	local hold = holds[player]
	holds[player] = nil

	if not Loader.RoundService:IsInRound(player) then
		return
	end
	if statusOf(objective) ~= "Available" then
		reject(player, id, "Locked")
		return
	end
	if not hold or hold.prompt ~= prompt or os.clock() - hold.startedAt < objective.holdSeconds - HOLD_SLACK then
		log:Debug("%s finished '%s' without a full hold", player.Name, id)
		return
	end

	local part = prompt.Parent
	if not part or not part:IsA("BasePart") or not inReach(player, part) then
		reject(player, id, "OutOfReach")
		return
	end

	local item = objective.requiresItem
	if item and not Loader.InventoryService:ConsumeCharge(player, item) then
		reject(player, id, "MissingItem", `You need a {item}`)
		return
	end

	self:_complete(player, objective, part.Position)
end

function ObjectiveService:_onCode(player: Player, objectiveId: string, attempt: string)
	local objective = byId[objectiveId]
	local code = codes[objectiveId]
	local part = nodeParts[objectiveId]
	if not active or not objective or objective.kind ~= "Code" or not code or not part then
		return
	end
	if not Loader.RoundService:IsInRound(player) or statusOf(objective) ~= "Available" then
		return
	end
	if not inReach(player, part) then
		reject(player, objectiveId, "OutOfReach")
		return
	end
	local now = os.clock()
	if now < (retryAt[player] or 0) then
		reject(player, objectiveId, "Cooldown")
		return
	end

	if attempt ~= code.answer then
		retryAt[player] = now + RoundConfig.Puzzles.CodeRetrySeconds
		local profile = JoeConfig.Hearing.Door
		GameEvents.NoiseEmitted:Fire(player, "Door", part.Position, profile.loudness)
		reject(player, objectiveId, "WrongCode", "Wrong code.")
		return
	end
	self:_complete(player, objective, part.Position)
end

function ObjectiveService:_setup()
	self:_teardown()
	active = true

	for _, objective in RoundConfig.Objectives do
		if objective.kind == "Code" then
			codes[objective.id] = newCode()
		end
	end

	for _, instance in Maps.Tagged(NODE_TAG) do
		local id = instance:GetAttribute(ID_ATTRIBUTE)
		if type(id) ~= "string" or not byId[id] then
			log:Warn("node '%s' at %s has no Objectives config row", tostring(id), instance:GetFullName())
			continue
		end
		if nodeParts[id] then
			log:Warn("duplicate ObjectiveNode for '%s' at %s", id, instance:GetFullName())
			continue
		end
		local part = firstPart(instance)
		if not part then
			log:Warn("ObjectiveNode %s has no BasePart to hold a prompt", instance:GetFullName())
			continue
		end
		nodeParts[id] = part

		local objective = byId[id]
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = PROMPT_NAME
		prompt.ActionText = if objective.kind == "Code" then "Enter code" else objective.name
		prompt.ObjectText = if objective.requiresItem then `Needs {objective.requiresItem}` else objective.name
		prompt.HoldDuration = objective.holdSeconds
		prompt.MaxActivationDistance = GameConfig.Interaction.Reach
		prompt.RequiresLineOfSight = false
		prompt:SetAttribute(ID_ATTRIBUTE, id)
		prompt:SetAttribute("ObjectiveKind", objective.kind)
		prompt.Parent = part
		janitor:Add(prompt, "Destroy")
		prompts[prompt] = id
	end

	for _, clue in Maps.Tagged(CLUE_TAG) do
		local id = clue:GetAttribute(ID_ATTRIBUTE)
		local code = if type(id) == "string" then codes[id] else nil
		local part = firstPart(clue)
		if code and part then
			drawClue(part, code)
		else
			log:Warn("code clue %s names no Code objective", clue:GetFullName())
		end
	end

	for _, objective in RoundConfig.Objectives do
		applyProps(objective.id, false)
		if not nodeParts[objective.id] then
			log:Warn("objective '%s' has no ObjectiveNode in the house", objective.id)
		end
	end

	refreshPrompts()
	broadcast()
end

function ObjectiveService:_teardown()
	janitor:Cleanup()
	restoreProps()
	table.clear(prompts)
	table.clear(nodeParts)
	table.clear(holds)
	table.clear(codes)
	table.clear(retryAt)
	table.clear(done)
	active = false
	keysFound = 0
end

function ObjectiveService:Init() end

function ObjectiveService:Start()
	PacketGuard.connect(RequestObjectives, "RequestObjectives", 1, function(player)
		ObjectiveSnapshot:FireClient(player, snapshot())
	end)

	-- An action endpoint: it validates reach, state and a per-player retry timer itself.
	SubmitCode.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.objectiveId) ~= "string" or type(data.code) ~= "string" then
			return
		end
		if #data.code > MAX_CODE_LENGTH or string.find(data.code, "%D") then
			return
		end
		self:_onCode(player, data.objectiveId, data.code)
	end)

	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt, player: Player)
		if prompt.Name == PROMPT_NAME then
			self:_onHoldBegan(player, prompt)
		end
	end)

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		if prompt.Name == PROMPT_NAME then
			self:_onTriggered(player, prompt)
		end
	end)

	GameEvents.RoundStarted:Connect(function()
		self:_setup()
	end)

	GameEvents.RoundEnded:Connect(function()
		self:_teardown()
		broadcast()
	end)

	Players.PlayerRemoving:Connect(function(player)
		holds[player] = nil
		retryAt[player] = nil
	end)
end

return ObjectiveService
