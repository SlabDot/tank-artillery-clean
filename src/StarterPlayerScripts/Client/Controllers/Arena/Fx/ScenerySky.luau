--!strict
local Workspace = game:GetService("Workspace")

local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local FxMover = require("./FxMover")
local FxQuality = require("./FxQuality")
local SceneryContext = require("./SceneryContext")
local SceneryParts = require("./SceneryParts")
local SceneryView = require("./SceneryView")

local SKY = SceneryConfig.Scenery.Sky
local SUN = SceneryConfig.Scenery.Sun
local STARS = SceneryConfig.Scenery.Stars
local TAU = math.pi * 2
local WHITE = Color3.new(1, 1, 1)
local NEON = Enum.Material.Neon
local RAY_BEHIND_SUN = 7

type Ray = { part: Part, angle: number }
type Star = { part: Part, x: number, z: number, base: number, phase: number }

local ScenerySky = {}

local backdrop: BasePart? = nil
local backdropZ = 0
local lastEye: Vector3? = nil
local rays: { Ray } = {}
local stars: { Star } = {}
local rayHub = Vector3.zero
local sunX = 0
local sunZ = 0

local function twinkle(clock: number, base: number, phase: number): number
	local wave = 0.5 + 0.5 * math.sin(clock * STARS.TwinkleSpeed + phase)
	return base + (1 - base) * 0.7 * wave
end

local function buildBackdrop(context: SceneryContext.Context, folder: Folder)
	local theme = context.theme
	local position = SceneryContext.World(context, context.width / 2, 0, -SKY.Depth * context.depthScale)
	local set = SceneryConfig.LayerSets[theme.layers or ""]
	local part: BasePart
	if set then
		local size = Vector2.new(SKY.Size.X, SKY.Size.Y)
		part = SceneryParts.Image("Backdrop", size, ImagesConfig.Backdrop(set.Sky), CFrame.new(position), folder)
	else
		part = SceneryParts.Part("Backdrop", SKY.Size, theme.skyMid, CFrame.new(position), folder)
		SceneryParts.Gradient(part, Enum.NormalId.Back, {
			ColorSequenceKeypoint.new(0, theme.skyTop),
			ColorSequenceKeypoint.new(0.45, theme.skyMid),
			ColorSequenceKeypoint.new(0.8, theme.skyBottom),
			ColorSequenceKeypoint.new(1, theme.skyBottom:Lerp(theme.sun, SKY.GlowBlend)),
		})
	end
	backdrop = part
	backdropZ = position.Z
end

local function rayCount(context: SceneryContext.Context): number
	local scaled = FxQuality.Count(context.quality, SUN.RayCount)
	return math.max(2, 2 * math.round(scaled / 2))
end

local function buildRays(context: SceneryContext.Context, folder: Folder)
	local count = rayCount(context)
	local look: SceneryParts.Look = { material = NEON, transparency = SUN.RayTransparency }
	for index = 1, count do
		local length = SUN.Size * SUN.RayLength * (if index % 2 == 0 then 1 else 0.72)
		local size = Vector3.new(length, SUN.RayWidth, 0.4)
		local part = SceneryParts.Part("Ray", size, context.theme.sun, CFrame.new(rayHub), folder, look)
		table.insert(rays, { part = part, angle = (index - 1) * math.pi / count })
	end
end

local function buildMoonCraters(context: SceneryContext.Context, folder: Folder, center: Vector3)
	local rng = context.rng
	local look: SceneryParts.Look = { transparency = 0.55 }
	for _ = 1, 3 do
		local offset = Vector3.new(rng:NextNumber(-0.25, 0.25), rng:NextNumber(-0.25, 0.25), 2) * SUN.Size
		local diameter = SUN.Size * rng:NextNumber(0.1, 0.2)
		SceneryParts.Ball("Crater", diameter, context.theme.skyMid, center + offset, folder, look)
	end
end

local function buildSun(context: SceneryContext.Context)
	local theme, rng = context.theme, context.rng
	local moon = theme.orb == "moon"
	local folder = SceneryParts.Folder(if moon then "Moon" else "Sun", context.root)
	sunX = context.width * rng:NextNumber(0.15, 0.85)
	sunZ = -SUN.Depth * context.depthScale
	local center = SceneryContext.World(context, sunX, SUN.Height + rng:NextNumber(-12, 25), sunZ)
	SceneryParts.Ball("Disc", SUN.Size, theme.sun, center, folder, { material = NEON })

	local glowCount = if context.quality.low then SUN.LowGlowCount else #SUN.GlowScales
	for index = 1, math.min(glowCount, #SUN.GlowScales) do
		local look: SceneryParts.Look = { material = NEON, transparency = 0.62 + index * 0.08 }
		local position = center + Vector3.new(0, 0, -1 - index)
		SceneryParts.Ball("Glow", SUN.Size * SUN.GlowScales[index], theme.sun, position, folder, look)
	end

	if moon then
		buildMoonCraters(context, folder, center)
	else
		rayHub = center + Vector3.new(0, 0, -RAY_BEHIND_SUN)
		buildRays(context, folder)
	end
end

local function buildStars(context: SceneryContext.Context, folder: Folder)
	local rng = context.rng
	local z = -SUN.Depth * context.depthScale - 4
	for _ = 1, FxQuality.Count(context.quality, STARS.Count) do
		local size = rng:NextNumber(0.8, 2.4)
		local x = rng:NextNumber(-220, context.width + 220)
		local position = SceneryContext.World(context, x, rng:NextNumber(150, 320), z)
		local base = rng:NextNumber(0.1, 0.45)
		local part = SceneryParts.Ball("Star", size, WHITE, position, folder, { material = NEON, transparency = base })
		table.insert(stars, { part = part, x = x, z = z, base = base, phase = rng:NextNumber(0, TAU) })
	end
end

function ScenerySky.Build(context: SceneryContext.Context)
	local folder = SceneryParts.Folder("Sky", context.root)
	buildBackdrop(context, folder)
	if context.theme.orb ~= "none" then
		buildSun(context)
	end
	if context.theme.stars then
		buildStars(context, SceneryParts.Folder("Stars", folder))
	end
end

-- The sky rides with the camera so no zoom level or shell chase can ever look past its edge.
function ScenerySky.FollowCamera()
	local part, camera = backdrop, Workspace.CurrentCamera
	if not part or not camera then
		return
	end
	local eye = camera.CFrame.Position
	if eye == lastEye then
		return
	end
	lastEye = eye
	part.Position = Vector3.new(eye.X, eye.Y, backdropZ)
end

function ScenerySky.Step(clock: number)
	if #rays > 0 and SceneryView.Sees(sunX, sunZ, SUN.Size * SUN.RayLength) then
		local hub = CFrame.new(rayHub)
		local spin = clock * SUN.RaySpin
		for _, ray in rays do
			FxMover.Queue(ray.part, hub * CFrame.Angles(0, 0, ray.angle + spin))
		end
	end
	for _, star in stars do
		if SceneryView.Sees(star.x, star.z, 0) then
			star.part.Transparency = twinkle(clock, star.base, star.phase)
		end
	end
end

function ScenerySky.Clear()
	backdrop = nil
	lastEye = nil
	table.clear(rays)
	table.clear(stars)
end

return ScenerySky
