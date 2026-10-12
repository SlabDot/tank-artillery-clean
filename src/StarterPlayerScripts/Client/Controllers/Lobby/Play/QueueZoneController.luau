--!strict
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local WorldLabel = require(ReplicatedStorage.Shared.Util.Ui.WorldLabel)

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")

local ZONE_TAG = "TankZone"
local QUEUE_ZONE_KIND = "Queue"
local SIGN_SIZE = UDim2.fromOffset(260, 90)
local SIGN_MAX_DISTANCE = 150
local REPAINT_SECONDS = 0.25

local QueueZoneController = {}

type Sign = { gui: BillboardGui, title: TextLabel, status: TextLabel }

local signs: { [BasePart]: Sign } = {}
local state = {
	inQueue = false,
	open = true,
	size = 0,
	max = 4,
	needed = 2,
	deadline = nil :: number?,
}

local function statusText(): (string, string)
	if not state.open then
		return "ROUND IN PROGRESS", "Queue opens after the round"
	end
	local count = string.format("%d/%d players", state.size, state.max)
	if not state.inQueue then
		return "QUEUE", "Step inside to join · " .. count
	end
	local deadline = state.deadline
	if deadline then
		local left = math.max(0, math.ceil(deadline - os.clock()))
		return string.format("STARTING IN %ds", left), count
	end
	return "WAITING FOR PLAYERS", string.format("%s · need %d", count, state.needed)
end

local function paint()
	local title, status = statusText()
	for _, sign in signs do
		WorldLabel.SetText(sign.title, title)
		WorldLabel.SetText(sign.status, status)
		sign.title.TextColor3 = if state.inQueue then WorldLabel.Good else WorldLabel.Accent
	end
end

local function isQueueZone(instance: Instance): boolean
	return instance:IsA("BasePart") and instance:GetAttribute("ZoneKind") == QUEUE_ZONE_KIND
end

local function addZone(instance: Instance)
	if not isQueueZone(instance) or signs[instance :: BasePart] then
		return
	end
	local zone = instance :: BasePart
	local board = WorldLabel.Billboard({
		name = "QueueSign",
		adornee = zone,
		size = SIGN_SIZE,
		offset = Vector3.new(0, zone.Size.Y / 2 + 2, 0),
		maxDistance = SIGN_MAX_DISTANCE,
		alwaysOnTop = false,
		lines = { { text = "QUEUE", weight = 0.55 }, { text = "", weight = 0.45 } },
	})
	board.gui.Parent = zone
	signs[zone] = { gui = board.gui, title = board.lines[1], status = board.lines[2] }
	paint()
end

local function removeZone(instance: Instance)
	local sign = signs[instance :: BasePart]
	if not sign then
		return
	end
	sign.gui:Destroy()
	signs[instance :: BasePart] = nil
end

function QueueZoneController:Init() end

function QueueZoneController:Start()
	QueueState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		state.inQueue = data.inQueue == true
		state.open = data.open ~= false
		state.size = if type(data.size) == "number" then data.size else 0
		state.max = if type(data.max) == "number" then data.max else state.max
		state.needed = if type(data.needed) == "number" then data.needed else state.needed
		state.deadline = if type(data.startsIn) == "number" then os.clock() + data.startsIn else nil
		paint()
	end)

	for _, instance in CollectionService:GetTagged(ZONE_TAG) do
		addZone(instance)
	end
	CollectionService:GetInstanceAddedSignal(ZONE_TAG):Connect(addZone)
	CollectionService:GetInstanceRemovedSignal(ZONE_TAG):Connect(removeZone)

	local nextPaint = 0
	RunService.Heartbeat:Connect(function()
		if state.deadline == nil then
			return
		end
		local now = os.clock()
		if now < nextPaint then
			return
		end
		nextPaint = now + REPAINT_SECONDS
		paint()
	end)

	RequestQueue:Fire({})
end

return QueueZoneController
