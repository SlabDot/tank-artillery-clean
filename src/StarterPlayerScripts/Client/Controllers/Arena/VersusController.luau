--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local RoundState = Packet("RoundState")

local GUI_NAME = "MatchVersus"
local ROOT_NAME = "Tank_vs_Tank"
-- Free-for-all opens with the Deathmatch splash instead of the one-on-one Versus art.
local DEATHMATCH_GUI = "MatchDeathmatch"
local DEATHMATCH_ROOT = "Deathmatch"
local DEATHMATCH_MODE = "FFA"
local DEATHMATCH_FROM = 0.6
local SLIDE_SECONDS = 0.45
local LOGO_SECONDS = 0.5
local LOGO_DELAY = 0.25

local VersusController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local deathmatch: GuiObject? = nil
local deathmatchPop: UIScale? = nil
local logoPop: UIScale? = nil
local sides: { { image: GuiObject, home: UDim2, from: UDim2 } } = {}
local shownMatch: number? = nil

local function play()
	local frame, pop = root, logoPop
	if not frame or not pop then
		return
	end
	frame.Visible = true
	for _, side in sides do
		side.image.Position = side.from
		UiTheme.Tween(side.image, SLIDE_SECONDS, { Position = side.home }, Enum.EasingStyle.Back)
	end
	pop.Scale = 0
	task.delay(LOGO_DELAY, function()
		UiTheme.Tween(pop, LOGO_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
end

local function playDeathmatch()
	local frame, pop = deathmatch, deathmatchPop
	if not frame or not pop then
		return
	end
	frame.Visible = true
	pop.Scale = DEATHMATCH_FROM
	UiTheme.Tween(pop, LOGO_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
end

local function hide()
	if root then
		root.Visible = false
	end
	if deathmatch then
		deathmatch.Visible = false
	end
end

local function onRoundState(data: any)
	if type(data) ~= "table" then
		return
	end
	local inMatch = RoundView.InMatch(data, Players.LocalPlayer.UserId)
	if data.phase ~= "Countdown" or not inMatch then
		hide()
		return
	end
	if data.matchId ~= shownMatch then
		shownMatch = data.matchId
		if data.mode == DEATHMATCH_MODE and deathmatch then
			playDeathmatch()
		else
			play()
		end
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local logo = frame and frame:FindFirstChild("tank_vs_tank_icon")
	local left = frame and frame:FindFirstChild("left_image")
	local right = frame and frame:FindFirstChild("right_image")
	if not frame or not frame:IsA("GuiObject") or not logo or not left or not right then
		warn(`[VersusController] {GUI_NAME}/{ROOT_NAME} is missing a part`)
		return false
	end
	frame.Visible = false
	root = frame
	logoPop = UiTheme.New("UIScale", { Name = "Pop" }, logo)
	local splashGui = ClientReady.WaitForGui(DEATHMATCH_GUI)
	local splash = splashGui and splashGui:FindFirstChild(DEATHMATCH_ROOT)
	if splash and splash:IsA("GuiObject") then
		splash.Visible = false
		deathmatch = splash
		deathmatchPop = UiTheme.New("UIScale", { Name = "Pop" }, splash)
	end
	for _, entry in { { left, -1 }, { right, 1 } } do
		local image = entry[1] :: GuiObject
		local home = image.Position
		table.insert(sides, { image = image, home = home, from = home + UDim2.fromScale(entry[2] :: number, 0) })
	end
	return true
end

function VersusController:Init() end

function VersusController:Start()
	if not bind() then
		return
	end
	janitor:Add(RoundState.OnClientEvent:Connect(onRoundState), "Disconnect")
end

return VersusController
