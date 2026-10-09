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
local CLAIM_POP = 1.15
local CLAIMED_TINT = Color3.fromRGB(120, 120, 130)
local CLAIMED_ICON_FADE = 0.5
-- The time tab is the card colour this much darker.
local TIME_TAB_SHADE = 0.55
-- Gifts not reached yet sink toward this slate so the ones you can get stand out.
local LOCKED_SLATE = Color3.fromRGB(50, 52, 62)
local LOCKED_SHADE = 0.6
local LOCKED_ICON_TINT = Color3.fromRGB(90, 90, 90)
local LOCKED_TEXT_FADE = 0.3
local COUNTDOWN_COLOR = Color3.fromRGB(255, 214, 64)
local CLAIMED_TEXT = "CLAIMED"
local READY_TEXT = "GIFT READY!"
local DONE_TEXT = "ALL GIFTS CLAIMED!"
local NEXT_TEXT = 'NEXT GIFT IN <font color="#FFD640">%s</font>'
-- More than one medal shows the stack art; the boost gets the `boost_badge` over its medal pile.
local MEDAL_KEY = "Medal"
local MEDALS_KEY = "Medals"
local BOOST_KIND = "CoinBoost"

type GiftState = "Claimed" | "Ready" | "Counting" | "Locked"

type Gift = {
	root: GuiObject,
	tint: Color3,
	button: GuiButton?,
	buttonText: GuiObject?,
	timeTab: ImageLabel?,
	timeText: TextLabel?,
	timeColor: Color3,
	icon: ImageLabel?,
	badge: GuiObject?,
	rewardText: TextLabel?,
	done: GuiObject?,
	lock: GuiObject?,
	breathing: boolean,
}

local GiftsController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local scroll: ScrollingFrame? = nil
local nextText: TextLabel? = nil
local gifts: { Gift } = {}
local status: { [string]: any }? = nil
local statusAt = os.clock()
local asked = false

local function child(parent: Instance?, name: string, className: string): any
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA(className) then found else nil
end

local function secondsLeft(): number
	local left = if status then tonumber(status.secondsLeft) or 0 else 0
	return math.max(0, left - (os.clock() - statusAt))
end

local function waitText(minutes: number): string
	if minutes < 60 then
		return `{minutes} MIN`
	end
	local hours = minutes / 60
	return if hours == math.floor(hours) then `{hours} HR` else string.format("%.1f HR", hours)
end

local function artKey(reward: RewardsConfig.Gift): string?
	local grant = reward.grants[1]
	if not grant then
		return nil
	end
	if grant.kind == "Item" then
		return grant.id
	end
	if grant.kind == "Medals" then
		return if grant.amount > 1 then MEDALS_KEY else MEDAL_KEY
	end
	return grant.kind
end

local function giftTint(gift: Gift, state: GiftState): Color3
	if state == "Claimed" then
		return CLAIMED_TINT
	elseif state == "Locked" then
		return gift.tint:Lerp(LOCKED_SLATE, LOCKED_SHADE)
	end
	return gift.tint
end

local function paintGift(gift: Gift, reward: RewardsConfig.Gift, state: GiftState)
	local claimed, locked, ready = state == "Claimed", state == "Locked", state == "Ready"
	gift.root.Visible = true
	local tint = giftTint(gift, state)
	if gift.root:IsA("ImageLabel") then
		gift.root.ImageColor3 = tint
	end
	if gift.timeTab then
		gift.timeTab.ImageColor3 = tint:Lerp(Color3.new(0, 0, 0), TIME_TAB_SHADE)
	end
	local timeText = gift.timeText
	if timeText then
		local counting = state == "Counting"
		timeText.Text = if counting then Format.Clock(secondsLeft()) else waitText(reward.minutes)
		timeText.TextColor3 = if counting then COUNTDOWN_COLOR else gift.timeColor
	end
	local icon = gift.icon
	local key = artKey(reward)
	local art = icon and key and icon:GetAttribute(key)
	if icon then
		if type(art) == "string" then
			icon.Image = art
		end
		icon.ImageTransparency = if claimed then CLAIMED_ICON_FADE else 0
		icon.ImageColor3 = if locked then LOCKED_ICON_TINT else Color3.new(1, 1, 1)
	end
	if gift.badge then
		gift.badge.Visible = key == BOOST_KIND and not claimed
	end
	if gift.rewardText then
		gift.rewardText.Visible = not ready
		gift.rewardText.Text = if claimed then CLAIMED_TEXT else string.upper(reward.text)
		gift.rewardText.TextTransparency = if locked then LOCKED_TEXT_FADE else 0
	end
	if gift.done then
		gift.done.Visible = claimed
	end
	if gift.lock then
		gift.lock.Visible = locked
	end
	local button = gift.button
	if button then
		button.Visible = ready
		-- The label pulses, not the button: the button's own scale belongs to the hover and press feedback.
		if ready and gift.buttonText and not gift.breathing then
			gift.breathing = true
			UiMotion.Breathe(gift.buttonText)
		end
	end
end

local function paint()
	local data = status
	local current = if data then tonumber(data.index) or 1 else 1
	local completed = data ~= nil and data.completed == true
	local left = secondsLeft()
	local ready = data ~= nil and (data.canClaim == true or left <= 0) and not completed
	for index, gift in gifts do
		local reward = RewardsConfig.Playtime[index]
		if not reward then
			gift.root.Visible = false
			continue
		end
		local state: GiftState = if completed or index < current
			then "Claimed"
			elseif index > current then "Locked"
			elseif ready then "Ready"
			else "Counting"
		paintGift(gift, reward, state)
	end
	if nextText then
		nextText.Text = if completed then DONE_TEXT elseif ready then READY_TEXT else string.format(NEXT_TEXT, Format.Clock(left))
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
	local frame = root
	if not frame then
		return
	end
	frame.Visible = true
	RequestPlaytimeData:Fire({})
	paint()
	local list = scroll
	if list then
		for _, row in list:GetChildren() do
			UiMotion.StaggerChildren(row)
		end
	end
end

local function close()
	if root then
		root.Visible = false
	end
end

local function bindGift(background: Instance, index: number): Gift?
	local card = background:FindFirstChild(`gift_{index}`, true)
	if not card or not card:IsA("GuiObject") then
		return nil
	end
	local button: GuiButton? = child(card, "claim_button", "GuiButton")
	local timeTab: ImageLabel? = child(card, "time_label", "ImageLabel")
	local timeText: TextLabel? = child(timeTab, "time_text", "TextLabel")
	local cardColor = card:GetAttribute("CardColor")
	local authored = if card:IsA("ImageLabel") then card.ImageColor3 else Color3.new(1, 1, 1)
	local gift: Gift = {
		root = card,
		tint = if typeof(cardColor) == "Color3" then cardColor else authored,
		button = button,
		buttonText = child(button, "button_text", "GuiObject"),
		timeTab = timeTab,
		timeText = timeText,
		timeColor = if timeText then timeText.TextColor3 else Color3.new(1, 1, 1),
		icon = child(card, "reward_icon", "ImageLabel"),
		badge = child(card, "boost_badge", "GuiObject"),
		rewardText = child(card, "reward_text", "TextLabel"),
		done = child(card, "done_icon", "GuiObject"),
		lock = child(card, "lock_icon", "GuiObject"),
		breathing = false,
	}
	if button then
		janitor:Add(button.Activated:Connect(function()
			local data = status
			if data and tonumber(data.index) == index and (data.canClaim == true or secondsLeft() <= 0) then
				ClaimPlaytimeReward:Fire({})
			end
		end), "Disconnect")
	end
	return gift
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
	scroll = child(background, "ScrollingFrame", "ScrollingFrame")
	nextText = child(background, "next_text", "TextLabel")
	for index = 1, #RewardsConfig.Playtime do
		local gift = bindGift(background, index)
		if gift then
			gifts[index] = gift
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
			Sfx.Play("Claim")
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
