--!strict
--!optimize 2

-- // Roblox Services

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- // Types

export type JoeEventState = {
	id: number,
	eventType: string,
	phase: string,
	startedAt: number,
	duration: number?,
	data: any?,
}

-- // Constants

local SNAPSHOT_INTERVAL = 1 / 20

-- // Variables

local mainRemote = ReplicatedStorage.main :: RemoteEvent
local readyPlayers: { [Player]: boolean } = {}
local readyAt: { [Player]: number } = {}
local joeModel: Model? = nil
local rootPart: BasePart? = nil
local accumulator = 0
local snapshotSequence = 0
local cueSequence = 0
local eventSequence = 0
local state = "idle"
local emotion = "normal"
local activeEvent: JoeEventState? = nil

-- // Local Methods

local function fireReady(action: string, ...: any)
	for player in readyPlayers do
		if player.Parent == Players then
			mainRemote:FireClient(player, action, ...)
		else
			readyPlayers[player] = nil
		end
	end
end

local function sendBootstrap(player: Player)
	local currentRoot = rootPart
	local currentModel = joeModel
	if not currentRoot or not currentRoot.Parent or not currentModel or not currentModel.Parent then
		return
	end

	mainRemote:FireClient(player, "joe/bootstrap", {
		serverTime = Workspace:GetServerTimeNow(),
		sequence = snapshotSequence,
		cframe = currentRoot.CFrame,
		velocity = currentRoot.AssemblyLinearVelocity,
		state = state,
		emotion = emotion,
		event = activeEvent,
	})
end

-- // Main

local Replication = {}

Players.PlayerRemoving:Connect(function(player)
	readyPlayers[player] = nil
	readyAt[player] = nil
end)

-- // Public Methods

function Replication.Bind(model: Model, root: BasePart)
	if joeModel ~= model then
		Replication.SetEvent(nil, nil)
		emotion = "normal"
		accumulator = 0
	end
	joeModel = model
	rootPart = root
	state = model:GetAttribute("AIState") or "idle"
	for player in readyPlayers do
		sendBootstrap(player)
	end
end

function Replication.Unbind(model: Model)
	if joeModel ~= model then
		return
	end
	Replication.SetEvent(nil, nil)
	joeModel = nil
	rootPart = nil
	accumulator = 0
end

function Replication.MarkReady(player: Player)
	if player.Parent ~= Players then
		return
	end
	local now = os.clock()
	if readyAt[player] and now - readyAt[player] < 0.75 then
		return
	end
	readyAt[player] = now
	readyPlayers[player] = true
	sendBootstrap(player)
end

function Replication.Tick(deltaTime: number)
	local currentRoot = rootPart
	if not currentRoot or not currentRoot.Parent or not joeModel or not joeModel.Parent then
		return
	end

	accumulator += deltaTime
	if accumulator < SNAPSHOT_INTERVAL then
		return
	end
	accumulator %= SNAPSHOT_INTERVAL
	snapshotSequence += 1

	fireReady("joe/snapshot", {
		serverTime = Workspace:GetServerTimeNow(),
		sequence = snapshotSequence,
		cframe = currentRoot.CFrame,
		velocity = currentRoot.AssemblyLinearVelocity,
	})
end

function Replication.SetState(nextState: string)
	if state == nextState then
		return
	end
	state = nextState
	fireReady("joe/state", {
		serverTime = Workspace:GetServerTimeNow(),
		state = state,
		emotion = emotion,
	})
end

function Replication.SetEmotion(nextEmotion: string)
	if emotion == nextEmotion then
		return
	end
	emotion = nextEmotion
	fireReady("joe/state", {
		serverTime = Workspace:GetServerTimeNow(),
		state = state,
		emotion = emotion,
	})
end

function Replication.Cue(name: string, playbackSpeed: number?, looped: boolean?)
	cueSequence += 1
	fireReady("joe/cue", {
		id = cueSequence,
		serverTime = Workspace:GetServerTimeNow(),
		name = name,
		playbackSpeed = playbackSpeed,
		looped = looped,
	})
end

function Replication.SetEvent(eventType: string?, phase: string?, duration: number?, data: any?)
	if not eventType or not phase then
		if activeEvent then
			eventSequence += 1
			activeEvent = nil
			fireReady("joe/event", {
				id = eventSequence,
				eventType = "NONE",
				phase = "ended",
				startedAt = Workspace:GetServerTimeNow(),
			})
		end
		return
	end

	if not activeEvent or activeEvent.eventType ~= eventType then
		eventSequence += 1
	end
	activeEvent = {
		id = eventSequence,
		eventType = eventType,
		phase = phase,
		startedAt = Workspace:GetServerTimeNow(),
		duration = duration,
		data = data,
	}
	fireReady("joe/event", activeEvent)
end

return Replication
