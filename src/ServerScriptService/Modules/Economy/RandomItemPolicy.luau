--!strict
-- Whether a player may buy paid random items (crates). Anything but a clear "not restricted" from
-- PolicyService counts as restricted, so a failed lookup can never sell a crate where it is illegal.

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")

local RandomItemPolicy = {}

local allowed: { [Player]: boolean } = {}

function RandomItemPolicy.IsAllowed(player: Player): boolean
	local cached = allowed[player]
	if cached ~= nil then
		return cached
	end
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	local result = ok and type(info) == "table" and info.ArePaidRandomItemsRestricted == false
	if ok and player.Parent then
		allowed[player] = result
	end
	return result
end

Players.PlayerRemoving:Connect(function(player)
	allowed[player] = nil
end)

return RandomItemPolicy
