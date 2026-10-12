--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local ClientSettings = require(ReplicatedStorage.Shared.Util.Data.ClientSettings)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)

local QUALITY = SceneryConfig.Quality

export type Profile = {
	low: boolean,
	countScale: number,
}

local FxQuality = {}

local function savedQualityLevel(): number
	local ok, level = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	return if ok and type(level) == "number" then level else 0
end

-- Level 0 is "Automatic": the engine picks per frame, so only an explicit low setting counts.
function FxQuality.Read(): Profile
	local level = savedQualityLevel()
	local low = not ClientSettings.Get("Graphics") or (level > 0 and level <= QUALITY.LowQualityLevel)
	local scale = 1
	if UserInputService.TouchEnabled then
		scale = QUALITY.TouchCountScale
	end
	if low then
		scale = math.min(scale, QUALITY.LowCountScale)
	end
	return { low = low, countScale = scale }
end

function FxQuality.Count(profile: Profile, count: number): number
	if count <= 0 then
		return 0
	end
	return math.max(1, math.round(count * profile.countScale))
end

function FxQuality.EffectsOn(): boolean
	return ClientSettings.Get("VFX")
end

return FxQuality
