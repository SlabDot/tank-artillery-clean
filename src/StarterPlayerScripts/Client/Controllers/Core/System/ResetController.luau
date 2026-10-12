--!strict
local StarterGui = game:GetService("StarterGui")

local ResetController = {}

function ResetController:Init() end

function ResetController:Start()
	local function disableReset(): boolean
		local ok = pcall(function()
			StarterGui:SetCore("ResetButtonCallback", false)
		end)
		return ok
	end

	-- SetCore errors until the CoreScripts have registered the callback.
	task.spawn(function()
		while not disableReset() do
			task.wait(0.5)
		end
	end)
end

return ResetController
