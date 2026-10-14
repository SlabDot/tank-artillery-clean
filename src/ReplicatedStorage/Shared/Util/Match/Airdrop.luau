--!strict
-- When an airdrop crate arrives, the same on the server (which holds the next turn until it lands) and the clients
-- (which draw the jet and the parachute). Heights are arena-local.
local AirdropConfig = require("@game/ReplicatedStorage/Shared/Config/Match/AirdropConfig")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")

-- Seconds after the drop: the crate leaves the jet at `releaseAt`, its parachute opens at `openAt` (at `openY`), it
-- lands at `landAt` and has settled at `settledAt`. The jet flies at `cruise`.
export type Timeline = {
	cruise: number,
	openY: number,
	releaseAt: number,
	openAt: number,
	landAt: number,
	settledAt: number,
}

local Airdrop = {}

function Airdrop.Timeline(heights: Terrain.Heights, restY: number): Timeline
	local highest = 0
	for _, height in heights do
		highest = math.max(highest, height)
	end
	local cruise = math.max(highest + AirdropConfig.PlaneAbove, restY + AirdropConfig.PlaneAbove * 0.5)
	local releaseAt = AirdropConfig.Approach / AirdropConfig.PlaneSpeed
	local openAt = releaseAt + AirdropConfig.Freefall
	local openY = cruise - 0.5 * ArenaConfig.Gravity * AirdropConfig.Freefall ^ 2
	local landAt = openAt + math.max(0, openY - restY) / AirdropConfig.FallSpeed
	return {
		cruise = cruise,
		openY = openY,
		releaseAt = releaseAt,
		openAt = openAt,
		landAt = landAt,
		settledAt = landAt + AirdropConfig.Settle,
	}
end

return Airdrop
