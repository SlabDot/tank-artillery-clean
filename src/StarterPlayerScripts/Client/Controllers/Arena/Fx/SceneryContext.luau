--!strict

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local FxQuality = require("./FxQuality")

export type Context = {
	origin: Vector3,
	width: number,
	theme: SceneryConfig.Theme,
	rng: Random,
	quality: FxQuality.Profile,
	root: Folder,
}

local SceneryContext = {}

function SceneryContext.World(context: Context, x: number, y: number, z: number): Vector3
	return context.origin + Vector3.new(x, y, z)
end

function SceneryContext.Wrap(value: number, low: number, high: number): number
	if value > high then
		return low
	elseif value < low then
		return high
	end
	return value
end

return SceneryContext
