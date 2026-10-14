--!strict

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local PullRetry = require("@game/ReplicatedStorage/Shared/Util/Core/PullRetry")

local SeenState = Packet("SeenState")
local MarkSeen = Packet("MarkSeen")
local RequestSeen = Packet("RequestSeen")

local KINDS = { "Weapon", "Skin", "Explosion", "Sticker" }

-- What the player owns but has not looked at yet (SeenService): NEW badges on its tab and card until it is opened.
local SeenController = {}

SeenController.Changed = Signal.new()

local new: { [string]: { [string]: boolean } } = {}
local received = false
-- The day whose Daily Challenges the player last looked at.
local dailyDay = -1

-- `kind` is "Weapon", "Skin", "Explosion" or "Sticker".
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

function SeenController:DailySeen(day: number): boolean
	return dailyDay == day
end

-- The Play menu was opened on `day`: the PLAY badge goes until the next day's picks.
function SeenController:MarkDaily(day: number)
	if dailyDay == day then
		return
	end
	dailyDay = day
	MarkSeen:Fire({ kind = "Daily", id = tostring(day) })
	SeenController.Changed:Fire()
end

-- Every new id of `kind` is seen at once (the emote panel opened shows them all).
function SeenController:MarkAll(kind: string)
	local ids = new[kind]
	if not ids then
		return
	end
	for id in table.clone(ids) do
		self:Mark(kind, id)
	end
end

function SeenController:Init() end

function SeenController:Start()
	SeenState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.new) ~= "table" then
			return
		end
		received = true
		if type(data.daily) == "number" and data.daily > dailyDay then
			dailyDay = data.daily
		end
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
