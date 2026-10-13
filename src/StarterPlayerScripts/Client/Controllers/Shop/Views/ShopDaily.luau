--!strict
local Players = game:GetService("Players")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local SubscriptionConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local RewardFly = require("../../Core/Ui/RewardFly")
local UiMotion = require("../../Core/Ui/UiMotion")
local ShopKit = require("./ShopKit")

local ClaimDailyReward = Packet("ClaimDailyReward")

type State = ShopKit.State
type Daily = ShopKit.Daily

local child, setText = ShopKit.Child, ShopKit.SetText

local ShopDaily = {}

local claimPulses: { [GuiObject]: Tween } = {}

local function secondsLeft(state: State, status: Daily): number
	return math.max(0, status.secondsLeft - (os.clock() - state.dailyAt))
end

-- Colours are attributes (on the card, else on `days`) so they can be retuned in Studio.
local function tint(target: Instance?, days: Instance?, key: string)
	if not target or not target:IsA("GuiObject") then
		return
	end
	local color = target:GetAttribute(key)
	if typeof(color) ~= "Color3" and days then
		color = days:GetAttribute(key)
	end
	if typeof(color) ~= "Color3" then
		return
	end
	-- Cards and buttons on art take the colour as a tint; plain frames as their background.
	local art = target :: any
	if (target:IsA("ImageLabel") or target:IsA("ImageButton")) and art.Image ~= "" then
		art.ImageColor3 = color
	else
		art.BackgroundColor3 = color
	end
end

-- A day's reward art: the `Icon_<Keys|item id>` attribute on `days`, else its `Icon_Default`.
local function dayIcon(days: Instance?, day: RewardsConfig.Day): string
	local grant = day.grants[1]
	local key = if grant and grant.kind == "Item" and grant.id then grant.id elseif grant then grant.kind else "Default"
	local own = ImagesConfig.Reward(key)
	if own ~= "" then
		return own
	end
	local art = days and (days:GetAttribute(`Icon_{key}`) or days:GetAttribute("Icon_Default"))
	return if type(art) == "string" then art else ""
end

-- A claimable day's CLAIM swells gently. Its label, not the button: the button's own scale is its hover.
local function pulseClaim(label: GuiObject, ready: boolean)
	local pulse = claimPulses[label]
	if ready and not pulse then
		claimPulses[label] = UiMotion.Breathe(label)
	elseif not ready and pulse then
		pulse:Cancel()
		claimPulses[label] = nil
		local scale = label:FindFirstChildOfClass("UIScale")
		if scale then
			scale.Scale = 1
		end
	end
end

local function paintTimer(state: State, status: Daily?)
	local timer = state.scroll:FindFirstChild("timer_text", true)
	if not timer or not timer:IsA("TextLabel") then
		return
	end
	local pill = timer.Parent
	ShopKit.Show(pill, status ~= nil)
	if not status then
		return
	end
	local text = if status.canClaim then "REWARD READY!" else `NEXT IN {Format.ClockLong(secondsLeft(state, status))}`
	timer.Text = text
	setText(pill and pill:FindFirstChild("timer_shadow"), text)
end

function ShopDaily.Card(scroll: Instance, index: number): GuiObject?
	local card = scroll:FindFirstChild(`day_{index}`, true)
	return if card and card:IsA("GuiObject") then card else nil
end

function ShopDaily.Paint(state: State)
	local status = state.daily
	local days = child(state.scroll, "days")
	paintTimer(state, status)
	for index, day in RewardsConfig.Daily.Days do
		local card = ShopDaily.Card(state.scroll, index)
		if not card then
			continue
		end
		setText(child(card, "day_text"), `DAY {index}`)
		setText(child(card, "reward_text"), string.upper(day.text))
		local icon = child(card, "reward_icon")
		if icon and icon:IsA("ImageLabel") then
			icon.Image = dayIcon(days, day)
		end
		local button = child(card, "claim_button")
		local label = button and button:FindFirstChildOfClass("TextLabel")
		local isToday = status ~= nil and status.day == index
		local done = status ~= nil and index <= status.claimed
		local ready = isToday and status ~= nil and status.canClaim
		ShopKit.Show(child(card, "owned_check"), done)
		if icon and icon:IsA("ImageLabel") then
			icon.ImageTransparency = if done then ShopKit.OWNED_FADE else 0
		end
		local text = "LOCKED"
		if ready then
			text = "CLAIM"
		elseif isToday and status then
			text = Format.ClockLong(secondsLeft(state, status))
		elseif done then
			text = "CLAIMED"
		end
		setText(label, string.upper(text))
		tint(card, days, if done then "ClaimedColor" elseif isToday then "TodayColor" else "LockedColor")
		tint(button, days, if ready then "ReadyButtonColor" else "WaitButtonColor")
		ShopKit.Dim(button, not ready)
		if label then
			pulseClaim(label, ready)
		end
	end
end

function ShopDaily.Bind(state: State)
	for index in RewardsConfig.Daily.Days do
		local card = ShopDaily.Card(state.scroll, index)
		if not card then
			continue
		end
		ShopKit.ConnectCard(state, card, child(card, "claim_button"), function()
			local status = state.daily
			if status and status.canClaim and status.day == index then
				ClaimDailyReward:Fire({})
				RewardFly.Claimed(card)
				if SubscriptionConfig.IsLive() and Players.LocalPlayer:GetAttribute("ClubMember") ~= true then
					RewardFly.ClubNudge(card, `+{SubscriptionConfig.DailyMedals} WITH TANK CLUB`)
				end
			end
		end)
	end
end

return ShopDaily
