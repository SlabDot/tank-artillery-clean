--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local WinStreakConfig = require(ReplicatedStorage.Shared.Config.WinStreakConfig)

local StreakSaveOffer = Packet("StreakSaveOffer")
local PromptProduct = Packet("PromptProduct")

local DISPLAY_ORDER = 55
local WINDOW_SIZE = UDim2.fromOffset(420, 220)
-- Shown after the results screen has had its moment.
local SHOW_DELAY = 3

local Colors = UiTheme.Colors

local StreakSaveController = {}

local janitor = Janitor.new()
local backdrop: Frame? = nil
local message: TextLabel? = nil
local offerToken = 0

local function hide()
	offerToken += 1
	if backdrop then
		backdrop.Visible = false
	end
end

local function build()
	local gui = janitor:Add(UiTheme.Screen("StreakSave", DISPLAY_ORDER, false), "Destroy") :: ScreenGui
	local shade = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, Color3.new(0, 0, 0), "Backdrop")
	shade.BackgroundTransparency = 0.45
	shade.Active = true
	shade.Visible = false
	local window = UiTheme.Card(shade, WINDOW_SIZE, UDim2.fromScale(0.5, 0.5), "Window")
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	UiTheme.BindScale(window)
	UiTheme.Label(window, {
		text = "🔥 STREAK LOST",
		size = UDim2.new(1, -24, 0, 40),
		position = UDim2.fromOffset(12, 8),
		textSize = 26,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
	})
	message = UiTheme.Label(window, {
		size = UDim2.new(1, -24, 0, 70),
		position = UDim2.fromOffset(12, 52),
		textSize = 18,
		font = UiTheme.BodyFont,
		wrap = true,
	})
	UiTheme.Button(window, {
		name = "Save",
		text = `SAVE  R$ {Format.Comma(WinStreakConfig.Save.Robux)}`,
		color = Colors.Good,
		size = UDim2.new(0.5, -18, 0, 48),
		position = UDim2.new(0, 12, 1, -60),
		textSize = 18,
		onClick = function()
			PromptProduct:Fire({ kind = "streakSave" })
			hide()
		end,
	})
	UiTheme.Button(window, {
		name = "Skip",
		text = "NO THANKS",
		color = Colors.Neutral,
		size = UDim2.new(0.5, -18, 0, 48),
		position = UDim2.new(0.5, 6, 1, -60),
		textSize = 18,
		onClick = hide,
	})
	backdrop = shade
end

local function onOffer(data: any)
	if type(data) ~= "table" or type(data.streak) ~= "number" or type(data.expiresAt) ~= "number" then
		return
	end
	offerToken += 1
	local token = offerToken
	task.delay(SHOW_DELAY, function()
		local remaining = data.expiresAt - os.time()
		if token ~= offerToken or remaining <= 0 or not backdrop then
			return
		end
		if message then
			message.Text = `Your {data.streak} win streak ended. Save it before it's gone for good!`
		end
		backdrop.Visible = true
		task.delay(remaining, function()
			if token == offerToken then
				hide()
			end
		end)
	end)
end

function StreakSaveController:Init() end

function StreakSaveController:Start()
	build()
	janitor:Add(StreakSaveOffer.OnClientEvent:Connect(onOffer), "Disconnect")
end

return StreakSaveController
