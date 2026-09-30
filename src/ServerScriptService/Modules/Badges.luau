local BadgeService = game:GetService("BadgeService")

local module = {}

function module:AwardBadge(player: Player, id: number)
	local success, result = pcall(function()
		return BadgeService:UserHasBadgeAsync(player.UserId, id)
	end)
	if not success then warn(result) return end

	if not result then
		BadgeService:AwardBadge(player.UserId, id)
	end
end

return module