--!strict
-- What Roblox's console guidelines ask of an Xbox or PlayStation, whatever input is plugged in: no chat window, and
-- nothing important in the band a TV may crop off its edges. The lobby and match HUDs hug the screen edges for PC and
-- phone, so on a console they are padded in to the TV-safe area; panels and popups are already inset.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

-- How far in from each edge a TV can be trusted to show, as a share of the screen.
local TV_SAFE_X = 0.03
local TV_SAFE_Y = 0.03
-- The HUD roots padded in, by ScreenGui.
local EDGE_HUDS: { [string]: string } = { LobbyHud = "HUD_3", MatchHud = "HUD_1" }
local PADDING_NAME = "TvSafe"

local ConsoleController = {}

local function pad(frame: Instance?)
	if not frame or not frame:IsA("GuiObject") or frame:FindFirstChildOfClass("UIPadding") then
		return
	end
	local padding = Instance.new("UIPadding")
	padding.Name = PADDING_NAME
	padding.PaddingLeft = UDim.new(TV_SAFE_X, 0)
	padding.PaddingRight = UDim.new(TV_SAFE_X, 0)
	padding.PaddingTop = UDim.new(TV_SAFE_Y, 0)
	padding.PaddingBottom = UDim.new(TV_SAFE_Y, 0)
	padding.Parent = frame
end

local function padScreen(screen: Instance)
	local root = EDGE_HUDS[screen.Name]
	if root and screen:IsA("ScreenGui") then
		pad(screen:WaitForChild(root, 10))
	end
end

local function hideChat()
	local window = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
	if window then
		window.Enabled = false
	end
	local bar = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	if bar then
		bar.Enabled = false
	end
end

function ConsoleController:Init() end

function ConsoleController:Start()
	-- True on any Xbox or PlayStation (and only there), which is exactly what these rules are about.
	if not GuiService:IsTenFootInterface() then
		return
	end
	hideChat()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, screen in playerGui:GetChildren() do
		task.spawn(padScreen, screen)
	end
	playerGui.ChildAdded:Connect(function(screen)
		task.spawn(padScreen, screen)
	end)
end

return ConsoleController
