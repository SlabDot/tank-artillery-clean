--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxMover = require(script.Parent:WaitForChild("FxMover"))
local FxQuality = require(script.Parent:WaitForChild("FxQuality"))
local SceneryContext = require(script.Parent:WaitForChild("SceneryContext"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))
local SceneryView = require(script.Parent:WaitForChild("SceneryView"))

local CLOUDS = SceneryConfig.Scenery.Clouds
local PUFFS = {
	{ name = "Shadow", offset = Vector3.new(0, -4, -1), size = Vector3.new(46, 7, 9), shaded = true },
	{ name = "Puff", offset = Vector3.new(0, 0, 0), size = Vector3.new(36, 16, 10), shaded = false },
	{ name = "Puff", offset = Vector3.new(-16, -2, 0.5), size = Vector3.new(24, 12, 8), shaded = false },
	{ name = "Puff", offset = Vector3.new(15, -1, 0.5), size = Vector3.new(26, 13, 8), shaded = false },
	{ name = "Puff", offset = Vector3.new(-4, 6, -0.5), size = Vector3.new(20, 15, 8), shaded = false },
}
local HALF_WIDEST_PUFF = 23

type Puff = { part: Part, offset: Vector3 }
type Cloud = { puffs: { Puff }, x: number, y: number, z: number, speed: number, reach: number, drawnX: number }

local SceneryClouds = {}

local clouds: { Cloud } = {}
local origin = Vector3.zero
local wrapLow = 0
local wrapHigh = 0

local function place(cloud: Cloud)
	local center = origin + Vector3.new(cloud.x, cloud.y, cloud.z)
	for _, puff in cloud.puffs do
		FxMover.Queue(puff.part, CFrame.new(center + puff.offset))
	end
	cloud.drawnX = cloud.x
end

local function buildCloud(context: SceneryContext.Context, folder: Folder, shade: Color3)
	local rng = context.rng
	local scale = rng:NextNumber(0.7, 1.5)
	local cloud: Cloud = {
		puffs = {},
		x = rng:NextNumber(wrapLow, wrapHigh),
		y = rng:NextNumber(CLOUDS.HeightMin, CLOUDS.HeightMax),
		z = -rng:NextNumber(CLOUDS.DepthMin, CLOUDS.DepthMax),
		speed = rng:NextNumber(CLOUDS.DriftMin, CLOUDS.DriftMax),
		reach = HALF_WIDEST_PUFF * scale,
		drawnX = 0,
	}
	local model = SceneryParts.Model("Cloud", folder)
	local look: SceneryParts.Look = { transparency = CLOUDS.Transparency }
	local hidden = CFrame.new(origin)
	for _, spec in PUFFS do
		local color = if spec.shaded then shade else context.theme.cloud
		local part = SceneryParts.Blob(spec.name, spec.size * scale, color, hidden, model, look)
		table.insert(cloud.puffs, { part = part, offset = spec.offset * Vector3.new(scale, scale, 1) })
	end
	place(cloud)
	table.insert(clouds, cloud)
end

function SceneryClouds.Build(context: SceneryContext.Context)
	origin = context.origin
	wrapLow, wrapHigh = -CLOUDS.WrapSpan, context.width + CLOUDS.WrapSpan
	local folder = SceneryParts.Folder("Clouds", context.root)
	local shade = context.theme.cloud:Lerp(context.theme.skyMid, 0.3)
	for _ = 1, FxQuality.Count(context.quality, CLOUDS.Count) do
		buildCloud(context, folder, shade)
	end
end

function SceneryClouds.Step(dt: number, drift: number)
	for _, cloud in clouds do
		cloud.x = SceneryContext.Wrap(cloud.x + cloud.speed * drift * dt, wrapLow, wrapHigh)
		if SceneryView.Sees(cloud.x, cloud.z, cloud.reach) or SceneryView.Sees(cloud.drawnX, cloud.z, cloud.reach) then
			place(cloud)
		end
	end
end

function SceneryClouds.Clear()
	table.clear(clouds)
end

return SceneryClouds
