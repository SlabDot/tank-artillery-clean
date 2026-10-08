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
-- Gifts past the next one sit a little darker so the one being counted down stands out.
local LOCKED_TINT = Color3.fromRGB(205, 205, 215)
local CLAIMED_ICON_FADE = 0.5
local CLAIMED_TEXT = "CLAIMED"
local READY_TEXT = "GIFT READY!"
local DONE_TEXT = "ALL GIFTS CLAIMED!"
local NEXT_TEXT = 'NEXT GIFT IN <font color="#FFD640">%s</font>'
-- More than one medal shows the stack art; the boost gets the `boost_badge` over its medal pile.
local MEDAL_KEY = "Medal"
local MEDALS_KEY = "Medals"
local BOOST_KIND = "CoinBoost"
-- Better gifts tint their rays and name and carry a tag; a plain medal has no tier.
local RARITY_TEXT_BLEND = 0.3
local TIERS: { [string]: { name: string, color: Color3 } } = {
	Rare = { name = "RARE", color = Color3.fromRGB(70, 200, 255) },
	Epic = { name = "EPIC", color = Color3.fromRGB(190, 100, 255) },
	Legendary = { name = "LEGENDARY", color = Color3.fromRGB(255, 205, 50) },
}
local TIER_BY_ART: { [string]: string } = {
	Medals = "Rare",
	CoinBoost = "Rare",
	WeaponCrate = "Rare",
	PickCard = "Epic",
	ExplosionCrate = "Epic",
	CoinGacha = "Epic",
	SkinTicket = "Legendary",
}

type State = "Claimed" | "Ready" | "Counting" | "Locked"

type Gift = {
	root: GuiObject,
	tint: Color3,
	button: GuiButton?,
	buttonText: GuiObject?,
	timeText: TextLabel?,
	icon: ImageLabel?,
	rays: ImageLabel?,
	raysColor: Color3,
	badge: GuiObject?,
	rewardText: TextLabel?,
	rewardColor: Color3,
	rarityText: TextLabel?,
	countdown: TextLabel?,
	done: GuiObject?,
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

local function paintGift(gift: Gift, reward: RewardsConfig.Gift, state: State)
	local claimed = state == "Claimed"
	gift.root.Visible = true
	if gift.root:IsA("ImageLabel") then
		gift.root.ImageColor3 = if claimed then CLAIMED_TINT elseif state == "Locked" then LOCKED_TINT else gift.tint
	end
	if gift.timeText then
		gift.timeText.Text = waitText(reward.minutes)
	end
	if gift.countdown then
		gift.countdown.Visible = state == "Counting"
		gift.countdown.Text = Format.Clock(secondsLeft())
	end
	local key = artKey(reward)
	local icon = gift.icon
	local art = icon and key and icon:GetAttribute(key)
	if icon then
		if type(art) == "string" then
			icon.Image = art
		end
		icon.ImageTransparency = if claimed then CLAIMED_ICON_FADE else 0
	end
	local tier = key and TIERS[TIER_BY_ART[key]]
	if gift.rays then
		gift.rays.ImageColor3 = if tier then tier.color else gift.raysColor
	end
	if gift.rarityText then
		gift.rarityText.Visible = tier ~= nil and not claimed
		if tier then
			gift.rarityText.Text = tier.name
			gift.rarityText.TextColor3 = tier.color
		end
	end
	if gift.badge then
		gift.badge.Visible = key == BOOST_KIND and not claimed
	end
	if gift.rewardText then
		gift.rewardText.Visible = state == "Claimed" or state == "Locked"
		gift.rewardText.Text = if claimed then CLAIMED_TEXT else string.upper(reward.text)
		gift.rewardText.TextColor3 = if tier and not claimed
			then tier.color:Lerp(gift.rewardColor, RARITY_TEXT_BLEND)
			else gift.rewardColor
	end
	if gift.done then
		gift.done.Visible = claimed
	end
	local button = gift.button
	if button then
		button.Visible = state == "Ready"
		-- The label pulses, not the button: the button's own scale belongs to the hover and press feedback.
		if state == "Ready" and gift.buttonText and not gift.breathing then
			gift.breathing = true
			UiMotion.Breathe(gift.buttonText)
		end
	end
end

local function stateOf(index: number, current: number, completed: boolean, ready: boolean): State
	if completed or index < current then
		return "Claimed"
	elseif index > current then
		return "Locked"
	end
	return if ready then "Ready" else "Counting"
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
		paintGift(gift, reward, stateOf(index, current, completed, ready))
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
	local rewardText: TextLabel? = child(card, "reward_text", "TextLabel")
	local rays: ImageLabel? = child(card, "bk_icon", "ImageLabel")
	local gift: Gift = {
		root = card,
		tint = if card:IsA("ImageLabel") then card.ImageColor3 else Color3.new(1, 1, 1),
		button = button,
		buttonText = child(button, "button_text", "GuiObject"),
		timeText = child(card:FindFirstChild("time_label"), "time_text", "TextLabel"),
		icon = child(card, "reward_icon", "ImageLabel"),
		rays = rays,
		raysColor = if rays then rays.ImageColor3 else Color3.new(1, 1, 1),
		badge = child(card, "boost_badge", "GuiObject"),
		rewardText = rewardText,
		rewardColor = if rewardText then rewardText.TextColor3 else Color3.new(1, 1, 1),
		rarityText = child(card, "rarity_text", "TextLabel"),
		countdown = child(card, "countdown_text", "TextLabel"),
		done = child(card, "done_icon", "GuiObject"),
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
