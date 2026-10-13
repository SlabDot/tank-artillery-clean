--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local FxQuality = require("./FxQuality")

export type Context = {
	origin: Vector3,
	width: number,
	theme: SceneryConfig.Theme,
	rng: Random,
	quality: FxQuality.Profile,
	root: Folder,
	-- Backdrop depths are multiplied by this (SceneryContext.Lens) to match the arena camera's lens.
	depthScale: number,
}

local CAMERA = SceneryConfig.Fx.Camera

local SceneryContext = {}

function SceneryContext.World(context: Context, x: number, y: number, z: number): Vector3
	return context.origin + Vector3.new(x, y, z)
end

-- How much nearer than authored the backdrop sits under a `fov`-degree lens: with every depth and the camera's
-- distance scaled alike, everything lines up on screen exactly as it did under the ArtFov lens.
function SceneryContext.DepthScale(fov: number): number
	return math.tan(math.rad(CAMERA.ArtFov / 2)) / math.tan(math.rad(fov / 2))
end

-- The arena camera's lens (degrees) for a map `width` studs wide, and the depth scale that goes with it.
function SceneryContext.Lens(width: number): (number, number)
	local widthShare = math.max(1, width / (ArenaConfig.Columns * ArenaConfig.ColumnWidth))
	local halfHeight = CAMERA.MaxViewHeight * widthShare / 2
	local tangent = math.max(math.tan(math.rad(CAMERA.Fov / 2)), halfHeight / CAMERA.MaxEyeDistance)
	local fov = math.deg(math.atan(tangent)) * 2
	return fov, SceneryContext.DepthScale(fov)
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
