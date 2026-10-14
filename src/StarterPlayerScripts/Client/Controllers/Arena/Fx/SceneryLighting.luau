--!strict
local Lighting = game:GetService("Lighting")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local FxQuality = require("./FxQuality")

local LIGHTING = SceneryConfig.Scenery.Lighting
local ART = LIGHTING.Art
local WHITE = Color3.new(1, 1, 1)
local NO_FOG = 100000

local SceneryLighting = {}

-- A skybox is never cut by draw distance: where a low graphics level stops drawing the far backdrop, the map's own
-- sky art shows behind it instead of the place's sky.
local function skybox(theme: SceneryConfig.Theme, janitor: typeof(Janitor.new()))
	local set = SceneryConfig.LayerSets[theme.layers or ""]
	local art = if set then ImagesConfig.Backdrop(set.Sky) else ""
	if art == "" then
		return
	end
	for _, child in Lighting:GetChildren() do
		if child:IsA("Sky") then
			child.Parent = nil
			janitor:Add(function()
				child.Parent = Lighting
			end)
		end
	end
	local sky = Instance.new("Sky")
	sky.Name = "ArenaSky"
	sky.SkyboxBk, sky.SkyboxDn, sky.SkyboxFt = art, art, art
	sky.SkyboxLf, sky.SkyboxRt, sky.SkyboxUp = art, art, art
	sky.CelestialBodiesShown = false
	sky.StarCount = 0
	sky.Parent = Lighting
	janitor:Add(sky, "Destroy")
end

local function snapshot(): () -> ()
	local ambient, outdoor = Lighting.Ambient, Lighting.OutdoorAmbient
	local brightness, clockTime, fogEnd = Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd
	local exposure = Lighting.ExposureCompensation
	local diffuse, specular = Lighting.EnvironmentDiffuseScale, Lighting.EnvironmentSpecularScale
	local atmospheres: { [Atmosphere]: number } = {}
	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") then
			atmospheres[child] = child.Density
			child.Density = 0
		end
	end
	return function()
		Lighting.Ambient = ambient
		Lighting.OutdoorAmbient = outdoor
		Lighting.Brightness = brightness
		Lighting.ClockTime = clockTime
		Lighting.FogEnd = fogEnd
		Lighting.ExposureCompensation = exposure
		Lighting.EnvironmentDiffuseScale = diffuse
		Lighting.EnvironmentSpecularScale = specular
		for atmosphere, density in atmospheres do
			if atmosphere.Parent then
				atmosphere.Density = density
			end
		end
	end
end

function SceneryLighting.Apply(theme: SceneryConfig.Theme, quality: FxQuality.Profile, janitor: typeof(Janitor.new()))
	janitor:Add(snapshot())
	skybox(theme, janitor)

	local art = theme.backdrop == "layers" or theme.backdrop == "sprites"
	-- The place's own grade, bloom, sun rays and exposure would wash out the art's colours, and depth of field
	-- blurs the far backdrop layers; they are switched off for the match and restored after.
	for _, effect in Lighting:GetChildren() do
		local washes = effect:IsA("ColorCorrectionEffect") or effect:IsA("BloomEffect") or effect:IsA("SunRaysEffect")
		local mute = effect:IsA("DepthOfFieldEffect") or (art and washes)
		if mute and (effect :: PostEffect).Enabled then
			local post = effect :: PostEffect
			post.Enabled = false
			janitor:Add(function()
				if post.Parent then
					post.Enabled = true
				end
			end)
		end
	end
	local ambient = if art then ART.Ambient else theme.ambient
	Lighting.Ambient = ambient
	Lighting.OutdoorAmbient = ambient
	Lighting.Brightness = if art then ART.Brightness else LIGHTING.Brightness
	Lighting.ClockTime = LIGHTING.ClockTime
	Lighting.FogEnd = NO_FOG
	if art then
		Lighting.ExposureCompensation = 0
		-- The skybox is the map's own art; lighting the ground from it tints every 3D colour with the sky (a cyan sky
		-- turned the tan sand grey-green), so 3D parts are lit only by the sun and the flat ambient.
		Lighting.EnvironmentDiffuseScale = 0
		Lighting.EnvironmentSpecularScale = 0
	end

	local fancy = not quality.low
	local artGrade = ART.Grades[theme.name]
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "ArenaColorGrade"
	grade.Saturation = if art then (if artGrade then artGrade.Saturation else ART.Saturation) else LIGHTING.Saturation
	grade.Brightness = if art then (if artGrade then artGrade.Brightness else ART.GradeBrightness) else 0
	grade.Contrast = if art then ART.Contrast else LIGHTING.Contrast
	grade.TintColor = if art then (if artGrade then artGrade.Tint else WHITE) else theme.tint:Lerp(WHITE, LIGHTING.TintBlend)
	-- The art maps' grade is what calms their colours, so low graphics keep it too; it is a cheap effect.
	grade.Enabled = fancy or art
	grade.Parent = Lighting
	janitor:Add(grade, "Destroy")

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "ArenaBloom"
	bloom.Intensity = LIGHTING.BloomIntensity
	bloom.Size = LIGHTING.BloomSize
	bloom.Threshold = LIGHTING.BloomThreshold
	bloom.Enabled = fancy and not art
	bloom.Parent = Lighting
	janitor:Add(bloom, "Destroy")
end

return SceneryLighting
