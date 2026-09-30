--!strict
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Packet = require(ReplicatedStorage.Packages.Packet)

local unreliablePackets = {
}

-- Setup Logic
for _, packet in pairs(unreliablePackets) do
	local pkt = packet :: any 

	if RunService:IsServer() then
		local unreliableRemoteEvent = Instance.new("UnreliableRemoteEvent")
		unreliableRemoteEvent.Name = pkt.Name
		unreliableRemoteEvent.Parent = ReplicatedStorage

		unreliableRemoteEvent.OnServerEvent:Connect(function(player, ...)
			pkt.OnServerEvent:Fire(player, pkt:Deserialize(...))
		end)

		pkt.Fire = function(self, ...)
			unreliableRemoteEvent:FireAllClients(pkt:Serialize(...))
		end

		pkt.FireClient = function(self, player, ...)
			unreliableRemoteEvent:FireClient(player, pkt:Serialize(...))
		end
	else
		local unreliableRemoteEvent = ReplicatedStorage:WaitForChild(pkt.Name)

		unreliableRemoteEvent.OnClientEvent:Connect(function(...)
			pkt.OnClientEvent:Fire(pkt:Deserialize(...))
		end)

		pkt.Fire = function(self, ...)
			unreliableRemoteEvent:FireServer(pkt:Serialize(...))
		end
	end
end

return unreliablePackets