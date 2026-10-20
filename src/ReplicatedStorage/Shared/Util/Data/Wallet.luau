--!strict
-- The client's Medals, from the PlayerData mirror. The mirror lands some frames after the player, and Get reads it
-- as 0 until then: everything looks unaffordable, the safe way to be wrong. Client-only: a server require gets 0.

local Players = game:GetService("Players")

local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local Wallet = {}

local log = Log.new("Wallet")
local player = Players.LocalPlayer

local function currencyValue(): ValueBase?
	if not player then return nil end
	local folder = player:FindFirstChild("PlayerData")
	local value = folder and folder:FindFirstChild("Medals")
	return (value and value:IsA("ValueBase")) and value or nil
end

-- The player's currency. 0 when the mirror has not arrived yet.
function Wallet.Get(): number
	local value = currencyValue()
	return value and (tonumber((value :: any).Value) or 0) or 0
end

--[[
	Call `fn(currency)` whenever the balance changes, and once immediately with the
	current value so a caller never has to paint its first state itself.

	Binding is deferred until the mirror exists — the callback simply starts firing
	when it does, so a panel built during the join gap still ends up correct.
]]
function Wallet.OnChanged(fn: (number) -> ())
	local function bind(): boolean
		local value = currencyValue()
		if not value then return false end
		;(value :: any):GetPropertyChangedSignal("Value"):Connect(function()
			fn(Wallet.Get())
		end)
		fn(Wallet.Get())
		return true
	end

	if bind() then return end
	task.spawn(function()
		if not player then return end
		local folder = player:WaitForChild("PlayerData", 60)
		if folder then folder:WaitForChild("Medals", 60) end
		if not bind() then
			log:Warn("PlayerData.Medals mirror did not arrive within 60s; this balance listener never binds")
		end
	end)
end

return Wallet
