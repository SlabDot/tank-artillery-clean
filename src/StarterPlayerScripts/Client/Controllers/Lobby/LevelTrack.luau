--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local LevelConfig = require(ReplicatedStorage.Shared.Config.LevelConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local LevelUnlocks = require(ReplicatedStorage.Shared.Util.LevelUnlocks)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local GRID_NAME = "rewards_row"
local SLOT_NAME = "reward_slot"
local NEXT_NAME = "next_card"
-- The bar's mask (UIGradient transparency) turns clear here, so Offset = fill - MASK_EDGE.
local MASK_EDGE = 0.496
local FILL_DELAY = 0.15
local FILL_SECONDS = 0.8
local FALLBACK_REACHED = Color3.fromRGB(255, 206, 64)
local FALLBACK_NEXT = Color3.new(1, 1, 1)
local FALLBACK_LOCKED = Color3.fromRGB(120, 126, 140)
local LOCKED_ICON_FADE = 0.45
local CLAIMED_ICON_FADE = 0.5
-- A claimed card keeps the reached colour, darkened like an owned shop card.
local CLAIMED_SHADE = 0.55
-- A reward waiting to be claimed swells and settles over and over, once the cards have popped in.
local PULSE_SCALE = 1.05
local PULSE_SECONDS = 0.7
local PULSE_DELAY = 0.45
local CLAIM_POP = 1.2
-- A second tap on the same card inside this window is the same claim, still on its way.
local ASK_SECONDS = 1.5

export type Reward = { name: string, image: string }

type Slot = {
	root: GuiObject,
	scale: UIScale?,
	icon: ImageLabel?,
	lock: GuiObject?,
	check: GuiObject?,
	outline: UIStroke?,
	name: TextLabel?,
	nameShadow: TextLabel?,
	level: TextLabel?,
	levelShadow: TextLabel?,
	claim: GuiButton?,
	hit: GuiButton?,
	glow: GuiObject?,
	shown: number,
	waiting: boolean,
}

type NextCard = {
	icon: ImageLabel?,
	name: TextLabel?,
	level: TextLabel?,
	tab: TextLabel?,
	xp: TextLabel?,
	mask: UIGradient?,
}

local LevelTrack = {}

local grid: GuiObject? = nil
local pageText: TextLabel? = nil
local slots: { Slot } = {}
local nextCard: NextCard? = nil
local pulses: { Tween } = {}
local pulseToken = 0
local shownXp = 0
local first = 1
local claimed: Instance? = nil
local onClaim: ((level: number) -> ())? = nil
local asked: { [number]: number } = {}

-- A reached level's reward waits for the player to claim it; pure unlocks (no grants) come with the level.
-- Nothing counts until the claimed marks have arrived, so a joining player never sees every level as waiting.
function LevelTrack.Claimable(level: number, current: number): boolean
	local reward = RewardsConfig.LevelRewards[level]
	if not claimed or level > current or not reward or not reward.grants or #reward.grants == 0 then
		return false
	end
	local mark = claimed and claimed:FindFirstChild(tostring(level))
	return not (mark and mark:IsA("BoolValue") and mark.Value)
end

-- Every claimable level up to `current`, lowest first.
function LevelTrack.Pending(current: number): { number }
	local list = {}
	for level = 1, math.min(current, LevelConfig.MaxLevel) do
		if LevelTrack.Claimable(level, current) then
			table.insert(list, level)
		end
	end
	return list
end

-- `folder` is PlayerData.ClaimedLevelRewards; `claim` asks the server for one level's reward.
function LevelTrack.SetClaims(folder: Instance, claim: (level: number) -> ())
	claimed = folder
	onClaim = claim
end

local function iconAttribute(key: string): string
	local art = grid and (grid:GetAttribute(`Icon_{key}`) or grid:GetAttribute("Icon_Default"))
	return if type(art) == "string" then art else ""
end

local function colorAttribute(key: string, fallback: Color3): Color3
	local color = grid and grid:GetAttribute(key)
	return if typeof(color) == "Color3" then color else fallback
end

local function rewardOf(unlock: LevelUnlocks.Unlock): Reward
	local image = LevelUnlocks.Image(unlock)
	if image == "" then
		image = iconAttribute(if unlock.kind == "Item" and unlock.id then unlock.id else unlock.kind)
	end
	return { name = LevelUnlocks.Name(unlock), image = image }
end

-- The next level that unlocks something to play with (a weapon, skin, effect or fuel), for the spotlight.
local function nextUnlock(current: number): (number?, Reward?)
	local level, unlock = LevelUnlocks.Next(current)
	return level, if unlock then rewardOf(unlock) else nil
end

-- What reaching `level` gives: the unlock it names first, else its first paid grant.
function LevelTrack.RewardAt(level: number): Reward
	local unlocks = LevelUnlocks.At(level)
	for _, unlock in unlocks do
		if LevelUnlocks.IsPlayable(unlock) then
			return rewardOf(unlock)
		end
	end
	if unlocks[1] then
		return rewardOf(unlocks[1])
	end
	return { name = `Level {level}`, image = iconAttribute("Default") }
end

local function textChild(parent: Instance?, name: string): TextLabel?
	local found = parent and parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

local function guiChild(parent: Instance, name: string): GuiObject?
	local found = parent:FindFirstChild(name)
	return if found and found:IsA("GuiObject") then found else nil
end

local function buttonChild(parent: Instance, name: string): GuiButton?
	local found = parent:FindFirstChild(name)
	return if found and found:IsA("GuiButton") then found else nil
end

local function bindNext(background: Instance)
	local card = background:FindFirstChild(NEXT_NAME)
	if not card then
		return
	end
	local icon = card:FindFirstChild("icon", true)
	local moving = card:FindFirstChild("BarMoving", true)
	nextCard = {
		icon = if icon and icon:IsA("ImageLabel") then icon else nil,
		name = textChild(card, "name"),
		level = textChild(card, "level"),
		tab = textChild(card, "tab_text"),
		xp = textChild(card, "xp_text"),
		mask = moving and moving:FindFirstChildOfClass("UIGradient"),
	}
end

function LevelTrack.Bind(background: Instance)
	bindNext(background)
	local found = background:FindFirstChild(GRID_NAME)
	if not found or not found:IsA("GuiObject") then
		warn(`[LevelTrack] {GRID_NAME} is missing, so the level rewards are not shown`)
		return
	end
	grid = found
	pageText = textChild(background, "page_text")
	local list: { GuiObject } = {}
	for _, child in found:GetChildren() do
		if child.Name == SLOT_NAME and child:IsA("GuiObject") then
			table.insert(list, child)
		end
	end
	table.sort(list, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	for _, slot in list do
		local icon = slot:FindFirstChild("icon")
		local entry: Slot = {
			root = slot,
			scale = slot:FindFirstChildOfClass("UIScale"),
			icon = if icon and icon:IsA("ImageLabel") then icon else nil,
			lock = guiChild(slot, "lock_icon"),
			check = guiChild(slot, "check"),
			outline = slot:FindFirstChildOfClass("UIStroke"),
			name = textChild(slot, "name"),
			nameShadow = textChild(slot, "name_shadow"),
			level = textChild(slot, "level"),
			levelShadow = textChild(slot, "level_shadow"),
			claim = buttonChild(slot, "claim_button"),
			hit = buttonChild(slot, "hit_button"),
			glow = guiChild(slot, "glow"),
			shown = 0,
			waiting = false,
		}
		table.insert(slots, entry)
		local function claim()
			local level = entry.shown
			local last = asked[level]
			if not onClaim or not entry.waiting or (last and os.clock() - last < ASK_SECONDS) then
				return
			end
			asked[level] = os.clock()
			onClaim(level)
		end
		if entry.claim then
			UiMotion.Button(entry.claim)
			entry.claim.Activated:Connect(claim)
		end
		-- The whole card claims too, so the tap target is never just the pill.
		if entry.hit then
			entry.hit.Activated:Connect(claim)
		end
	end
end

local function paintSlot(slot: Slot, level: number, current: number)
	local reward = LevelTrack.RewardAt(level)
	local reached, upNext = level <= current, level == current + 1
	local waiting = LevelTrack.Claimable(level, current)
	local done = reached and not waiting
	slot.shown = level
	slot.waiting = waiting
	local root = slot.root
	if root:IsA("ImageLabel") then
		local reachedColor = colorAttribute("ReachedColor", FALLBACK_REACHED)
		root.ImageColor3 = if done
			then colorAttribute("ClaimedColor", reachedColor:Lerp(Color3.new(0, 0, 0), CLAIMED_SHADE))
			elseif reached then reachedColor
			elseif upNext then colorAttribute("NextColor", FALLBACK_NEXT)
			else colorAttribute("LockedColor", FALLBACK_LOCKED)
	end
	if slot.icon then
		slot.icon.Image = reward.image
		slot.icon.ImageTransparency = if done
			then CLAIMED_ICON_FADE
			elseif reached or upNext then 0
			else LOCKED_ICON_FADE
	end
	if slot.lock then
		slot.lock.Visible = not reached and not upNext
	end
	if slot.check then
		slot.check.Visible = done
	end
	if slot.glow then
		slot.glow.Visible = waiting
	end
	if slot.claim then
		slot.claim.Visible = waiting
	end
	if slot.hit then
		slot.hit.Visible = waiting
	end
	if slot.outline then
		slot.outline.Enabled = waiting
	end
	-- The CLAIM pill takes the name's place on a waiting card.
	for _, label in { slot.name, slot.nameShadow } do
		if label then
			label.Visible = not waiting
			label.Text = string.upper(reward.name)
		end
	end
	for _, label in { slot.level, slot.levelShadow } do
		if label then
			label.Text = `LV {level}`
		end
	end
end

local function stopPulse()
	pulseToken += 1
	for _, playing in pulses do
		playing:Cancel()
	end
	table.clear(pulses)
	for _, slot in slots do
		if slot.scale then
			slot.scale.Scale = 1
		end
	end
end

local function pulseSlot(slot: Slot, delay: number)
	local scale = slot.scale
	if not scale then
		return
	end
	local token = pulseToken
	task.delay(delay, function()
		if pulseToken ~= token then
			return
		end
		local info = TweenInfo.new(PULSE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		local tween = TweenService:Create(scale, info, { Scale = PULSE_SCALE })
		tween:Play()
		table.insert(pulses, tween)
	end)
end

local function fillMask(mask: UIGradient?, fraction: number, animate: boolean)
	if not mask then
		return
	end
	local offset = Vector2.new(math.clamp(fraction, 0, 1) - MASK_EDGE, 0)
	if not animate then
		mask.Offset = offset
		return
	end
	mask.Offset = Vector2.new(-MASK_EDGE, 0)
	task.delay(FILL_DELAY, function()
		local info = TweenInfo.new(FILL_SECONDS, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		TweenService:Create(mask, info, { Offset = offset }):Play()
	end)
end

local function paintNext(xp: number, current: number, animate: boolean)
	local card = nextCard
	if not card then
		return
	end
	local level, reward = nextUnlock(current)
	if card.icon then
		card.icon.Image = if reward then reward.image else iconAttribute("Default")
	end
	if card.name then
		card.name.Text = if reward then string.upper(reward.name) else "ALL UNLOCKED!"
	end
	if card.level then
		card.level.Text = if level then `UNLOCKS AT LEVEL {level}` else `LEVEL {LevelConfig.MaxLevel}`
	end
	if card.tab then
		card.tab.Text = `LV {level or LevelConfig.MaxLevel}`
	end
	local left = if level then math.max(0, PlayerLevel.XpToReach(level) - xp) else 0
	if card.xp then
		card.xp.Text = if level then `{Format.Comma(math.ceil(left))} XP TO GO` else "MAX LEVEL"
	end
	local span = if level then PlayerLevel.XpToReach(level) - PlayerLevel.XpToReach(current) else 0
	fillMask(card.mask, if span > 0 then 1 - left / span else 1, animate)
end

local function paintPage(animate: boolean)
	local current = PlayerLevel.FromXp(shownXp)
	stopPulse()
	for index, slot in slots do
		local level = first + index - 1
		local was = slot.shown == level and slot.waiting
		paintSlot(slot, level, current)
		if slot.waiting then
			pulseSlot(slot, if animate then PULSE_DELAY else 0)
		elseif was then
			UiMotion.Pop(slot.root, CLAIM_POP)
		end
	end
	if pageText then
		pageText.Text = `LEVELS {first} - {math.min(LevelConfig.MaxLevel, first + #slots - 1)}`
	end
	if not animate then
		return
	end
	local cards: { GuiObject } = {}
	for _, slot in slots do
		table.insert(cards, slot.root)
	end
	UiMotion.Stagger(cards)
end

local function lastFirst(): number
	return math.max(1, LevelConfig.MaxLevel - #slots + 1)
end

-- Opens on the page holding the oldest reward still to claim, else the player's next level.
function LevelTrack.Paint(xp: number, animate: boolean)
	if #slots == 0 then
		return
	end
	shownXp = xp
	local current = PlayerLevel.FromXp(xp)
	paintNext(xp, current, animate)
	local focus = LevelTrack.Pending(current)[1] or current + 1
	first = math.clamp(math.floor((focus - 1) / #slots) * #slots + 1, 1, lastFirst())
	paintPage(animate)
end

-- Repaints the page in place after a claim, keeping the page the player is on.
function LevelTrack.Refresh(xp: number)
	if #slots == 0 then
		return
	end
	shownXp = xp
	paintPage(false)
end

-- Pages a whole grid of levels left (-1) or right (1). False at either end.
function LevelTrack.Page(direction: number): boolean
	if #slots == 0 then
		return false
	end
	local target = math.clamp(first + direction * #slots, 1, lastFirst())
	if target == first then
		return false
	end
	first = target
	paintPage(true)
	return true
end

function LevelTrack.Stop()
	stopPulse()
end

return LevelTrack
