--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local DeathmatchBanner = require(script.Parent:WaitForChild("View"):WaitForChild("DeathmatchBanner"))

local RoundState = Packet("RoundState")

local GUI_NAME = "MatchVersus"
local FOCUS_KEY = "Versus"
local ROOT_NAME = "Tank_vs_Tank"
-- Free-for-all opens with the Deathmatch splash instead of the one-on-one Versus art.
local DEATHMATCH_GUI = "MatchDeathmatch"
local DEATHMATCH_ROOT = "Deathmatch"
local DEATHMATCH_MODE = "FFA"
local SLIDE_SECONDS = 0.45
local LOGO_SECONDS = 0.5
local LOGO_DELAY = 0.25
-- Each side's `sheet` is a firing animation, 4 columns by 2 rows, read left to right; the right
-- side's art is mirrored, so its columns run right to left.
local SHEET_COLUMNS = 4
local SHEET_ROWS = 2
local SHEET_FRAME_SECONDS = 0.07
-- The tanks trade shots like turns, left first, until the splash closes.
local TURN_GAP_SECONDS = 0.35
local EXIT_SECONDS = 0.35

local VersusController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local deathmatch: DeathmatchBanner.Banner? = nil
local logoPop: UIScale? = nil
local sides: { { image: GuiObject, home: UDim2, from: UDim2, sheet: GuiObject?, mirrored: boolean } } = {}
local shownMatch: number? = nil
local countdownMatch: number? = nil
local playToken = 0
local showing = false
local exiting = false
local waiting: { () -> () } = {}

local function showFrame(sheet: GuiObject, mirrored: boolean, index: number)
	local column = index % SHEET_COLUMNS
	if mirrored then
		column = SHEET_COLUMNS - 1 - column
	end
	sheet.Position = UDim2.fromScale(-column, -(index // SHEET_COLUMNS))
end

local function shoot(sheet: GuiObject, mirrored: boolean, token: number)
	local frames = SHEET_COLUMNS * SHEET_ROWS
	for index = 0, frames do
		if token ~= playToken then
			return
		end
		showFrame(sheet, mirrored, index % frames)
		task.wait(SHEET_FRAME_SECONDS)
	end
end

local function trade(token: number)
	local turn = 0
	while token == playToken do
		local side = sides[turn % #sides + 1]
		if side and side.sheet then
			shoot(side.sheet, side.mirrored, token)
		end
		turn += 1
		task.wait(TURN_GAP_SECONDS)
	end
end

local function tweenIn(target: Instance, props: { [string]: any }, style: Enum.EasingStyle)
	local info = TweenInfo.new(EXIT_SECONDS, style, Enum.EasingDirection.In)
	TweenService:Create(target, info, props):Play()
end

local function begin()
	showing, exiting = true, false
	UiFocus.Focus(FOCUS_KEY)
end

local function play()
	local frame, pop = root, logoPop
	if not frame or not pop then
		return
	end
	begin()
	frame.Visible = true
	playToken += 1
	local token = playToken
	for _, side in sides do
		side.image.Position = side.from
		if side.sheet then
			showFrame(side.sheet, side.mirrored, 0)
		end
		UiTheme.Tween(side.image, SLIDE_SECONDS, { Position = side.home }, Enum.EasingStyle.Back)
	end
	pop.Scale = 0
	task.delay(LOGO_DELAY, function()
		UiTheme.Tween(pop, LOGO_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		trade(token)
	end)
end

local function playDeathmatch(banner: DeathmatchBanner.Banner)
	begin()
	playToken += 1
	DeathmatchBanner.Play(banner)
end

local function hide()
	playToken += 1
	if root then
		root.Visible = false
	end
	if deathmatch then
		DeathmatchBanner.Hide(deathmatch)
	end
	if not showing then
		return
	end
	showing, exiting = false, false
	local ready = waiting
	waiting = {}
	for _, callback in ready do
		task.spawn(callback)
	end
	UiFocus.Unfocus(FOCUS_KEY)
end

-- The splash plays its exit (tanks drive off, or the Deathmatch rocket launches), then whatever waited on it runs.
local function leave()
	if not showing or exiting then
		return
	end
	exiting = true
	local token = playToken
	local seconds = EXIT_SECONDS
	if deathmatch and deathmatch.root.Visible then
		seconds = DeathmatchBanner.Leave(deathmatch)
	else
		for _, side in sides do
			tweenIn(side.image, { Position = side.from }, Enum.EasingStyle.Back)
		end
		if logoPop then
			tweenIn(logoPop, { Scale = 0 }, Enum.EasingStyle.Back)
		end
	end
	task.delay(seconds, function()
		if playToken == token and exiting then
			hide()
		end
	end)
end

local function onRoundState(data: any)
	if type(data) ~= "table" then
		return
	end
	local inMatch = RoundView.InMatch(data, Players.LocalPlayer.UserId)
	countdownMatch = if data.phase == "Countdown" and inMatch then data.matchId else nil
	if data.phase == "Active" and inMatch then
		leave()
		return
	end
	if data.phase ~= "Countdown" or not inMatch then
		hide()
		return
	end
	if data.matchId == shownMatch then
		return
	end
	shownMatch = data.matchId
	local matchId, mode = data.matchId, data.mode
	-- The arena loads behind the transition doors; the splash plays as they open, not unseen behind them.
	Loader.TransitionController:WhenOpen(function()
		if countdownMatch ~= matchId then
			return
		end
		if mode == DEATHMATCH_MODE and deathmatch then
			playDeathmatch(deathmatch)
		else
			play()
		end
	end)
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
	deathmatch = if splash and splash:IsA("GuiObject") then DeathmatchBanner.Bind(splash) else nil
	if splash and not deathmatch then
		warn(`[VersusController] {DEATHMATCH_GUI}/{DEATHMATCH_ROOT}/Background is missing`)
	end
	if deathmatch then
		DeathmatchBanner.Hide(deathmatch)
	end
	for _, entry in { { left, -1 }, { right, 1 } } do
		local image = entry[1] :: GuiObject
		local home = image.Position
		local direction = entry[2] :: number
		local sheet = image:FindFirstChild("sheet")
		table.insert(sides, {
			image = image,
			home = home,
			from = home + UDim2.fromScale(direction, 0),
			sheet = if sheet and sheet:IsA("GuiObject") then sheet else nil,
			mirrored = direction > 0,
		})
	end
	return true
end

-- Runs `callback` now, or once the match-start splash has finished leaving.
function VersusController:WhenClear(callback: () -> ())
	if not showing then
		callback()
		return
	end
	table.insert(waiting, callback)
end

function VersusController:Init() end

function VersusController:Start()
	if not bind() then
		return
	end
	janitor:Add(RoundState.OnClientEvent:Connect(onRoundState), "Disconnect")
end

return VersusController
