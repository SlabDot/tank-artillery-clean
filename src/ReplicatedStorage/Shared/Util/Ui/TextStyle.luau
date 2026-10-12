--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TextStyleConfig = require(ReplicatedStorage.Shared.Config.Ui.TextStyleConfig)

local STYLES = TextStyleConfig.Styles
local FALLBACK = "White"
local GRADIENT_NAME = "TextStyle"

local TextStyle = {}

local function styleOf(name: string): TextStyleConfig.Style
	return STYLES[name] or STYLES[FALLBACK]
end

function TextStyle.Gradient(name: string): ColorSequence
	local style = styleOf(name)
	local stops = style.stops
	if stops then
		local keys = {}
		for _, stop in stops do
			table.insert(keys, ColorSequenceKeypoint.new(stop.at, stop.color))
		end
		return ColorSequence.new(keys)
	end
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, style.top),
		ColorSequenceKeypoint.new(TextStyleConfig.MidPoint, style.mid),
		ColorSequenceKeypoint.new(1, style.bottom),
	})
end

function TextStyle.Stroke(name: string): Color3
	return styleOf(name).stroke
end

-- The style a rarity or tier name maps to ("EPIC", "Legendary"), or nil when it names none.
function TextStyle.ForName(text: string): string?
	local key = string.upper(string.sub(text, 1, 1)) .. string.lower(string.sub(text, 2))
	return if STYLES[key] then key else nil
end

-- The style whose middle colour is closest to `color`, for text that only knows a tint.
function TextStyle.Nearest(color: Color3): string
	local best, bestDistance = FALLBACK, math.huge
	for name, style in STYLES do
		local mid = style.mid
		local distance = (mid.R - color.R) ^ 2 + (mid.G - color.G) ^ 2 + (mid.B - color.B) ^ 2
		if distance < bestDistance then
			best, bestDistance = name, distance
		end
	end
	return best
end

-- Paints `label` in a style: white text under the style's gradient, outlined in its dark shade. Reuses the label's
-- own UIGradient and UIStroke when it has them, so an authored outline keeps its thickness.
function TextStyle.Apply(label: TextLabel, name: string)
	label.TextColor3 = Color3.new(1, 1, 1)
	local gradient = label:FindFirstChildOfClass("UIGradient")
	if not gradient then
		local made = Instance.new("UIGradient")
		made.Name = GRADIENT_NAME
		made.Parent = label
		gradient = made
	end
	local paint = gradient :: UIGradient
	paint.Color = TextStyle.Gradient(name)
	paint.Rotation = styleOf(name).rotation or 90
	local stroke = label:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = TextStyle.Stroke(name)
		stroke.LineJoinMode = Enum.LineJoinMode.Round
	end
end

return TextStyle
