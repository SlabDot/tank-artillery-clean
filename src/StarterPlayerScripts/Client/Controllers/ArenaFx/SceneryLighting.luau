--!strict
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local FxQuality = require(script.Parent.FxQuality)

local LIGHTING = SceneryConfig.Scenery.Lighting
local WHITE = Color3.new(1, 1, 1)
local NO_FOG = 100000

local SceneryLighting = {}

local function snapshot(): () -> ()
	local ambient, outdoor = Lighting.Ambient, Lighting.OutdoorAmbient
	local brightness, clockTime, fogEnd = Lighting.Brightness, Lighting.ClockTime, Lighting.FogEnd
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
		for atmosphere, density in atmospheres do
			if atmosphere.Parent then
				atmosphere.Density = density
			end
		end
	end
end

function SceneryLighting.Apply(theme: SceneryConfig.Theme, quality: FxQuality.Profile, janitor: typeof(Janitor.new()))
	janitor:Add(snapshot())

	Lighting.Ambient = theme.ambient
	Lighting.OutdoorAmbient = theme.ambient
	Lighting.Brightness = LIGHTING.Brightness
	Lighting.ClockTime = LIGHTING.ClockTime
	Lighting.FogEnd = NO_FOG

	local fancy = not quality.low
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "ArenaColorGrade"
	grade.Saturation = LIGHTING.Saturation
	grade.Contrast = LIGHTING.Contrast
	grade.TintColor = theme.tint:Lerp(WHITE, LIGHTING.TintBlend)
	grade.Enabled = fancy
	grade.Parent = Lighting
	janitor:Add(grade, "Destroy")

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "ArenaBloom"
	bloom.Intensity = LIGHTING.BloomIntensity
	bloom.Size = LIGHTING.BloomSize
	bloom.Threshold = LIGHTING.BloomThreshold
	bloom.Enabled = fancy
	bloom.Parent = Lighting
	janitor:Add(bloom, "Destroy")
end

return SceneryLighting
