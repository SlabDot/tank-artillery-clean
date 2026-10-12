--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Signal = require(ReplicatedStorage.Packages.Signal)
local PullRetry = require(ReplicatedStorage.Shared.Util.Core.PullRetry)
local ServerRole = require(ReplicatedStorage.Shared.Util.Match.ServerRole)

local SeenState = Packet("SeenState")
local MarkSeen = Packet("MarkSeen")
local RequestSeen = Packet("RequestSeen")

local KINDS = { "Weapon", "Skin", "Explosion" }

-- What the player owns but has not looked at yet (SeenService): NEW badges on its tab and card until it is opened.
local SeenController = {}

SeenController.Changed = Signal.new()

local new: { [string]: { [string]: boolean } } = {}
local received = false

-- `kind` is "Weapon", "Skin" or "Explosion".
function SeenController:IsNew(kind: string, id: string): boolean
	local ids = new[kind]
	return ids ~= nil and ids[id] == true
end

function SeenController:Count(kind: string): number
	local count = 0
	local ids = new[kind]
	if ids then
		for _ in ids do
			count += 1
		end
	end
	return count
end

-- Its card was opened: the badge goes at once, and the server saves it.
function SeenController:Mark(kind: string, id: string)
	local ids = new[kind]
	if not ids or not ids[id] then
		return
	end
	ids[id] = nil
	MarkSeen:Fire({ kind = kind, id = id })
	SeenController.Changed:Fire()
end

function SeenController:Init() end

function SeenController:Start()
	if ServerRole.IsMatchServer() then
		return
	end
	SeenState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.new) ~= "table" then
			return
		end
		received = true
		for _, kind in KINDS do
			local ids: { [string]: boolean } = {}
			local list = data.new[kind]
			for _, id in (if type(list) == "table" then list else {}) do
				if type(id) == "string" then
					ids[id] = true
				end
			end
			new[kind] = ids
		end
		SeenController.Changed:Fire()
	end)
	PullRetry.Run(RequestSeen, function(): boolean
		return received
	end, "SeenState")
end

return SeenController
