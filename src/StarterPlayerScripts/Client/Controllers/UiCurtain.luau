--!strict
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local ProximityPromptService = game:GetService("ProximityPromptService")

local UIAnim = require(script.Parent:WaitForChild("UIAnim"))

local LocalPlayer = Players.LocalPlayer

local UiCurtain = {}

export type Restore = () -> ()

-- Restores only what it turned off, so a panel the player had closed stays closed. Every step is
-- wrapped: a failure must neither stop the cutscene nor strand the interface off-screen.
function UiCurtain.hide(): Restore
	local restores: { () -> () } = {}
	local done = false

	local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if pg then
		for _, gui in ipairs(pg:GetDescendants()) do
			if gui:IsA("ScreenGui") and gui.Enabled then
				gui.Enabled = false
				table.insert(restores, function()
					-- Parent check: a GUI destroyed during the cutscene is gone for good.
					if gui.Parent then gui.Enabled = true end
				end)
			end
		end
	end

	for _, ct in ipairs(Enum.CoreGuiType:GetEnumItems()) do
		if ct ~= Enum.CoreGuiType.All then
			local ok, was = pcall(function() return StarterGui:GetCoreGuiEnabled(ct) end)
			if ok and was then
				pcall(function() StarterGui:SetCoreGuiEnabled(ct, false) end)
				table.insert(restores, function()
					pcall(function() StarterGui:SetCoreGuiEnabled(ct, true) end)
				end)
			end
		end
	end

	-- Prompts render through their own service and float over hidden ScreenGuis.
	if ProximityPromptService.Enabled then
		ProximityPromptService.Enabled = false
		table.insert(restores, function() ProximityPromptService.Enabled = true end)
	end

	-- Last, so the blur is already gone by the time the first cutscene frame renders.
	-- Its restore re-derives from what is open THEN, not now, so a panel closed during
	-- the cutscene doesn't leave the world blurred afterwards.
	do
		local ok, undo = pcall(function() return UIAnim.SuspendBackdrop() end)
		if ok and typeof(undo) == "function" then
			table.insert(restores, undo)
		end
	end

	return function()
		if done then return end
		done = true
		for _, undo in ipairs(restores) do
			pcall(undo)
		end
	end
end

return UiCurtain
