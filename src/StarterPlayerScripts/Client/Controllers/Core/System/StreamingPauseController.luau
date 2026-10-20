--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local GUI_NAME = "Notifications"
local NOTICE_PATH = { "Toasts", "streaming" }
local PULSE = TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

local player = Players.LocalPlayer

local StreamingPauseController = {}

local log = Log.new("StreamingPauseController")

local function findNotice(gui: Instance): GuiObject?
	local node: Instance? = gui
	for _, name in NOTICE_PATH do
		node = node and node:FindFirstChild(name)
	end
	return if node and node:IsA("GuiObject") then node else nil
end

function StreamingPauseController:Init() end

function StreamingPauseController:Start()
	pcall(function()
		GuiService:SetGameplayPausedNotificationEnabled(false)
	end)

	local notice = findNotice(ClientReady.WaitForGui(GUI_NAME))
	if not notice then
		log:WarnOnce(
			"notice",
			"%s/%s is missing; no streaming-pause notice is shown",
			GUI_NAME,
			table.concat(NOTICE_PATH, "/")
		)
		return
	end
	notice.Visible = false
	local label = notice:FindFirstChild("text", true)
	local pulse: Tween? = nil
	if label and label:IsA("TextLabel") then
		pulse = TweenService:Create(label, PULSE, { TextTransparency = 0.45 })
	end

	local function apply()
		local paused = (player :: any).GameplayPaused == true
		-- Never show it under/through the loading screen — that flow owns join UX.
		if paused and player:GetAttribute("LoadingScreenDone") ~= true then
			paused = false
		end
		notice.Visible = paused
		if pulse then
			if paused then
				pulse:Play()
			else
				pulse:Cancel()
			end
		end
	end

	-- GameplayPaused is Hidden, so .Changed never fires for it.
	player:GetPropertyChangedSignal("GameplayPaused"):Connect(apply)
	player:GetAttributeChangedSignal("LoadingScreenDone"):Connect(apply)
	apply()
end

return StreamingPauseController
