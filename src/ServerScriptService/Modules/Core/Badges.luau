--!strict
local BadgeService = game:GetService("BadgeService")

local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local Badges = {}

local log = Log.new("Badges")

-- Awards badge `id` once; web calls can fail, so a failure only warns and the next attempt tries again.
function Badges:AwardBadge(player: Player, id: number)
	if id <= 0 then
		return
	end
	local ok, owned = pcall(function()
		return BadgeService:UserHasBadgeAsync(player.UserId, id)
	end)
	if not ok then
		log:Info(
			"UserHasBadgeAsync for badge %d failed: %s; not awarding now, the next trigger tries again",
			id,
			tostring(owned)
		)
		return
	end
	if owned then
		return
	end
	local awarded, err = pcall(function()
		BadgeService:AwardBadge(player.UserId, id)
	end)
	if not awarded then
		log:Warn("AwardBadge for badge %d failed: %s; the next trigger tries again", id, tostring(err))
	end
end

return Badges
