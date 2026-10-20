--!strict

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local EffectRegistry = require("@game/ReplicatedStorage/Shared/EffectRegistry")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local PlayEffectPacket = Packet("PlayEffect", Packet.Any)

local EffectService = {}

local log = Log.new("EffectService")

local function resolvePosition(where: any): Vector3?
	if typeof(where) == "Vector3" then
		return where
	elseif typeof(where) == "CFrame" then
		return where.Position
	elseif typeof(where) == "Instance" then
		if where:IsA("BasePart") then
			return where.Position
		elseif where:IsA("Model") then
			local ok, pivot = pcall(function() return where:GetPivot() end)
			if ok then return pivot.Position end
		end
	end
	return nil
end

function EffectService:PlayAt(effectId: string, where: any?)
	if type(effectId) ~= "string" then return end
	if not EffectRegistry.Effects[effectId] then
		log:WarnOnce(effectId, "effect '%s' is not in EffectRegistry.Effects; not playing it", effectId)
		return
	end
	local payload = { id = effectId, pos = resolvePosition(where) }
	pcall(function() PlayEffectPacket:Fire(payload) end)
end

function EffectService:Init() end
function EffectService:Start() end

return EffectService
