--!strict
local GuiService = game:GetService("GuiService")

local Motion = {}

local reducedMotion = false
do
	local ok, value = pcall(function()
		return (GuiService :: any).ReducedMotionEnabled
	end)
	if ok and typeof(value) == "boolean" then
		reducedMotion = value
	end
	pcall(function()
		(GuiService :: any):GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(function()
			reducedMotion = (GuiService :: any).ReducedMotionEnabled
		end)
	end)
end

function Motion.SetReduced(on: boolean)
	reducedMotion = on and true or false
end

function Motion.IsReduced(): boolean
	return reducedMotion
end

-- The authored base is cached as an attribute so a hover engine hooking an object
-- mid-cascade reads its true resting scale instead of whatever the tween is at.
function Motion.ScaleOf(obj: GuiObject): (UIScale, number)
	local scale = obj:FindFirstChildWhichIsA("UIScale")
	if not scale then
		local made = Instance.new("UIScale")
		made.Name = "UIAnimScale"
		made.Parent = obj
		scale = made
	end
	local uiScale = scale :: UIScale

	local base = obj:GetAttribute("UIAnimBaseScale")
	if typeof(base) ~= "number" then
		base = uiScale.Scale
		obj:SetAttribute("UIAnimBaseScale", base)
	end
	return uiScale, base :: number
end

return Motion
