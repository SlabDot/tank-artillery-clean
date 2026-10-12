--!strict
local Players = game:GetService("Players")

local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ArenaContext = require("./ArenaContext")

local TankPaint = {}

-- A player's live skin attribute wins (it can land after the arena was built); otherwise the skin the arena sent
-- with the tank, which is how bots carry theirs.
function TankPaint.SkinIdOf(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	local id = if player then player:GetAttribute("SkinId") else nil
	if SkinConfig.Exists(id) then
		return id :: string
	end
	local tank = ArenaContext.tanks[userId]
	local sent = if tank then tank.skinId else nil
	return if SkinConfig.Exists(sent) then sent :: string else SkinConfig.Default
end

return TankPaint
