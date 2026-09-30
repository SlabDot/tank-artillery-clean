--!strict
local TweenService = game:GetService("TweenService")

type FadeProp = { inst: Instance, prop: string, value: number }

local Fade = {}

-- Each property fades from its own authored value (shadow labels, strokes and plates
-- sit at their own transparency); weak keys let a destroyed subtree drop its entry.
local fadeCache: { [Instance]: { FadeProp } } = setmetatable({}, { __mode = "k" }) :: any

local function fadePropsFor(root: Instance): { FadeProp }
	local cached = fadeCache[root]
	if cached then return cached end

	local out: { FadeProp } = {}
	local function visit(inst: Instance)
		if inst:IsA("GuiObject") then
			out[#out + 1] = { inst = inst, prop = "BackgroundTransparency", value = inst.BackgroundTransparency }
		end
		if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
			out[#out + 1] = { inst = inst, prop = "TextTransparency", value = (inst :: any).TextTransparency }
			out[#out + 1] = { inst = inst, prop = "TextStrokeTransparency", value = (inst :: any).TextStrokeTransparency }
		end
		if inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
			out[#out + 1] = { inst = inst, prop = "ImageTransparency", value = (inst :: any).ImageTransparency }
		end
		if inst:IsA("UIStroke") then
			out[#out + 1] = { inst = inst, prop = "Transparency", value = inst.Transparency }
		end
		for _, child in ipairs(inst:GetChildren()) do
			visit(child)
		end
	end
	visit(root)

	fadeCache[root] = out
	return out
end

function Fade.Fade(root: GuiObject?, alpha: number, seconds: number?, ease: TweenInfo?)
	if not (root and root:IsA("GuiObject")) then return end

	if root:IsA("CanvasGroup") then
		local cg = root :: CanvasGroup
		if seconds then
			TweenService:Create(cg, ease or TweenInfo.new(seconds), { GroupTransparency = alpha }):Play()
		else
			cg.GroupTransparency = alpha
		end
		return
	end

	local info = ease or (seconds and TweenInfo.new(seconds))
	for _, f in ipairs(fadePropsFor(root)) do
		local target = f.value + (1 - f.value) * alpha
		if info then
			TweenService:Create(f.inst, info, { [f.prop] = target }):Play()
		else
			(f.inst :: any)[f.prop] = target
		end
	end
end

function Fade.Forget(root: Instance?)
	if root then fadeCache[root] = nil end
end

return Fade
