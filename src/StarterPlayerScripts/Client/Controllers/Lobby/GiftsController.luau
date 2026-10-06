--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local PlaytimeRewardUpdate = Packet("PlaytimeRewardUpdate")
local ClaimPlaytimeReward = Packet("ClaimPlaytimeReward")
local RequestPlaytimeData = Packet("RequestPlaytimeData")

local PANEL_NAME = "TimeRewards"
local GUI_NAME = "LobbyTimeRewards"
local ROOT_NAME = "Time_Rewards"
local DIM = 0.45
local CLAIM_POP = 1.25

type Gift = { root: GuiObject, button: GuiButton?, buttonText: TextLabel?, timeText: TextLabel? }

local GiftsController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local gifts: { Gift } = {}
local status: { [string]: any }? = nil
local statusAt = os.clock()
local asked = false

local function secondsLeft(): number
	local left = if status then tonumber(status.secondsLeft) or 0 else 0
	return math.max(0, left - (os.clock() - statusAt))
end

local function paint()
	local data = status
	local current = if data then tonumber(data.index) or 1 else 1
	local completed = data ~= nil and data.completed == true
	local left = secondsLeft()
	local ready = data ~= nil and (data.canClaim == true or left <= 0) and not completed
	for index, gift in gifts do
		local reward = RewardsConfig.Playtime[index]
		gift.root.Visible = reward ~= nil
		if not reward then
			continue
		end
		local claimed = completed or index < current
		local isNext = not completed and index == current
		if gift.timeText then
			gift.timeText.Text = if isNext and not ready
				then Format.Clock(left)
				else Format.Clock(reward.minutes * 60)
		end
		if gift.buttonText then
			gift.buttonText.Text = if claimed then "CLAIMED" elseif isNext and ready then "CLAIM" else string.upper(reward.text)
		end
		local button = gift.button
		if button then
			local active = isNext and ready
			button.AutoButtonColor = active
			if button:IsA("ImageButton") then
				button.ImageTransparency = if active then 0 else DIM
			end
		end
	end
	if data and not completed and left <= 0 and data.canClaim ~= true and not asked then
		asked = true
		RequestPlaytimeData:Fire({})
	end
end

-- A gift is waiting to be claimed (the lobby HUD shows a dot on REWARDS).
function GiftsController:IsReady(): boolean
	local data = status
	return data ~= nil and data.completed ~= true and (data.canClaim == true or secondsLeft() <= 0)
end

local function open()
	if root then
		root.Visible = true
		RequestPlaytimeData:Fire({})
		paint()
		local scroll = root:FindFirstChild("ScrollingFrame", true)
		if scroll then
			for _, row in scroll:GetChildren() do
				UiMotion.StaggerChildren(row)
			end
		end
	end
end

local function close()
	if root then
		root.Visible = false
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	if not frame or not frame:IsA("GuiObject") or not background then
		warn(`[GiftsController] {GUI_NAME}/{ROOT_NAME} is missing a part`)
		return false
	end
	frame.Visible = false
	root = frame
	for index = 1, #RewardsConfig.Playtime do
		local card = background:FindFirstChild(`gift_{index}`, true)
		if not card or not card:IsA("GuiObject") then
			continue
		end
		local button = card:FindFirstChild("claim_button")
		local timeLabel = card:FindFirstChild("time_label")
		local entry: Gift = {
			root = card,
			button = if button and button:IsA("GuiButton") then button else nil,
			buttonText = button and button:FindFirstChild("button_text") :: any,
			timeText = timeLabel and timeLabel:FindFirstChild("time_text") :: any,
		}
		gifts[index] = entry
		if entry.button then
			janitor:Add(entry.button.Activated:Connect(function()
				local data = status
				if data and tonumber(data.index) == index and (data.canClaim == true or secondsLeft() <= 0) then
					ClaimPlaytimeReward:Fire({})
				end
			end), "Disconnect")
		end
	end
	local closeButton = background:FindFirstChild("close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function GiftsController:Init() end

function GiftsController:Start()
	if not bind() then
		return
	end
	janitor:Add(PlaytimeRewardUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		local previous = if status then tonumber(status.index) else nil
		status = data
		statusAt = os.clock()
		asked = false
		paint()
		local claimed = if previous and tonumber(data.index) and tonumber(data.index) > previous then gifts[previous] else nil
		if claimed and root and root.Visible then
			UiMotion.Pop(claimed.root, CLAIM_POP)
			Sfx.Play("UI_Pop")
		end
	end), "Disconnect")
	local running = true
	janitor:Add(function()
		running = false
	end, true)
	task.spawn(function()
		while running do
			task.wait(1)
			if root and root.Visible then
				paint()
			end
		end
	end)
	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
	})
	RequestPlaytimeData:Fire({})
end

return GiftsController
