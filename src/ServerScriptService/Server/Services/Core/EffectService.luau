--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local EffectRegistry = require(ReplicatedStorage.Shared.EffectRegistry)

local PlayEffectPacket = Packet("PlayEffect", Packet.Any)

local EffectService = {}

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
		warn(("[EffectService] Unknown effect '%s'"):format(tostring(effectId)))
		return
	end
	local payload = { id = effectId, pos = resolvePosition(where) }
	pcall(function() PlayEffectPacket:Fire(payload) end)
end

function EffectService:PlayFor(player: Player, effectId: string, where: any?)
	if not player or type(effectId) ~= "string" then return end
	if not EffectRegistry.Effects[effectId] then return end
	local payload = { id = effectId, pos = resolvePosition(where) }
	pcall(function() PlayEffectPacket:FireClient(player, payload) end)
end

function EffectService:Init() end
function EffectService:Start() end

return EffectService
