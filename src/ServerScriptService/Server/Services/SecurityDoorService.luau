--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)

local Notify = Packet("Notify")

local DOOR_TAG = "JoeSlideDoor"
local LEAF_TAG = "JoeSlideLeaf"
local ALARM_TAG = "JoeDoorAlarm"
local TICK_SECONDS = 0.15
local ALARM_NOISE = "Scripted"
local ARMED_COLOR = Color3.fromRGB(255, 40, 40)
local SAFE_COLOR = Color3.fromRGB(60, 220, 90)
local FLASH_SECONDS = 6
local FLASH_PERIOD = 0.3

type Leaf = {
	part: BasePart,
	closed: CFrame,
	open: CFrame,
	canCollide: boolean,
}

type Door = {
	model: Model,
	id: string,
	center: Vector3,
	leaves: { Leaf },
	lights: { Light },
	lightColors: { [Light]: Color3 },
	isOpen: boolean,
	lastOccupied: number,
	armed: boolean,
	neverArmed: boolean,
}

local SecurityDoorService = {}

local log = Log.new("SecurityDoorService")
local doors: { Door } = {}
local slide = TweenInfo.new(RoundConfig.SecurityDoors.SlideSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function leavesOf(model: Model): { BasePart }
	local parts: { BasePart } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") and descendant:HasTag(LEAF_TAG) then
			table.insert(parts, descendant)
		end
	end
	return parts
end

-- The leaves slide apart along the line through the two farthest leaves; each moves away from the
-- door's centre on its own side.
local function buildDoor(model: Model): Door?
	local parts = leavesOf(model)
	if #parts < 2 then
		log:Warn("security door %s has fewer than two %s parts", model:GetFullName(), LEAF_TAG)
		return nil
	end
	local center = Vector3.zero
	for _, part in parts do
		center += part.Position
	end
	center /= #parts

	local a, b, farthest = parts[1], parts[2], -1
	for i = 1, #parts do
		for j = i + 1, #parts do
			local distance = (parts[i].Position - parts[j].Position).Magnitude
			if distance > farthest then
				a, b, farthest = parts[i], parts[j], distance
			end
		end
	end
	local span = b.Position - a.Position
	local axis = Vector3.new(span.X, 0, span.Z).Unit

	local leaves: { Leaf } = {}
	for _, part in parts do
		local side = if (part.Position - center):Dot(axis) >= 0 then 1 else -1
		table.insert(leaves, {
			part = part,
			closed = part.CFrame,
			open = part.CFrame + axis * side * RoundConfig.SecurityDoors.SlideDistance,
			canCollide = part.CanCollide,
		})
	end

	local id = model:GetAttribute("DoorId")
	return {
		model = model,
		id = if type(id) == "string" then id else model:GetFullName(),
		center = center,
		leaves = leaves,
		lights = {},
		lightColors = {},
		isOpen = false,
		lastOccupied = 0,
		armed = false,
		neverArmed = model:GetAttribute("NeverArmed") == true,
	}
end

local function attachAlarms(byId: { [string]: Door })
	for _, alarm in Maps.Tagged(ALARM_TAG) do
		local door = byId[tostring(alarm:GetAttribute("DoorId"))]
		if not door then
			continue
		end
		for _, descendant in alarm:GetDescendants() do
			if descendant:IsA("Light") then
				table.insert(door.lights, descendant)
				door.lightColors[descendant] = descendant.Color
			end
		end
	end
end

local function paintLights(door: Door, color: Color3?)
	for _, light in door.lights do
		light.Color = color or door.lightColors[light]
	end
end

local function setOpen(door: Door, open: boolean)
	if door.isOpen == open then
		return
	end
	door.isOpen = open
	for _, leaf in door.leaves do
		leaf.part.CanCollide = not open and leaf.canCollide
		TweenService:Create(leaf.part, slide, { CFrame = if open then leaf.open else leaf.closed }):Play()
	end
end

local function flash(door: Door)
	task.spawn(function()
		local lit = true
		local deadline = os.clock() + FLASH_SECONDS
		while os.clock() < deadline do
			paintLights(door, if lit then ARMED_COLOR else Color3.new(0, 0, 0))
			lit = not lit
			task.wait(FLASH_PERIOD)
		end
		paintLights(door, if door.armed then ARMED_COLOR else SAFE_COLOR)
	end)
end

local function occupants(): { { position: Vector3, player: Player? } }
	local list = {}
	local RoundService = Loader.RoundService
	for _, player in RoundService:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if RoundService:IsInRound(player) and root and root:IsA("BasePart") then
			table.insert(list, { position = root.Position, player = player })
		end
	end
	local joe = Loader.JoeService:Position()
	if joe then
		table.insert(list, { position = joe, player = nil })
	end
	return list
end

function SecurityDoorService:_trip(door: Door, player: Player)
	door.armed = false
	flash(door)
	local profile = JoeConfig.Hearing[ALARM_NOISE]
	GameEvents.NoiseEmitted:Fire(player, ALARM_NOISE :: any, door.center, profile.loudness)
	for _, member in Loader.RoundService:GetPlayers() do
		if member.Parent then
			Notify:FireClient(member, { text = "A basement alarm went off!", kind = "error" })
		end
	end
	log:Info("%s tripped the alarm on %s", player.Name, door.id)
end

function SecurityDoorService:_tick()
	if #doors == 0 then
		return
	end
	local settings = RoundConfig.SecurityDoors
	local people = occupants()
	local now = os.clock()
	for _, door in doors do
		local opener: Player? = nil
		local occupied = false
		for _, person in people do
			local offset = person.position - door.center
			if math.abs(offset.Y) <= settings.OpenHeight
				and Vector3.new(offset.X, 0, offset.Z).Magnitude <= settings.OpenRadius
			then
				occupied = true
				opener = opener or person.player
			end
		end
		if occupied then
			door.lastOccupied = now
			if not door.isOpen and opener and door.armed then
				self:_trip(door, opener)
			end
			setOpen(door, true)
		elseif door.isOpen and now - door.lastOccupied >= settings.CloseDelay then
			setOpen(door, false)
		end
	end
end

function SecurityDoorService:_arm()
	local candidates: { Door } = {}
	for _, door in doors do
		door.armed = false
		if not door.neverArmed and #door.lights > 0 then
			table.insert(candidates, door)
		end
	end
	for _ = 1, math.min(RoundConfig.SecurityDoors.ArmedPerRound, #candidates) do
		local door = table.remove(candidates, math.random(#candidates)) :: Door
		door.armed = true
	end
	for _, door in doors do
		paintLights(door, if door.armed then ARMED_COLOR else SAFE_COLOR)
	end
end

function SecurityDoorService:_reset()
	for _, door in doors do
		door.armed = false
		setOpen(door, false)
		paintLights(door, nil)
	end
end

function SecurityDoorService:Init() end

function SecurityDoorService:Start()
	local byId: { [string]: Door } = {}
	for _, model in Maps.Tagged(DOOR_TAG) do
		if model:IsA("Model") then
			local door = buildDoor(model)
			if door then
				table.insert(doors, door)
				byId[door.id] = door
			end
		end
	end
	attachAlarms(byId)
	log:Debug("%d security doors", #doors)

	GameEvents.RoundStarted:Connect(function()
		self:_arm()
	end)
	GameEvents.RoundEnded:Connect(function()
		self:_reset()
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

return SecurityDoorService
