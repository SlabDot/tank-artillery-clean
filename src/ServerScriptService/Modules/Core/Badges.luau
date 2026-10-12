--!strict
local BadgeService = game:GetService("BadgeService")

local Badges = {}

-- Awards badge `id` once; web calls can fail, so a failure only warns and the next attempt tries again.
function Badges:AwardBadge(player: Player, id: number)
	if id <= 0 then
		return
	end
	local ok, owned = pcall(function()
		return BadgeService:UserHasBadgeAsync(player.UserId, id)
	end)
	if not ok then
		warn(`[Badges] ownership check for {id} failed: {owned}`)
		return
	end
	if owned then
		return
	end
	local awarded, err = pcall(function()
		BadgeService:AwardBadge(player.UserId, id)
	end)
	if not awarded then
		warn(`[Badges] awarding {id} to {player.Name} failed: {err}`)
	end
end

return Badges
