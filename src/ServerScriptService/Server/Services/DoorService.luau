--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local General = require(ServerStorage.Modules.General)

local DoorState = Packet("DoorState")
local Notify = Packet("Notify")

local DOOR_TAG = "JoeDoor"
local ID_ATTRIBUTE = "DoorId"
local LOCKED_ATTRIBUTE = "Locked"
local KEY_ATTRIBUTE = "KeyItem"
local UNIVERSAL_KEY = "MasterKey"
-- KeyItem of the EXIT door: no item opens it, only finding every house key.
local HOUSE_KEYS = "HouseKeys"
-- Forcing a door is loud; picking one is not.
local UNLOCK_NOISE: { [string]: string } = {
	Crowbar = "Break",
}
local DEFAULT_UNLOCK_NOISE = "Door"

local DoorService = {}

local log = Log.new("DoorService")
local lockedAtStart: { [Model]: boolean } = {}

local function doorPosition(door: Model): Vector3
	return door:GetPivot().Position
end

function DoorService:FindDoor(doorId: string): Model?
	for _, instance in Maps.Tagged(DOOR_TAG) do
		if instance:IsA("Model") and instance:GetAttribute(ID_ATTRIBUTE) == doorId then
			return instance
		end
	end
	return nil
end

function DoorService:IsLocked(door: Instance): boolean
	return door:GetAttribute(LOCKED_ATTRIBUTE) == true
end

function DoorService:LockedHint(door: Instance): string
	local key = door:GetAttribute(KEY_ATTRIBUTE)
	if key == HOUSE_KEYS then
		return "The EXIT is locked. Find all the house keys."
	end
	if type(key) == "string" and key ~= "" then
		return `It's locked. It needs a {key}.`
	end
	return "It's locked. A Lockpick or Crowbar would open it."
end

function DoorService:Unlock(player: Player, door: Model, itemId: string): (boolean, string?)
	if not self:IsLocked(door) then
		return false, "NotLocked"
	end
	local key = door:GetAttribute(KEY_ATTRIBUTE)
	local wrongKey = type(key) == "string" and key ~= "" and key ~= itemId and itemId ~= UNIVERSAL_KEY
	if key == HOUSE_KEYS or wrongKey then
		Notify:FireClient(player, { text = self:LockedHint(door), kind = "error" })
		return false, "WrongKey"
	end

	door:SetAttribute(LOCKED_ATTRIBUTE, false)
	local doorId = tostring(door:GetAttribute(ID_ATTRIBUTE) or door.Name)
	local noise = UNLOCK_NOISE[itemId] or DEFAULT_UNLOCK_NOISE
	local profile = JoeConfig.Hearing[noise]
	GameEvents.NoiseEmitted:Fire(player, noise :: any, doorPosition(door), if profile then profile.loudness else 0.2)
	GameEvents.DoorOpened:Fire(player, doorId)
	DoorState:Fire({ uid = doorId, open = false, locked = false })
	Notify:FireClient(player, { text = "Unlocked.", kind = "success" })
	log:Info("%s unlocked '%s' with %s", player.Name, doorId, itemId)
	return true, nil
end

-- Unlocks without an item, for doors a puzzle opens.
function DoorService:Release(door: Model)
	if not self:IsLocked(door) then
		return
	end
	door:SetAttribute(LOCKED_ATTRIBUTE, false)
	local doorId = tostring(door:GetAttribute(ID_ATTRIBUTE) or door.Name)
	DoorState:Fire({ uid = doorId, open = false, locked = false })
	log:Info("'%s' released", doorId)
end

function DoorService:ReleaseById(doorId: string): boolean
	local door = self:FindDoor(doorId)
	if not door then
		log:Warn("no door '%s' to release", doorId)
		return false
	end
	self:Release(door)
	return true
end

function DoorService:ReleaseExitDoors(): number
	local count = 0
	for door in lockedAtStart do
		if door.Parent and door:GetAttribute(KEY_ATTRIBUTE) == HOUSE_KEYS then
			self:Release(door)
			count += 1
		end
	end
	return count
end

function DoorService:_resetDoors()
	for door, locked in lockedAtStart do
		if not door.Parent then
			lockedAtStart[door] = nil
			continue
		end
		door:SetAttribute(LOCKED_ATTRIBUTE, locked)
		if locked then
			General.DoorClose(door :: any)
		end
	end
end

function DoorService:Init() end

function DoorService:Start()
	for _, instance in Maps.Tagged(DOOR_TAG) do
		if instance:IsA("Model") then
			lockedAtStart[instance] = instance:GetAttribute(LOCKED_ATTRIBUTE) == true
		end
	end

	GameEvents.RoundStarted:Connect(function()
		self:_resetDoors()
	end)
	GameEvents.RoundEnded:Connect(function()
		self:_resetDoors()
	end)
end

return DoorService
