--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local SupplyDropConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/SupplyDropConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiMotion = require("../../Core/Ui/UiMotion")
local RewardFly = require("../../Core/Ui/RewardFly")
local LobbyPace = require("../LobbyPace")

local OpenCrate = Packet("OpenCrate")
local PromptProduct = Packet("PromptProduct")

local GUI_NAME = "LobbyHud"
local CARD_NAME = "supply_drop"
local ATTRIBUTES = {
	"SupplyPrizes",
	"SupplyEarned",
	"SupplyOpened",
	"SupplyPoints",
	"SupplyGoal",
	"SupplyLockedUntil",
	"PaidRandomAllowed",
}
local TICK_SECONDS = 1
local PRESS_GAP = 1
-- The server counts the recharge in whole os.time() seconds, so the client waits this much longer before CLAIM.
local CLOCK_GRACE = 1
local LOCKED_TINT = Color3.fromRGB(95, 95, 115)
local OPENED_FADE = 0.5
local BEST_STROKE = Color3.fromRGB(255, 196, 60)
local LOADING_WAIT = 30
local FILL_SECONDS = 0.8
local READY_POP = 1.15
local MEDAL_POP = 1.3
local PIP_POP = 1.6
local GLOW_SPIN_SECONDS = 8
-- A new set deals in card by card, each growing from this scale.
local DEAL_FROM = 0.2
local DEAL_GAP = 0.15
local RECHARGE_POP = 1.5
local UNLOCK_GAP = 0.12
-- Back in the lobby after a match elsewhere: wait for the HUD to slide in, then the Medals fly in.
local RETURN_DELAY = 1.2
-- A prize the lobby guide opens at once is filled and opened by separate changes; the toast waits for both.
local ANNOUNCE_SETTLE = 1

-- The lobby HUD's Supply Drop (SupplyDropService): the set's three prizes as a fanned deck. The front card (hero) is
-- the prize to claim or the one filling up; the other two sit behind it in set order. Under the deck: Medals toward
-- the prize being filled and one pip per prize filled. A filled hero gets CLAIM! on it (breathing), or SKIP and a
-- recharge clock while the recharge locks it. Gains animate: the gold fill rises, the count ticks up, a new pip pops;
-- a new set deals in; the recharge starts with a jolt and ends with every card bouncing free. Back from a match on
-- another server, the drop shows where it stood and the match's Medals fly into it.
local SupplyDropController = {}

local log = Log.new("SupplyDropController")

type Prize = {
	root: GuiObject,
	icon: ImageLabel?,
	lock: GuiObject?,
	done: GuiObject?,
	glow: GuiObject?,
	tag: GuiObject?,
	stroke: UIStroke?,
	strokeColor: Color3,
	fill: GuiObject?,
}

type Card = {
	hero: Prize,
	backs: { Prize },
	progressText: TextLabel?,
	medal: GuiObject?,
	pips: { GuiObject },
	open: GuiButton?,
	skip: GuiButton?,
	recharge: GuiObject?,
	rechargeText: TextLabel?,
}

type View = {
	prizes: { string },
	earned: number,
	opened: number,
	points: number,
	goal: number,
	lockedUntil: number,
}

local card: Card? = nil
local lastPress = 0
-- Toasts and gain animations wait until the HUD is up, so the values arriving at join don't read as news.
local announcing = false
local wasLocked = false
local lastEarned = 0
local paintQueued = false
-- What the card shows now, so a change can animate from it.
local shown = { front = 0, share = 0, points = 0, earned = 0, ready = false, prizes = "", locked = false }
-- While the lobby-return gain plays, the real state waits so it can arrive with the coins.
local replaying = false
local counter = Instance.new("NumberValue")
local breathing: { Tween } = {}

local function number(name: string): number
	local value = Players.LocalPlayer:GetAttribute(name)
	return if type(value) == "number" then value else 0
end

local function view(): View
	local raw = Players.LocalPlayer:GetAttribute("SupplyPrizes")
	return {
		prizes = if type(raw) == "string" and raw ~= "" then string.split(raw, ",") else {},
		earned = number("SupplyEarned"),
		opened = number("SupplyOpened"),
		points = number("SupplyPoints"),
		goal = number("SupplyGoal"),
		lockedUntil = number("SupplyLockedUntil"),
	}
end

local function secondsLocked(state: View): number
	if state.lockedUntil <= 0 then
		return 0
	end
	return math.max(0, state.lockedUntil + CLOCK_GRACE - Workspace:GetServerTimeNow())
end

local function setText(label: TextLabel?, text: string)
	if label then
		label.Text = text
	end
end

local function show(item: GuiObject?, visible: boolean)
	if item then
		item.Visible = visible
	end
end

local function tween(target: Instance, seconds: number, goal: { [string]: any })
	TweenService:Create(target, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
end

-- The front card: a filled prize waiting to be claimed, else the one being filled.
local function heroIndex(state: View, size: number): number
	if state.earned > state.opened or state.earned >= size then
		return math.min(state.opened + 1, size)
	end
	return state.earned + 1
end

local function fillShare(state: View): number
	return if state.goal > 0 then math.clamp(state.points / state.goal, 0, 1) else 1
end

local function paintPrize(prize: Prize, index: number, state: View, locked: boolean, size: number)
	local id = state.prizes[index]
	local opened = index <= state.opened
	local earned = index <= state.earned
	local filling = index == state.earned + 1
	local shut = not opened and (if earned then locked else not (filling and prize.fill ~= nil))
	prize.root.Visible = id ~= nil
	if prize.icon then
		prize.icon.Image = if id then ImagesConfig.Reward(id) else ""
		prize.icon.ImageTransparency = if opened then OPENED_FADE else 0
		prize.icon.ImageColor3 = if shut then LOCKED_TINT else Color3.new(1, 1, 1)
	end
	show(prize.done, opened)
	show(prize.lock, shut)
	show(prize.glow, earned and not opened and not locked)
	local best = index == size
	show(prize.tag, best)
	if prize.stroke then
		prize.stroke.Color = if best then BEST_STROKE else prize.strokeColor
	end
end

-- The front card's gold rises to `share`; a new front card starts empty so its fill grows in.
local function paintFill(bound: Card, front: number, share: number, animate: boolean)
	local fill = bound.hero.fill
	if not fill then
		return
	end
	if front ~= shown.front then
		fill.Size = UDim2.fromScale(1, 0)
		shown.share = 0
	end
	if animate and share ~= shown.share then
		tween(fill, FILL_SECONDS, { Size = UDim2.fromScale(1, share) })
	else
		fill.Size = UDim2.fromScale(1, share)
	end
	shown.share = share
	shown.front = front
end

local function paintCount(bound: Card, state: View, full: boolean, animate: boolean)
	if full then
		setText(bound.progressText, "ALL FILLED")
		shown.points = 0
		return
	end
	if animate and state.points > shown.points then
		if bound.medal then
			UiMotion.Pop(bound.medal, MEDAL_POP)
		end
		tween(counter, FILL_SECONDS, { Value = state.points })
	else
		counter.Value = state.points
	end
	shown.points = state.points
end

local function paintPips(bound: Card, earned: number, animate: boolean)
	for index, pip in bound.pips do
		local lit = index <= earned
		if lit and not pip.Visible and animate then
			pip.Visible = true
			local holder = pip.Parent
			if holder and holder:IsA("GuiObject") then
				UiMotion.Pop(holder, PIP_POP)
			end
		end
		pip.Visible = lit
	end
end

-- The whole front card is the CLAIM button: its CLAIM! text swells and its prize wiggles while it can be claimed, and
-- the card bounces when a prize first becomes ready.
local function paintReady(bound: Card, ready: boolean, locked: boolean, animate: boolean)
	local claimable = ready and not locked
	if bound.hero.icon then
		UiMotion.Excite(bound.hero.icon, claimable)
	end
	-- Skipping the lock costs Robux for a random prize, which the server refuses where paid random items are not allowed.
	show(bound.skip, ready and locked and Players.LocalPlayer:GetAttribute("PaidRandomAllowed") == true)
	if bound.open then
		local open = bound.open
		if claimable and not open.Visible then
			open.Visible = true
			if animate then
				UiMotion.Pop(open, READY_POP)
				UiMotion.Pop(bound.hero.root, READY_POP)
				Sfx.Play("UI_Pop")
			end
			local label = open:FindFirstChild("button_text")
			local shadow = open:FindFirstChild("button_text_shadow")
			if label and label:IsA("GuiObject") then
				table.insert(breathing, UiMotion.Breathe(label))
				if shadow and shadow:IsA("GuiObject") then
					table.insert(breathing, UiMotion.Breathe(shadow))
				end
			else
				table.insert(breathing, UiMotion.Breathe(open))
			end
		elseif not claimable and open.Visible then
			open.Visible = false
			for _, tween in breathing do
				tween:Cancel()
			end
			table.clear(breathing)
		end
	end
	shown.ready = ready
end

local function dealIn(bound: Card)
	for index, prize in { bound.backs[1], bound.backs[2], bound.hero } do
		task.delay((index - 1) * DEAL_GAP, function()
			UiMotion.Pop(prize.root, DEAL_FROM)
		end)
	end
	Sfx.Play("UI_Pop")
end

local function unlockAll(bound: Card)
	for index, prize in { bound.hero, bound.backs[1], bound.backs[2] } do
		task.delay((index - 1) * UNLOCK_GAP, function()
			UiMotion.Pop(prize.root, READY_POP)
		end)
	end
	Sfx.Play("Claim", 0.5)
end

local function paint(animate: boolean, override: View?)
	local bound = card
	if not bound or (replaying and not override) then
		return
	end
	local state = override or view()
	local size = #SupplyDropConfig.Costs
	local remaining = secondsLocked(state)
	local locked = remaining > 0
	local front = heroIndex(state, size)
	paintPrize(bound.hero, front, state, locked, size)
	local back = 0
	for index = 1, size do
		if index ~= front then
			back += 1
			local prize = bound.backs[back]
			if prize then
				paintPrize(prize, index, state, locked, size)
			end
		end
	end
	local earnedFront = front <= state.earned
	local full = state.earned >= size
	paintFill(bound, front, if earnedFront then 1 else fillShare(state), animate)
	paintCount(bound, state, full, animate)
	paintPips(bound, state.earned, animate)
	paintReady(bound, earnedFront and front > state.opened, locked, animate)
	show(bound.recharge, locked)
	setText(bound.rechargeText, Format.ClockLong(remaining))
	local prizes = table.concat(state.prizes, ",")
	if animate and shown.prizes ~= "" and prizes ~= shown.prizes then
		dealIn(bound)
	end
	if animate and locked and not shown.locked then
		if bound.recharge then
			UiMotion.Pop(bound.recharge, RECHARGE_POP)
		end
		UiMotion.Shake(bound.hero.root)
	elseif animate and not locked and shown.locked then
		unlockAll(bound)
	end
	shown.prizes = prizes
	shown.locked = locked
	shown.earned = state.earned
end

local function notify(text: string, kind: string)
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(text, kind)
	end
end

-- A prize waits on the card and CLAIM would open it now.
local function claimable(state: View): boolean
	return state.earned > state.opened
		and secondsLocked(state) <= 0
		and LobbyPace.IsUnlocked("Supply")
		and Players.LocalPlayer:GetAttribute("InMatch") ~= true
end

-- Toasts for changes the player didn't cause from this card: a prize filled, or the recharge ended; only while there
-- is something to claim.
local function announce()
	if not card then
		return
	end
	local state = view()
	local locked = secondsLocked(state) > 0
	if announcing and wasLocked and not locked and claimable(state) then
		notify("Supply Drop recharged: claim your prizes!", "success")
	end
	if announcing and state.earned > lastEarned then
		task.delay(ANNOUNCE_SETTLE, function()
			if claimable(view()) then
				notify("Supply prize ready to claim!", "success")
			end
		end)
	end
	wasLocked = locked
	lastEarned = state.earned
end

-- How far through the set a state is, in Medals: every filled prize's cost plus the bar.
local function total(earned: number, points: number): number
	local sum = points
	for index = 1, math.min(earned, #SupplyDropConfig.Costs) do
		sum += SupplyDropConfig.Costs[index]
	end
	return sum
end

-- Back from a match on another server: show the drop where it stood, then the match's Medals burst from the middle
-- of the screen into the drop, which then fills up to now (LobbyHudController flies the counter's share).
local function replayGain()
	local bound = card
	local player = Players.LocalPlayer
	local fromEarned, fromPoints = player:GetAttribute("SupplyFromEarned"), player:GetAttribute("SupplyFromPoints")
	if not bound or type(fromEarned) ~= "number" or type(fromPoints) ~= "number" then
		return
	end
	local now = view()
	local gained = total(now.earned, now.points) - total(fromEarned, fromPoints)
	if gained <= 0 or fromEarned > now.earned then
		return
	end
	local from = table.clone(now)
	from.earned, from.points = fromEarned, fromPoints
	from.opened = math.min(now.opened, fromEarned)
	from.goal = SupplyDropConfig.Costs[fromEarned + 1] or 0
	replaying = true
	paint(false, from)
	task.wait(RETURN_DELAY)
	local camera = Workspace.CurrentCamera
	local centre = if camera then camera.ViewportSize / 2 else Vector2.new(400, 300)
	RewardFly.Coins(centre, gained, bound.hero.root, function()
		replaying = false
		lastEarned = from.earned
		paint(true)
		announce()
	end)
end

-- The server sets the attributes one after another; one paint after the last of them sees a whole state.
local function queuePaint()
	if paintQueued then
		return
	end
	paintQueued = true
	task.defer(function()
		paintQueued = false
		announce()
		paint(announcing)
	end)
end

local function press()
	local now = os.clock()
	if now - lastPress < PRESS_GAP then
		return
	end
	lastPress = now
	local state = view()
	local remaining = secondsLocked(state)
	if remaining > 0 then
		notify(`Supply Drop recharges in {Format.ClockLong(remaining)}`, "info")
	elseif state.earned > state.opened then
		Sfx.Play("UI_Pop")
		OpenCrate:Fire({ crateId = SupplyDropConfig.Id, count = 1 })
	end
end

local function skip()
	PromptProduct:Fire({ kind = "supplySkip" })
end

local function guiChild(parent: Instance?, name: string): GuiObject?
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA("GuiObject") then found else nil
end

local function textChild(parent: Instance?, name: string): TextLabel?
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function bindPrize(root: GuiObject?): Prize?
	if not root then
		return nil
	end
	local icon = root:FindFirstChild("icon")
	local stroke = root:FindFirstChildOfClass("UIStroke")
	return {
		root = root,
		icon = if icon and icon:IsA("ImageLabel") then icon else nil,
		lock = guiChild(root, "lock"),
		done = guiChild(root, "done"),
		glow = guiChild(root, "glow"),
		tag = guiChild(root, "tag"),
		stroke = stroke,
		strokeColor = if stroke then stroke.Color else Color3.new(0, 0, 0),
		fill = guiChild(root, "fill"),
	}
end

local function spin(glow: GuiObject?)
	if glow then
		local info = TweenInfo.new(GLOW_SPIN_SECONDS, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1)
		TweenService:Create(glow, info, { Rotation = 360 }):Play()
	end
end

local function bind(gui: Instance)
	local root = gui:FindFirstChild(CARD_NAME, true)
	local hero = bindPrize(guiChild(root, "hero"))
	local back1 = bindPrize(guiChild(root, "back_1"))
	local back2 = bindPrize(guiChild(root, "back_2"))
	if not root or not hero or not back1 or not back2 then
		log:WarnOnce(
			CARD_NAME,
			"%s has no %s with hero, back_1 and back_2 prize cards; the supply drop is not bound",
			GUI_NAME,
			CARD_NAME
		)
		return
	end
	-- back_2 is authored as the BEST card; every card takes the plain outline until it holds the last prize.
	back2.strokeColor = hero.strokeColor
	local progress = root:FindFirstChild("progress")
	local pips: { GuiObject } = {}
	for index = 1, #SupplyDropConfig.Costs do
		local pip = guiChild(progress and progress:FindFirstChild(`pip_{index}`), "on")
		if pip then
			table.insert(pips, pip)
		end
	end
	local open = root:FindFirstChild("open_button")
	local skipButton = root:FindFirstChild("skip_button")
	local recharge = guiChild(root, "recharge")
	local bound: Card = {
		hero = hero,
		backs = { back1, back2 },
		progressText = textChild(progress, "progress_text"),
		medal = guiChild(progress, "medal_icon"),
		pips = pips,
		open = if open and open:IsA("GuiButton") then open else nil,
		skip = if skipButton and skipButton:IsA("GuiButton") then skipButton else nil,
		recharge = recharge,
		rechargeText = textChild(recharge, "time_text"),
	}
	if bound.skip then
		local price = bound.skip:FindFirstChild("button_text")
		if price and price:IsA("TextLabel") then
			price.Text = `SKIP {SupplyDropConfig.SkipRobux}`
		end
		bound.skip.Activated:Connect(skip)
	end
	if bound.open then
		bound.open.Visible = false
		bound.open.Activated:Connect(press)
	end
	for _, prize in { hero, back1, back2 } do
		spin(prize.glow)
	end
	card = bound
	shown.front = 0
	paint(false)
end

-- CLAIM while a prize waits to be opened (the lobby guide rings it).
function SupplyDropController:ClaimButton(): GuiButton?
	local open = card and card.open
	return if open and open.Visible then open else nil
end

function SupplyDropController:Claim()
	press()
end

function SupplyDropController:Init() end

function SupplyDropController:Start()
	counter.Changed:Connect(function(value: number)
		local state = view()
		if card and state.earned < #SupplyDropConfig.Costs then
			setText(card.progressText, `{math.floor(value + 0.5)} / {state.goal}`)
		end
	end)
	ClientReady.BindGui(GUI_NAME, bind)
	local player = Players.LocalPlayer
	for _, name in ATTRIBUTES do
		player:GetAttributeChangedSignal(name):Connect(queuePaint)
	end
	task.spawn(function()
		ClientReady.WaitForLoadingDone(LOADING_WAIT)
		announce()
		announcing = true
		task.spawn(replayGain)
		-- The admin /supply match sets these again to replay a lobby return.
		player:GetAttributeChangedSignal("SupplyFromPoints"):Connect(function()
			if player:GetAttribute("SupplyFromPoints") ~= nil then
				task.spawn(replayGain)
			end
		end)
		while true do
			task.wait(TICK_SECONDS)
			if card then
				announce()
				paint(true)
			end
		end
	end)
end

return SupplyDropController
