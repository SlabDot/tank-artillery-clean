--!strict
-- Roblox draws chat bubbles at a fixed pixel size, so on a phone they cover far more of the screen than on a PC;
-- they shrink with the screen like the game's own pop-ups (ScreenFit).
local TextChatService = game:GetService("TextChatService")
local Workspace = game:GetService("Workspace")

local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")

local MIN_TEXT_SIZE = 11
local SMALL_SCREEN_MAX_BUBBLES = 2

local ChatBubbleFitController = {}

local authoredTextSize: number? = nil
local authoredMaxBubbles: number? = nil

local function fit()
	local config = TextChatService:FindFirstChildOfClass("BubbleChatConfiguration")
	if not config then
		return
	end
	authoredTextSize = authoredTextSize or config.TextSize
	authoredMaxBubbles = authoredMaxBubbles or config.MaxBubbles
	local scale = ScreenFit.Scale()
	config.TextSize = math.max(MIN_TEXT_SIZE, math.floor((authoredTextSize :: number) * scale + 0.5))
	config.MaxBubbles = if scale < 1
		then math.min(authoredMaxBubbles :: number, SMALL_SCREEN_MAX_BUBBLES)
		else authoredMaxBubbles :: number
end

function ChatBubbleFitController:Init() end

function ChatBubbleFitController:Start()
	fit()
	local function watchCamera()
		local camera = Workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
		end
		fit()
	end
	watchCamera()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
end

return ChatBubbleFitController
