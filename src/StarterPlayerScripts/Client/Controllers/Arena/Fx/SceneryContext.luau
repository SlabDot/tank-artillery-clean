--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxQuality = require(script.Parent:WaitForChild("FxQuality"))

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
