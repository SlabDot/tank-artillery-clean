--!strict
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxQuality = require(script.Parent:WaitForChild("FxQuality"))

local LIGHTING = SceneryConfig.Scenery.Lighting
local ART = LIGHTING.Art
local WHITE = Color3.new(1, 1, 1)
local NO_FOG = 100000

local SceneryLighting = {}

local function snapshot(): () -> ()
	local ambient, outdoor = Lighting.Ambient, Lighting.OutdoorAmbient
	local brightness, clockTime, fogEnd = Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd
	local exposure = Lighting.ExposureCompensation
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
		for atmosphere, density in atmospheres do
			if atmosphere.Parent then
				atmosphere.Density = density
			end
		end
	end
end

function SceneryLighting.Apply(theme: SceneryConfig.Theme, quality: FxQuality.Profile, janitor: typeof(Janitor.new()))
	janitor:Add(snapshot())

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
	end

	local fancy = not quality.low
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "ArenaColorGrade"
	grade.Saturation = if art then ART.Saturation else LIGHTING.Saturation
	grade.Contrast = if art then ART.Contrast else LIGHTING.Contrast
	grade.TintColor = if art then WHITE else theme.tint:Lerp(WHITE, LIGHTING.TintBlend)
	grade.Enabled = fancy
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
