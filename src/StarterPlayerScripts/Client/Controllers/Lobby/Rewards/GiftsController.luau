--!strict

local TweenService = game:GetService("TweenService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local LobbyPanels = require("../LobbyPanels")
local RewardFly = require("../../Core/Ui/RewardFly")
local UiMotion = require("../../Core/Ui/UiMotion")

local PlaytimeRewardUpdate = Packet("PlaytimeRewardUpdate")
local ClaimPlaytimeReward = Packet("ClaimPlaytimeReward")
local RequestPlaytimeData = Packet("RequestPlaytimeData")

local PANEL_NAME = "TimeRewards"
local GUI_NAME = "LobbyTimeRewards"
local ROOT_NAME = "Time_Rewards"
local CLAIM_POP = 1.15
local SCROLL_SECONDS = 0.45
-- Claimed cards go grey like a completed quest.
local CLAIMED_TINT = Color3.fromRGB(120, 120, 130)
local CLAIMED_TEXT_COLOR = Color3.fromRGB(175, 178, 188)
-- A gift's name is in its tier's gradient (RewardsConfig `tier`); claimed, it goes to the grey Common one.
local CLAIMED_STYLE = "Common"
local CLAIMED_ICON_FADE = 0.5
-- The time tab is the card colour this much darker.
local TIME_TAB_SHADE = 0.55
-- Gifts not reached yet sink toward this slate so the ones you can get stand out.
local LOCKED_SLATE = Color3.fromRGB(50, 52, 62)
local LOCKED_SHADE = 0.6
local LOCKED_ICON_TINT = Color3.fromRGB(90, 90, 90)
local LOCKED_TEXT_FADE = 0.3
local CLAIM_COLOR = Color3.fromRGB(29, 255, 93)
local DISABLED_COLOR = Color3.fromRGB(90, 96, 112)
local CLAIM_TEXT = "CLAIM"
local CLAIMED_TEXT = "CLAIMED"
local LOCKED_TEXT = "LOCKED"
local HOUR = 3600
local READY_TEXT = "GIFT READY!"
local READY_MANY_TEXT = "%d GIFTS READY!"
local DONE_TEXT = "ALL GIFTS CLAIMED!"
-- After a press, further presses wait for the server's reply (or this long, if it never comes), so a double tap
-- can't fly two rewards or open the gift after the one claimed.
local CLAIM_LOCK_SECONDS = 2
local NEXT_TEXT = 'NEXT GIFT IN <font color="#5AB4FF">%s</font>'
-- More than one medal shows the stack art; the boost gets the `boost_badge` over its medal pile.
local MEDAL_KEY = "Medal"
local MEDALS_KEY = "Medals"
local BOOST_KIND = "CoinBoost"

-- "Queued" is reached but behind earlier unclaimed gifts; pressing it opens it along with the ones before it.
type GiftState = "Claimed" | "Ready" | "Queued" | "Counting" | "Locked"

type Gift = {
	root: GuiObject,
	tint: Color3,
	button: GuiButton?,
	buttonText: TextLabel?,
	buttonShadow: TextLabel?,
	hit: GuiButton?,
	glow: GuiObject?,
	timeTab: ImageLabel?,
	timeText: TextLabel?,
	icon: ImageLabel?,
	badge: GuiObject?,
	rewardText: TextLabel?,
	rewardShadow: TextLabel?,
	lock: GuiObject?,
	breaths: { Tween },
}

local GiftsController = {}

local log = Log.new("GiftsController")

local janitor = Janitor.new()
local root: GuiObject? = nil
local scroll: ScrollingFrame? = nil
local nextText: TextLabel? = nil
local gifts: { Gift } = {}
local status: { [string]: any }? = nil
local claimLockedUntil = 0
local statusAt = os.clock()
local asked = false

local function child(parent: Instance?, name: string, className: string): any
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA(className) then found else nil
end

-- Seconds played this session, counted on from the server's last word.
local function played(): number
	local elapsed = if status then tonumber(status.elapsed) or 0 else 0
	return elapsed + (os.clock() - statusAt)
end

local function reached(index: number): boolean
	local reward = RewardsConfig.Playtime[index]
	return reward ~= nil and played() >= reward.minutes * 60
end

local function currentIndex(): number
	return if status then tonumber(status.index) or 1 else 1
end

-- Gifts reached and not yet claimed, opened one press at a time from the first.
local function readyCount(): number
	if not status or status.completed == true then
		return 0
	end
	local count = 0
	local index = currentIndex()
	while reached(index) do
		count += 1
		index += 1
	end
	return count
end

-- Until the first gift not reached yet comes in.
local function secondsLeft(): number
	local index = currentIndex() + readyCount()
	local reward = RewardsConfig.Playtime[index]
	return if reward then math.max(0, reward.minutes * 60 - played()) else 0
end

local function countdown(seconds: number): string
	return if seconds >= HOUR then Format.ClockLong(seconds) else Format.Clock(seconds)
end

local function setText(label: TextLabel?, shadow: TextLabel?, text: string, visible: boolean)
	for _, item in { label, shadow } do
		if item then
			item.Text = text
			item.Visible = visible
		end
	end
end

local function waitText(minutes: number): string
	if minutes < 60 then
		return `{minutes} MIN`
	end
	local hours, rest = minutes // 60, minutes % 60
	return if rest == 0 then `{hours} HR` else `{hours}H {rest}M`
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

-- The label and its shadow swell together while the gift is ready; the button's own scale belongs to the press.
local function breathe(gift: Gift, on: boolean)
	if on == (#gift.breaths > 0) then
		return
	end
	for _, tween in gift.breaths do
		tween:Cancel()
	end
	table.clear(gift.breaths)
	for _, label in { gift.buttonText, gift.buttonShadow } do
		if not label then
			continue
		end
		if on then
			table.insert(gift.breaths, UiMotion.Breathe(label))
		else
			local scale = label:FindFirstChildOfClass("UIScale")
			if scale then
				scale.Scale = 1
			end
		end
	end
end

local function paintGift(gift: Gift, reward: RewardsConfig.Gift, state: GiftState)
	local claimed, locked = state == "Claimed", state == "Locked"
	local ready = state == "Ready" or state == "Queued"
	gift.root.Visible = true
	local tint = giftTint(gift, state)
	if gift.root:IsA("ImageLabel") then
		gift.root.ImageColor3 = tint
	end
	if gift.timeTab then
		gift.timeTab.ImageColor3 = tint:Lerp(Color3.new(0, 0, 0), TIME_TAB_SHADE)
	end
	if gift.timeText then
		gift.timeText.Text = waitText(reward.minutes)
	end
	local icon = gift.icon
	if icon then
		UiMotion.Excite(icon, ready)
	end
	local key = artKey(reward)
	local own = if key then ImagesConfig.Reward(key) else ""
	local art = if own ~= "" then own elseif icon and key then icon:GetAttribute(key) else nil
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
	setText(gift.rewardText, gift.rewardShadow, string.upper(reward.text), true)
	for _, label in { gift.rewardText, gift.rewardShadow } do
		if label then
			label.TextTransparency = if locked then LOCKED_TEXT_FADE else 0
		end
	end
	local rewardText = gift.rewardText
	if rewardText then
		if reward.tier then
			TextStyle.Apply(rewardText, if claimed then CLAIMED_STYLE else reward.tier)
		end
		rewardText.TextColor3 = if claimed then CLAIMED_TEXT_COLOR else Color3.new(1, 1, 1)
	end
	if gift.glow then
		gift.glow.Visible = ready
	end
	if gift.lock then
		gift.lock.Visible = locked
	end
	if gift.hit then
		gift.hit.Visible = ready
	end
	-- Every card ends in the same pill: CLAIM, the countdown to the gift being earned, LOCKED or CLAIMED.
	local button = gift.button
	if button then
		button.Visible = true
		button.Interactable = ready
		button.Selectable = ready
		if button:IsA("ImageButton") then
			button.ImageColor3 = if ready then CLAIM_COLOR else DISABLED_COLOR
		end
		local label = if ready then CLAIM_TEXT
			elseif claimed then CLAIMED_TEXT
			elseif locked then LOCKED_TEXT
			else countdown(secondsLeft())
		setText(gift.buttonText, gift.buttonShadow, label, true)
		breathe(gift, ready)
	end
end

local function paint()
	local data = status
	local current = currentIndex()
	local completed = data ~= nil and data.completed == true
	local readyNow = readyCount()
	local counting = current + readyNow
	local left = secondsLeft()
	for index, gift in gifts do
		local reward = RewardsConfig.Playtime[index]
		if not reward then
			gift.root.Visible = false
			continue
		end
		local state: GiftState = if completed or index < current
			then "Claimed"
			elseif index == current and index < counting then "Ready"
			elseif index < counting then "Queued"
			elseif index == counting then "Counting"
			else "Locked"
		paintGift(gift, reward, state)
	end
	if nextText then
		nextText.Text = if completed then DONE_TEXT
			elseif readyNow > 1 then string.format(READY_MANY_TEXT, readyNow)
			elseif readyNow == 1 then READY_TEXT
			else string.format(NEXT_TEXT, countdown(left))
	end
	if data and not completed and readyNow > 0 and data.canClaim ~= true and not asked then
		asked = true
		RequestPlaytimeData:Fire({})
	end
end

-- A gift is waiting to be claimed (the lobby HUD shows a dot on REWARDS).
function GiftsController:IsReady(): boolean
	return readyCount() > 0
end

-- How many gifts are waiting (the count on the REWARDS badge).
function GiftsController:ReadyCount(): number
	return readyCount()
end

-- Opens scrolled so the row holding the gift being earned is at the top: rows already claimed slide away and the
-- rows still to come show under it.
local function showCurrent(list: ScrollingFrame)
	local gift = gifts[math.min(currentIndex(), #gifts)]
	local row = gift and gift.root.Parent
	if not row or not row:IsA("GuiObject") then
		return
	end
	local padding = list:FindFirstChildOfClass("UIPadding")
	local inset = if padding then padding.PaddingTop.Offset else 0
	local top = row.AbsolutePosition.Y - list.AbsolutePosition.Y + list.CanvasPosition.Y - inset
	local bottom = math.max(0, list.AbsoluteCanvasSize.Y - list.AbsoluteWindowSize.Y)
	local target = Vector2.new(0, math.clamp(top, 0, bottom))
	list.CanvasPosition = Vector2.zero
	TweenService:Create(list, TweenInfo.new(SCROLL_SECONDS, Enum.EasingStyle.Quint), { CanvasPosition = target }):Play()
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
		task.defer(showCurrent, list)
	end
end

local function close()
	if root then
		root.Visible = false
	end
end

-- The rows are sized by width, which automatic canvas sizing ignores, so the canvas follows the layout.
local function fitCanvas(list: ScrollingFrame?)
	local layout = list and list:FindFirstChildOfClass("UIListLayout")
	if not list or not layout then
		return
	end
	local padding = list:FindFirstChildOfClass("UIPadding")
	local function fit()
		local edges = if padding then padding.PaddingTop.Offset + padding.PaddingBottom.Offset else 0
		list.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + edges)
	end
	janitor:Add(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit), "Disconnect")
	fit()
end

-- Opens gift `upTo` and every earned gift before it (gifts are saved in order), each card flying its prize off.
local function claimUpTo(upTo: number)
	local first = currentIndex()
	if upTo < first or not reached(upTo) or os.clock() < claimLockedUntil then
		return
	end
	claimLockedUntil = os.clock() + CLAIM_LOCK_SECONDS
	for index = first, upTo do
		local gift = gifts[index]
		if gift then
			RewardFly.Claimed(gift.root)
		end
	end
	ClaimPlaytimeReward:Fire({ upTo = upTo })
end

local function bindGift(background: Instance, index: number): Gift?
	local card = background:FindFirstChild(`gift_{index}`, true)
	if not card or not card:IsA("GuiObject") then
		return nil
	end
	local button: GuiButton? = child(card, "claim_button", "GuiButton")
	local hit: GuiButton? = child(card, "hit_button", "GuiButton")
	local timeTab: ImageLabel? = child(card, "time_label", "ImageLabel")
	local cardColor = card:GetAttribute("CardColor")
	local authored = if card:IsA("ImageLabel") then card.ImageColor3 else Color3.new(1, 1, 1)
	local gift: Gift = {
		root = card,
		tint = if typeof(cardColor) == "Color3" then cardColor else authored,
		button = button,
		buttonText = child(button, "button_text", "TextLabel"),
		buttonShadow = child(button, "button_text_shadow", "TextLabel"),
		hit = hit,
		glow = child(card, "card_glow", "GuiObject"),
		timeTab = timeTab,
		timeText = child(timeTab, "time_text", "TextLabel"),
		icon = child(card, "reward_icon", "ImageLabel"),
		badge = child(card, "boost_badge", "GuiObject"),
		rewardText = child(card, "reward_text", "TextLabel"),
		rewardShadow = child(card, "reward_text_shadow", "TextLabel"),
		lock = child(card, "lock_icon", "GuiObject"),
		breaths = {},
	}
	local function claim()
		claimUpTo(index)
	end
	for _, target in { button, hit } do
		if target then
			janitor:Add(target.Activated:Connect(claim), "Disconnect")
		end
	end
	return gift
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	if not frame or not frame:IsA("GuiObject") or not background then
		log:WarnOnce(ROOT_NAME, "%s/%s/background is missing; the gifts panel is not bound", GUI_NAME, ROOT_NAME)
		return false
	end
	frame.Visible = false
	root = frame
	scroll = child(background, "ScrollingFrame", "ScrollingFrame")
	fitCanvas(scroll)
	nextText = child(background, "next_text", "TextLabel")
	for index = 1, #RewardsConfig.Playtime do
		local gift = bindGift(background, index)
		if gift then
			gifts[index] = gift
		else
			log:WarnOnce(
				`gift_{index}`,
				"%s/%s has no gift_%d card; that gift is never shown",
				GUI_NAME,
				ROOT_NAME,
				index
			)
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
		claimLockedUntil = 0
		statusAt = os.clock()
		asked = false
		paint()
		local now = tonumber(data.index)
		if previous and now and now > previous and root and root.Visible then
			for index = previous, now - 1 do
				local claimed = gifts[index]
				if claimed then
					UiMotion.Pop(claimed.root, CLAIM_POP)
				end
			end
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
