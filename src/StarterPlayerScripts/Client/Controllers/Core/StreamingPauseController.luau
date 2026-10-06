--!strict
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer

local StreamingPauseController = {}

function StreamingPauseController:Init() end

function StreamingPauseController:Start()
	pcall(function()
		GuiService:SetGameplayPausedNotificationEnabled(false)
	end)

	local playerGui = player:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "StreamingPause"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 900 -- under the loading screen (1000), over the HUD
	gui.Enabled = false
	gui.IgnoreGuiInset = true

	local pill = Instance.new("Frame")
	pill.AnchorPoint = Vector2.new(0.5, 1)
	pill.Position = UDim2.new(0.5, 0, 1, -28)
	pill.Size = UDim2.new(0, 240, 0, 40)
	pill.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	pill.BackgroundTransparency = 0.25
	pill.BorderSizePixel = 0
	pill.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = pill

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, -16, 1, 0)
	label.Position = UDim2.new(0, 8, 0, 0)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.TextColor3 = Color3.fromRGB(235, 240, 255)
	label.Text = "Loading area..."
	label.Parent = pill

	gui.Parent = playerGui

	local pulse = TweenService:Create(label, TweenInfo.new(0.7, Enum.EasingStyle.Sine,
		Enum.EasingDirection.InOut, -1, true), { TextTransparency = 0.45 })

	local function apply()
		local paused = (player :: any).GameplayPaused == true
		-- Never show it under/through the loading screen — that flow owns join UX.
		if paused and player:GetAttribute("LoadingScreenDone") ~= true then
			paused = false
		end
		gui.Enabled = paused
		if paused then pulse:Play() else pulse:Cancel() end
	end

	-- GameplayPaused is Hidden, so .Changed never fires for it.
	player:GetPropertyChangedSignal("GameplayPaused"):Connect(apply)
	apply()
end

return StreamingPauseController
