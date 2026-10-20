--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local LevelConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/LevelConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local SubscriptionConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local VipTrackConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/VipTrackConfig")
local FixedPrize = require("@game/ReplicatedStorage/Shared/Util/Data/FixedPrize")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local LevelUnlocks = require("@game/ReplicatedStorage/Shared/Util/Data/LevelUnlocks")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local RewardFly = require("../../Core/Ui/RewardFly")
local UiMotion = require("../../Core/Ui/UiMotion")

-- The road, Pass Royale style: one `column` per level in a sideways `road`, each a gold VIP card over a numbered
-- `node` on the track over the free card. The track fills to the player's level and on towards the next.
local ROAD_NAME = "road"
local COLUMN_NAME = "column"
local SLOT_NAME = "reward_slot"
local VIP_SLOT_NAME = "vip_slot"
local NODE_NAME = "node"
-- Share of the road's visible width one column takes (an attribute on `road`, so Studio can tune how many show).
local COLUMN_ATTRIBUTE = "ColumnFraction"
local DEFAULT_COLUMN = 0.2
local SCROLL_SECONDS = 0.45
-- Columns kept painted either side of the view, so a quick scroll never shows an empty one.
local CULL_MARGIN = 1
local PAGE_COLUMNS = 4
local NODE_PULSE = 1.15
local VIP_ATTRIBUTE = "VipPerksActive"
-- Tank Club members get every free reward twice and a crate on Club levels. The bottom bar's `club_chip` and each
-- card's `club_badge` advertise it; the badge's tap and the chip's JOIN are for non-members only.
local CLUB_ATTRIBUTE = "ClubMember"
local POLICY_ATTRIBUTE = "PaidRandomAllowed"
local NEXT_NAME = "next_card"
-- The bar's mask (UIGradient transparency) turns clear here, so Offset = fill - MASK_EDGE.
local MASK_EDGE = 0.496
local FILL_DELAY = 0.15
local FILL_SECONDS = 0.8
local FALLBACK_REACHED = Color3.fromRGB(255, 206, 64)
local FALLBACK_LOCKED = Color3.fromRGB(120, 126, 140)
-- A free card's colour says how good its prize is; claimed cards darken and ones not reached yet dim. Each colour can
-- be retuned in Studio with a `Tier<Name>` Color3 attribute on the road.
local TIER_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(70, 125, 210),
	Uncommon = Color3.fromRGB(55, 175, 95),
	Rare = Color3.fromRGB(150, 85, 225),
	Epic = Color3.fromRGB(240, 115, 45),
	Legendary = Color3.fromRGB(255, 196, 40),
}
local TIER_RANK: { [string]: number } = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }
-- Every this many levels is a milestone card, gold whatever it holds.
local MILESTONE_EVERY = 10
local BIG_MEDALS = 50
local LOCKED_DIM = 0.4
-- A level with two prizes on a card (the Tank Club's beside the row's own) gets a column this many times wider, its
-- cards stretched to match, and the row's prize moves left to make room.
local WIDE_COLUMN = 1.6
local SPLIT_ICON_SIZE = UDim2.fromScale(0.44, 0.6)
local SPLIT_ICON_POSITION = UDim2.fromScale(0.27, 0.39)
local VIP_SPLIT_ICON_POSITION = UDim2.fromScale(0.27, 0.45)
local SPLIT_CHECK_POSITION = UDim2.fromScale(0.27, 0.45)
local CLUB_CLAIMED_FADE = 0.5
local LOCKED_ICON_FADE = 0.45
local CLAIMED_ICON_FADE = 0.5
-- A claimed card keeps the reached colour, darkened like an owned shop card.
local CLAIMED_SHADE = 0.55
-- A reward waiting to be claimed swells and settles over and over, once the cards have popped in.
-- A waiting card pulses its glow, not its scale: scaling the card would re-fit all its text every frame.
local PULSE_GLOW = 0.55
local PULSE_SECONDS = 0.7
local PULSE_DELAY = 0.45
local CLAIM_POP = 1.2
-- A claimed card's check lands like a stamp: big, then down with a bounce.
local STAMP_POP = 2.2
-- A tapped prize spins once and swells out of its card while the claim is on its way.
local SPIN_SECONDS = 0.55
local SPIN_POP = 1.6
-- Opening the panel deals the cards in one after another, growing from this size.
local DEAL_FROM = 0.55
local DEAL_GAP = 0.04
local DEAL_SECONDS = 0.4
local CLAIM_TEXTS = { "button_text", "button_text_shadow" }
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
	claimTexts: { GuiObject },
	hit: GuiButton?,
	glow: GuiObject?,
	club: GuiObject?,
	clubText: TextLabel?,
	clubHit: GuiButton?,
	-- The Tank Club's second copy of the free prize, sharing the card like the VIP row's club crate.
	double: GuiObject?,
	doubleIcon: ImageLabel?,
	doubleText: TextLabel?,
	iconHome: { size: UDim2, position: UDim2 }?,
	checkHome: UDim2?,
	shown: number,
	waiting: boolean,
}

type VipSlot = {
	root: GuiObject,
	scale: UIScale?,
	icon: ImageLabel?,
	lock: GuiObject?,
	check: GuiObject?,
	tag: GuiObject?,
	name: TextLabel?,
	nameShadow: TextLabel?,
	claim: GuiButton?,
	claimTexts: { GuiObject },
	hit: GuiButton?,
	glow: GuiObject?,
	baseColor: Color3,
	-- On a level with a Tank Club crate the card shows two prizes, Pass Royale style: the VIP one on the left and the
	-- club's (`club_card`) on the right.
	club: GuiObject?,
	clubIcon: ImageLabel?,
	clubText: TextLabel?,
	iconHome: { size: UDim2, position: UDim2 }?,
	shown: number,
	waiting: boolean,
}

type Column = {
	free: Slot,
	vip: VipSlot?,
	node: GuiObject?,
	nodeText: TextLabel?,
	nodePulse: UIScale?,
	nodeGlow: GuiObject?,
	nodeBadge: ImageLabel?,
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

local log = Log.new("LevelTrack")

local road: ScrollingFrame? = nil
local trackFill: GuiObject? = nil
-- The road is pooled: a handful of column views, each showing whichever level sits at its place, re-filled as the
-- road scrolls (a column per level was ten thousand instances to lay out on every open).
type View = { frame: GuiObject, column: Column, level: number? }
local views: { View } = {}
local viewOf: { [number]: View } = {}
local columnCount = 0
local columnWidths: { number } = {}
local columnBlank: GuiObject? = nil
local columnHolder: Instance? = nil
local baseAspects: { free: number?, vip: number? } = {}
local glowBases: { [GuiObject]: number } = {}
-- The column frames in level order, and the level a scroll is heading to (kept shown so the guide can point at it).
-- Where each level's column starts along the road (0-1), with one more entry for the road's end.
local columnStarts: { number } = { 0 }
-- What the road shows (generation 0 until the first paint); a view given a new level paints it from this.
local roadPaint = { xp = 0, generation = 0 }
local paintLater: ((level: number) -> ())? = nil
local pinnedLevel: number? = nil
local slots: { Slot } = {}
local vipSlots: { VipSlot } = {}
local vipButton: GuiObject? = nil
local vipCount: TextLabel? = nil
local clubJoin: GuiObject? = nil
-- The title band's level star and XP bar: the player's level and progress to the next.
local progressLevel: TextLabel? = nil
local progressFill: GuiObject? = nil
local progressText: TextLabel? = nil
local scrollTween: Tween? = nil
local vipClaimed: Instance? = nil
local onVipClaim: ((level: number) -> ())? = nil
local onVipLocked: (() -> ())? = nil
local vipAsked: { [number]: number } = {}
local nextCard: NextCard? = nil
local pulses: { Tween } = {}
local pulseToken = 0
local claimed: Instance? = nil
local onClaim: ((level: number) -> ())? = nil
local asked: { [number]: number } = {}
local swells: { [GuiObject]: Tween } = {}
-- A spinning prize is not excited: the wiggle would take its mid-spin angle as the one to rest at.
local spinning: { [ImageLabel]: boolean } = {}
-- Columns given a level before this clock time (while the opening scroll runs) are dealt in too.
local dealUntil = 0

local function isClubMember(): boolean
	return Players.LocalPlayer:GetAttribute(CLUB_ATTRIBUTE) == true
end

local function clubCrateShown(level: number): string?
	return if SubscriptionConfig.IsLive() then SubscriptionConfig.RoadCrate(level) else nil
end

local function doubleShown(level: number): boolean
	local reward = RewardsConfig.LevelRewards[level]
	return SubscriptionConfig.IsLive()
		and SubscriptionConfig.Showcase(level)
		and reward ~= nil
		and reward.grants ~= nil
		and #reward.grants > 0
end

local function isWide(level: number): boolean
	return doubleShown(level) or clubCrateShown(level) ~= nil
end

-- The level whose column holds `fraction` of the way along the road.
local function levelAt(fraction: number): number
	local total = columnStarts[#columnStarts] or 1
	for level = 1, #columnStarts - 1 do
		if fraction * total < columnStarts[level + 1] then
			return level
		end
	end
	return math.max(1, #columnStarts - 1)
end

local function centreOf(level: number): number
	local last = #columnStarts - 1
	if level > last then
		return 1
	end
	return (columnStarts[level] + columnStarts[level + 1]) / 2 / (columnStarts[#columnStarts] or 1)
end

-- The paid crate a member's claim at `level` also opens (mirrors RewardService.claimLevel).
local function clubCrateFor(level: number): string?
	return if isClubMember() then SubscriptionConfig.RoadCrate(level) else nil
end

-- A reached level's reward waits for the player to claim it; pure unlocks (no grants) come with the level.
-- Nothing counts until the claimed marks have arrived, so a joining player never sees every level as waiting.
function LevelTrack.Claimable(level: number, current: number): boolean
	local reward = RewardsConfig.LevelRewards[level]
	local pays = (reward ~= nil and reward.grants ~= nil and #reward.grants > 0) or clubCrateFor(level) ~= nil
	if not claimed or level > current or not pays then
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

local function player(): Player
	return Players.LocalPlayer
end

function LevelTrack.IsVip(): boolean
	if player():GetAttribute(VIP_ATTRIBUTE) == true then
		return true
	end
	local data = player():FindFirstChild("PlayerData")
	local passes = data and data:FindFirstChild("GamePasses")
	local mark = passes and passes:FindFirstChild("VIP")
	return mark ~= nil and mark:IsA("BoolValue") and mark.Value
end

-- Until the server has answered, random items are shown swapped for Medals: the safer of the two.
local function randomAllowed(): boolean
	return player():GetAttribute(POLICY_ATTRIBUTE) == true
end

function LevelTrack.VipReward(level: number): VipTrackConfig.Reward?
	return VipTrackConfig.RewardAt(level, randomAllowed())
end

-- A reached level's VIP reward still to claim; only for VIP owners, once their claim marks have arrived.
function LevelTrack.VipClaimable(level: number, current: number): boolean
	if not vipClaimed or level > current or not LevelTrack.IsVip() or not LevelTrack.VipReward(level) then
		return false
	end
	local mark = vipClaimed:FindFirstChild(tostring(level))
	return not (mark and mark:IsA("BoolValue") and mark.Value)
end

-- Every VIP reward waiting up to `current`, lowest first; `locked` counts them for a player without VIP instead.
function LevelTrack.VipPending(current: number, locked: boolean?): { number }
	local list = {}
	for level = 1, math.min(current, LevelConfig.MaxLevel) do
		local waiting = if locked
			then LevelTrack.VipReward(level) ~= nil
			else LevelTrack.VipClaimable(level, current)
		if waiting then
			table.insert(list, level)
		end
	end
	return list
end

-- `folder` is PlayerData.ClaimedVipRewards; `claim` asks for one level's VIP reward, `locked` sells VIP.
function LevelTrack.SetVipClaims(folder: Instance, claim: (level: number) -> (), locked: () -> ())
	vipClaimed = folder
	onVipClaim = claim
	onVipLocked = locked
end

local function iconAttribute(key: string): string
	local own = ImagesConfig.Reward(key)
	if own ~= "" then
		return own
	end
	local art = road and (road:GetAttribute(`Icon_{key}`) or road:GetAttribute("Icon_Default"))
	return if type(art) == "string" then art else ""
end

local function colorAttribute(key: string, fallback: Color3): Color3
	local color = road and road:GetAttribute(key)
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

local function claimTextsOf(claim: GuiButton?): { GuiObject }
	local texts = {}
	for _, name in CLAIM_TEXTS do
		local label = claim and guiChild(claim, name)
		if label then
			table.insert(texts, label)
		end
	end
	return texts
end

local function swell(target: GuiObject, on: boolean)
	local playing = swells[target]
	if on and not playing then
		swells[target] = UiMotion.Breathe(target)
	elseif not on and playing then
		playing:Cancel()
		swells[target] = nil
		local scale = target:FindFirstChildOfClass("UIScale")
		if scale then
			scale.Scale = 1
		end
	end
end

-- The tapped prize spins out of its card; if the claim never lands it gets its excitement back.
local function spinOut(icon: ImageLabel?, stillWaiting: () -> boolean)
	if not icon then
		return
	end
	UiMotion.Excite(icon, false)
	UiMotion.Pop(icon, SPIN_POP)
	local rest = icon.Rotation
	local info = TweenInfo.new(SPIN_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	local spin = TweenService:Create(icon, info, { Rotation = rest + 360 })
	spinning[icon] = true
	spin.Completed:Once(function()
		icon.Rotation = rest
		spinning[icon] = nil
	end)
	spin:Play()
	task.delay(ASK_SECONDS, function()
		if stillWaiting() then
			UiMotion.Excite(icon, true)
		end
	end)
end

local function vipArt(reward: VipTrackConfig.Reward): string
	local id = reward.id
	if reward.kind == "Skin" and id then
		return ImagesConfig.Skin(id)
	elseif reward.kind == "Weapon" and id then
		return ImagesConfig.Weapon(id)
	elseif reward.kind == "Explosion" and id then
		return ImagesConfig.Explosion(id)
	end
	return iconAttribute(if reward.kind == "Item" and id then id else "Medals")
end

-- What a Club level's crate is called on its badge, or the fixed prize it pays an account that may not open it.
local function clubBadgeText(crateId: string): string
	if not randomAllowed() then
		local fixed = FixedPrize.Read(player(), crateId)
		return if fixed then `+{fixed.label}` else "+PRIZE"
	end
	local crate = CrateConfig.Crates[crateId]
	local name = if crate then string.gsub(crate.name, "^Premium ", "") else "Crate"
	return `+{string.upper(name)}`
end

-- What a Tank Club member gets on top of this level's free reward.
local function clubExtra(level: number): string
	local reward = RewardsConfig.LevelRewards[level]
	local grants: { RewardsConfig.Grant } = if reward and reward.grants then reward.grants else {}
	local extra = 0
	for _, grant in grants do
		if grant.kind == "Medals" then
			extra += grant.amount * (SubscriptionConfig.LevelRewardTimes - 1)
		end
	end
	return if extra > 0 then `+{extra}` else `x{SubscriptionConfig.LevelRewardTimes}`
end

local function missedClubBonus(level: number): string
	return `{clubExtra(level)} WITH TANK CLUB`
end

local function bindVipSlot(slot: GuiObject): VipSlot
	local icon = slot:FindFirstChild("icon")
	local entry: VipSlot = {
		root = slot,
		scale = slot:FindFirstChildOfClass("UIScale"),
		icon = if icon and icon:IsA("ImageLabel") then icon else nil,
		lock = guiChild(slot, "lock_icon"),
		check = guiChild(slot, "check"),
		tag = guiChild(slot, "vip_tag"),
		name = textChild(slot, "name"),
		nameShadow = textChild(slot, "name_shadow"),
		claim = buttonChild(slot, "claim_button"),
		claimTexts = {},
		hit = buttonChild(slot, "hit_button"),
		glow = guiChild(slot, "glow"),
		baseColor = if slot:IsA("ImageLabel") then slot.ImageColor3 else Color3.new(1, 1, 1),
		club = guiChild(slot, "club_card"),
		clubIcon = nil,
		clubText = nil,
		iconHome = if icon and icon:IsA("ImageLabel") then { size = icon.Size, position = icon.Position } else nil,
		shown = 0,
		waiting = false,
	}
	entry.claimTexts = claimTextsOf(entry.claim)
	local club = entry.club
	local clubHit: GuiButton? = nil
	if club then
		local clubIcon = club:FindFirstChild("icon")
		entry.clubIcon = if clubIcon and clubIcon:IsA("ImageLabel") then clubIcon else nil
		entry.clubText = textChild(club, "club_text")
		clubHit = buttonChild(club, "hit_button")
	end
	table.insert(vipSlots, entry)
	local function press()
		local level = entry.shown
		if not LevelTrack.IsVip() then
			if onVipLocked then
				onVipLocked()
			end
			return
		end
		local last = vipAsked[level]
		if not onVipClaim or not entry.waiting or (last and os.clock() - last < ASK_SECONDS) then
			return
		end
		vipAsked[level] = os.clock()
		onVipClaim(level)
		RewardFly.Claimed(slot)
		spinOut(entry.icon, function()
			return entry.waiting
		end)
	end
	if entry.claim then
		UiMotion.Button(entry.claim)
		entry.claim.Activated:Connect(press)
	end
	-- A non-member's tap on the club's prize sells the club; a member's claims the card like the rest of it.
	if clubHit then
		clubHit.Activated:Connect(function()
			if not isClubMember() and onVipLocked then
				onVipLocked()
			else
				press()
			end
		end)
	end
	if entry.hit then
		entry.hit.Activated:Connect(press)
	end
	return entry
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

local function bindSlot(slot: GuiObject): Slot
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
		claimTexts = {},
		hit = buttonChild(slot, "hit_button"),
		glow = guiChild(slot, "glow"),
		club = guiChild(slot, "club_badge"),
		clubText = nil,
		clubHit = nil,
		double = guiChild(slot, "club_card"),
		doubleIcon = nil,
		doubleText = nil,
		iconHome = if icon and icon:IsA("ImageLabel") then { size = icon.Size, position = icon.Position } else nil,
		checkHome = nil,
		shown = 0,
		waiting = false,
	}
	if entry.check then
		entry.checkHome = entry.check.Position
	end
	entry.claimTexts = claimTextsOf(entry.claim)
	local club = entry.club
	if club then
		entry.clubText = textChild(club, "badge_text")
		entry.clubHit = buttonChild(club, "hit_button")
	end
	local double = entry.double
	if double then
		local doubleIcon = double:FindFirstChild("icon")
		entry.doubleIcon = if doubleIcon and doubleIcon:IsA("ImageLabel") then doubleIcon else nil
		entry.doubleText = textChild(double, "club_text")
	end
	local doubleHit = if double then buttonChild(double, "hit_button") else nil
	table.insert(slots, entry)
	local function claim()
		local level = entry.shown
		local last = asked[level]
		if not onClaim or not entry.waiting or (last and os.clock() - last < ASK_SECONDS) then
			return
		end
		asked[level] = os.clock()
		onClaim(level)
		RewardFly.Claimed(slot)
		spinOut(entry.icon, function()
			return entry.waiting
		end)
		if SubscriptionConfig.IsLive() and not isClubMember() then
			RewardFly.ClubNudge(slot, missedClubBonus(level))
		end
	end
	if entry.clubHit then
		entry.clubHit.Activated:Connect(function()
			if onVipLocked then
				onVipLocked()
			end
		end)
	end
	if entry.claim then
		UiMotion.Button(entry.claim)
		entry.claim.Activated:Connect(claim)
	end
	-- `claim_button` covers the whole card; `hit_button` stays as a fallback for a card authored with a small one.
	if entry.hit then
		entry.hit.Activated:Connect(claim)
	end
	if doubleHit then
		doubleHit.Activated:Connect(function()
			if not isClubMember() and onVipLocked then
				onVipLocked()
			else
				claim()
			end
		end)
	end
	return entry
end

local function bindColumn(column: GuiObject, level: number): Column?
	local free = column:FindFirstChild(SLOT_NAME)
	if not free or not free:IsA("GuiObject") then
		return nil
	end
	local vip = column:FindFirstChild(VIP_SLOT_NAME)
	local node = guiChild(column, NODE_NAME)
	local entry: Column = {
		free = bindSlot(free),
		vip = if vip and vip:IsA("GuiObject") then bindVipSlot(vip) else nil,
		node = node,
		nodeText = textChild(node, "node_text"),
		nodePulse = if node then node:FindFirstChildOfClass("UIScale") else nil,
		nodeGlow = if node then guiChild(node, "node_glow") else nil,
		nodeBadge = nil,
	}
	local badge = node and node:FindFirstChild("badge")
	if badge and badge:IsA("ImageLabel") then
		entry.nodeBadge = badge
	end
	entry.free.shown = level
	if entry.vip then
		entry.vip.shown = level
	end
	return entry
end

-- Stretches a column's cards to its width, so a wide column's two prizes fit on each.
local function fitCards(column: Instance, factor: number)
	for name, base in { [SLOT_NAME] = baseAspects.free, [VIP_SLOT_NAME] = baseAspects.vip } do
		local slot = column:FindFirstChild(name)
		local aspect = slot and slot:FindFirstChildOfClass("UIAspectRatioConstraint")
		if aspect and base then
			aspect.AspectRatio = base * factor
		end
	end
end

local function release(view: View)
	local level = view.level
	if level then
		viewOf[level] = nil
	end
	view.level = nil
	view.frame.Visible = false
	view.column.free.shown = 0
	view.column.free.waiting = false
	if view.column.vip then
		view.column.vip.shown = 0
		view.column.vip.waiting = false
	end
end

local function deal(scale: UIScale?, delay: number)
	if not scale then
		return
	end
	scale.Scale = DEAL_FROM
	task.delay(delay, function()
		TweenService:Create(scale, TweenInfo.new(DEAL_SECONDS, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end)
end

local function dealView(view: View, delay: number)
	deal(view.column.free.scale, delay)
	if view.column.vip then
		deal(view.column.vip.scale, delay)
	end
end

local function newView(): View?
	local blank, holder = columnBlank, columnHolder
	if not blank or not holder then
		return nil
	end
	local frame = blank:Clone()
	frame.AnchorPoint = Vector2.zero
	frame.Visible = false
	frame.Parent = holder
	local column = bindColumn(frame, 0)
	if not column then
		frame:Destroy()
		return nil
	end
	local view: View = { frame = frame, column = column, level = nil }
	table.insert(views, view)
	return view
end

local function assign(view: View, level: number)
	view.level = level
	viewOf[level] = view
	local total = columnStarts[#columnStarts] or 1
	view.frame.Position = UDim2.fromScale(columnStarts[level] / total, 0)
	view.frame.Size = UDim2.fromScale(columnWidths[level] / total, 1)
	view.frame.LayoutOrder = level
	fitCards(view.frame, columnWidths[level])
	view.column.free.shown = level
	if view.column.vip then
		view.column.vip.shown = level
	end
	view.frame.Visible = true
	if paintLater then
		paintLater(level)
	end
	if os.clock() < dealUntil then
		dealView(view, 0)
	end
end

-- Gives the levels in view (plus a margin, and the pinned one) a column view each, re-using views scrolled away.
local function cull()
	local view = road
	if not view or columnCount == 0 then
		return
	end
	local canvas = math.max(1, view.AbsoluteCanvasSize.X)
	local first = math.max(1, levelAt(view.CanvasPosition.X / canvas) - CULL_MARGIN)
	local right = (view.CanvasPosition.X + view.AbsoluteWindowSize.X) / canvas
	local last = math.min(columnCount, levelAt(right) + CULL_MARGIN)
	local pinned = pinnedLevel
	local function wanted(level: number): boolean
		return (level >= first and level <= last) or level == pinned
	end
	local spare: { View } = {}
	for _, shown in views do
		local level = shown.level
		if not level or not wanted(level) then
			if level then
				release(shown)
			end
			table.insert(spare, shown)
		end
	end
	local function place(level: number)
		if viewOf[level] then
			return
		end
		local free = table.remove(spare) or newView()
		if free then
			assign(free, level)
		end
	end
	for level = first, last do
		place(level)
	end
	if pinned and pinned >= 1 and pinned <= columnCount then
		place(pinned)
	end
end

-- The road is laid out from its one authored `column`, copied for every level.
function LevelTrack.Bind(background: Instance)
	bindNext(background)
	local found = background:FindFirstChild(ROAD_NAME)
	local content = found and found:FindFirstChild("content")
	local holder = content and content:FindFirstChild("columns")
	if not found or not found:IsA("ScrollingFrame") or not content or not holder then
		log:WarnOnce(
			`{background.Name}/{ROAD_NAME}`,
			"%s/%s/content/columns is missing; the level rewards are not shown",
			background.Name,
			ROAD_NAME
		)
		return
	end
	road = found
	trackFill = guiChild(content, "track_fill")
	local template: GuiObject? = nil
	for _, child in holder:GetChildren() do
		if child.Name ~= COLUMN_NAME or not child:IsA("GuiObject") then
			continue
		end
		if template then
			child:Destroy()
		else
			template = child
		end
	end
	if not template then
		log:WarnOnce(
			`{background.Name}/{COLUMN_NAME}`,
			"%s/%s/content/columns has no %s template; the level rewards are not shown",
			background.Name,
			ROAD_NAME,
			COLUMN_NAME
		)
		return
	end
	local count = LevelConfig.MaxLevel
	local fraction = found:GetAttribute(COLUMN_ATTRIBUTE)
	local width = if type(fraction) == "number" and fraction > 0 then fraction else DEFAULT_COLUMN
	local total = 0
	for level = 1, count do
		columnWidths[level] = if isWide(level) then WIDE_COLUMN else 1
		total += columnWidths[level]
	end
	columnCount = count
	found.CanvasSize = UDim2.fromScale(total * width, 0)
	columnStarts = { 0 }
	for level = 1, count do
		columnStarts[level + 1] = columnStarts[level] + columnWidths[level]
	end
	-- Views sit at fixed places instead of in a list layout, so each can show any level wherever it lies.
	local layout = holder:FindFirstChildOfClass("UIListLayout")
	if layout then
		layout:Destroy()
	end
	for _, slotName in { SLOT_NAME, VIP_SLOT_NAME } do
		local slot = template:FindFirstChild(slotName)
		local aspect = slot and slot:FindFirstChildOfClass("UIAspectRatioConstraint")
		if aspect and slotName == SLOT_NAME then
			baseAspects.free = aspect.AspectRatio
		elseif aspect then
			baseAspects.vip = aspect.AspectRatio
		end
	end
	columnBlank = template:Clone()
	columnHolder = holder
	template:Destroy()
	found:GetPropertyChangedSignal("CanvasPosition"):Connect(cull)
	found:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(cull)
	cull()
	local button = background:FindFirstChild("vip_button")
	if button and button:IsA("GuiButton") then
		vipButton = button
		vipCount = textChild(button, "count_text")
		button.Activated:Connect(function()
			if onVipLocked then
				onVipLocked()
			end
		end)
	end
	-- The VIP tab at the row's side opens the VIP and Club offer too.
	local header = background:FindFirstChild("vip_header")
	local headerHit = header and header:FindFirstChild("hit_button")
	if headerHit and headerHit:IsA("GuiButton") then
		headerHit.Activated:Connect(function()
			if onVipLocked then
				onVipLocked()
			end
		end)
	end
	local chip = background:FindFirstChild("club_chip", true)
	clubJoin = if chip then guiChild(chip, "join_pill") else nil
	if clubJoin then
		UiMotion.Breathe(clubJoin)
	end
	local clubHit = chip and chip:FindFirstChild("hit_button")
	if clubHit and clubHit:IsA("GuiButton") then
		clubHit.Activated:Connect(function()
			if onVipLocked then
				onVipLocked()
			end
		end)
	end
	local progress = background:FindFirstChild("level_progress")
	if progress then
		progressLevel = textChild(progress, "level_text")
		local bar = progress:FindFirstChild("bar")
		progressFill = if bar then guiChild(bar, "fill") else nil
		progressText = textChild(progress, "xp_text")
	end
end

local function unlockTier(unlock: LevelUnlocks.Unlock): string
	local kind = unlock.kind
	if kind == "Weapon" or kind == "Skin" or kind == "Explosion" then
		return "Epic"
	elseif kind == "Item" then
		return "Rare"
	elseif kind == "Fuel" or kind == "Keys" or (unlock.amount or 0) >= BIG_MEDALS then
		return "Uncommon"
	end
	return "Common"
end

local function tierColor(level: number): Color3
	local tier = "Common"
	if level % MILESTONE_EVERY == 0 then
		tier = "Legendary"
	else
		for _, unlock in LevelUnlocks.At(level) do
			local candidate = unlockTier(unlock)
			if TIER_RANK[candidate] > TIER_RANK[tier] then
				tier = candidate
			end
		end
	end
	local tuned = road and road:GetAttribute(`Tier{tier}`)
	return if typeof(tuned) == "Color3" then tuned else TIER_COLORS[tier]
end

local function paintSlot(slot: Slot, level: number, current: number)
	local reward = LevelTrack.RewardAt(level)
	local reached, upNext = level <= current, level == current + 1
	local waiting = LevelTrack.Claimable(level, current)
	local done = reached and not waiting
	slot.shown = level
	slot.waiting = waiting
	local root = slot.root
	if slot.icon then
		UiMotion.Excite(slot.icon, waiting and not spinning[slot.icon])
		swell(slot.icon, upNext and not waiting)
	end
	if root:IsA("ImageLabel") then
		local shade = if done then CLAIMED_SHADE elseif reached or upNext then 0 else LOCKED_DIM
		root.ImageColor3 = tierColor(level):Lerp(Color3.new(0, 0, 0), shade)
	end
	local iconFade = if done then CLAIMED_ICON_FADE elseif reached or upNext then 0 else LOCKED_ICON_FADE
	local doubled = doubleShown(level)
	if slot.icon then
		IconArt.Apply(slot.icon, reward.image)
		slot.icon.ImageTransparency = iconFade
		local home = slot.iconHome
		if home then
			slot.icon.Size = if doubled then SPLIT_ICON_SIZE else home.size
			slot.icon.Position = if doubled then SPLIT_ICON_POSITION else home.position
		end
	end
	if slot.double then
		slot.double.Visible = doubled
	end
	if doubled and slot.doubleIcon then
		IconArt.Apply(slot.doubleIcon, reward.image)
		slot.doubleIcon.ImageTransparency = if isClubMember() then iconFade else 0
	end
	if doubled and slot.doubleText then
		slot.doubleText.Text = clubExtra(level)
	end
	if slot.lock then
		slot.lock.Visible = not reached and not upNext
	end
	if slot.check then
		slot.check.Visible = done
		local home = slot.checkHome
		if home then
			slot.check.Position = if doubled then SPLIT_CHECK_POSITION else home
		end
	end
	if slot.glow then
		slot.glow.Visible = waiting
	end
	if slot.claim then
		slot.claim.Visible = waiting
	end
	for _, label in slot.claimTexts do
		swell(label, waiting)
	end
	if slot.hit then
		slot.hit.Visible = waiting
	end
	if slot.outline then
		slot.outline.Enabled = waiting
	end
	local crate = SubscriptionConfig.RoadCrate(level)
	local member = isClubMember()
	-- The club's crate shows on the VIP card above now (two prizes on one card); the free card no longer badges it.
	if slot.club then
		slot.club.Visible = false
	end
	if slot.clubText and crate then
		slot.clubText.Text = clubBadgeText(crate)
	end
	if slot.clubHit then
		slot.clubHit.Visible = not member
	end
	-- CLAIM! takes the name's place on a waiting card.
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

local function paintVipSlot(slot: VipSlot, level: number, current: number)
	local reward = LevelTrack.VipReward(level)
	local vip = LevelTrack.IsVip()
	local reached = level <= current
	local waiting = LevelTrack.VipClaimable(level, current)
	local done = vip and reached and not waiting
	slot.shown = level
	slot.waiting = waiting
	slot.root.Visible = reward ~= nil
	if slot.icon then
		UiMotion.Excite(slot.icon, waiting and reward ~= nil and not spinning[slot.icon])
	end
	if not reward then
		return
	end
	-- The VIP row always shows its prizes at full strength (they sell VIP); only a claimed one darkens. Its lock is a
	-- corner badge, not a cover.
	if slot.root:IsA("ImageLabel") then
		slot.root.ImageColor3 = slot.baseColor:Lerp(Color3.new(0, 0, 0), if done then CLAIMED_SHADE else 0)
	end
	local crate = clubCrateShown(level)
	if slot.icon then
		IconArt.Apply(slot.icon, vipArt(reward))
		slot.icon.ImageTransparency = if done then CLAIMED_ICON_FADE else 0
		local home = slot.iconHome
		if home then
			slot.icon.Size = if crate then SPLIT_ICON_SIZE else home.size
			slot.icon.Position = if crate then VIP_SPLIT_ICON_POSITION else home.position
		end
	end
	if slot.club then
		slot.club.Visible = crate ~= nil
	end
	if crate and slot.clubIcon then
		slot.clubIcon.Image = ImagesConfig.Crate(crate)
		slot.clubIcon.ImageTransparency = if isClubMember() and level <= current and done then CLUB_CLAIMED_FADE else 0
	end
	if crate and slot.clubText then
		slot.clubText.Text = clubBadgeText(crate)
	end
	if slot.lock then
		slot.lock.Visible = not vip or not reached
	end
	if slot.tag then
		slot.tag.Visible = not vip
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
	for _, label in slot.claimTexts do
		swell(label, waiting)
	end
	-- Without VIP the whole card sells it; with VIP it claims.
	if slot.hit then
		slot.hit.Visible = waiting or not vip
	end
	for _, label in { slot.name, slot.nameShadow } do
		if label then
			label.Visible = not waiting
			label.Text = string.upper(reward.text)
		end
	end
end

local function stopPulse()
	pulseToken += 1
	for _, playing in pulses do
		playing:Cancel()
	end
	table.clear(pulses)
	for glow, base in glowBases do
		if glow:IsA("ImageLabel") then
			glow.ImageTransparency = base
		end
	end
	for _, view in views do
		if view.column.nodePulse then
			view.column.nodePulse.Scale = 1
		end
	end
end

local function pulseSlot(slot: Slot | VipSlot, delay: number)
	local glow = slot.glow
	if not glow or not glow:IsA("ImageLabel") then
		return
	end
	local base = glowBases[glow]
	if not base then
		base = glow.ImageTransparency
		glowBases[glow] = base
	end
	local token = pulseToken
	task.delay(delay, function()
		if pulseToken ~= token then
			return
		end
		glow.ImageTransparency = base
		local info = TweenInfo.new(PULSE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
		-- A newer tween on the same property replaces this one, so a re-used card never pulses twice.
		local tween = TweenService:Create(glow, info, { ImageTransparency = math.min(1, base + PULSE_GLOW) })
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
		IconArt.Apply(card.icon, if reward then reward.image else iconAttribute("Default"))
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

-- Reached nodes are gold and the player's own one pulses in a glow; the rest wait in grey.
local function paintNode(column: Column, level: number, current: number)
	local badge = column.nodeBadge
	if badge then
		badge.ImageColor3 = if level <= current
			then colorAttribute("NodeReached", FALLBACK_REACHED)
			else colorAttribute("NodeLocked", FALLBACK_LOCKED)
	end
	if column.nodeText then
		column.nodeText.Text = tostring(level)
	end
	if column.nodeGlow then
		column.nodeGlow.Visible = level == current
	end
	local pulse = column.nodePulse
	if pulse then
		-- A re-used node that was the player's keeps pulsing until a newer tween replaces its one.
		local mine = level == current
		local info = if mine
			then TweenInfo.new(PULSE_SECONDS, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
			else TweenInfo.new(0)
		local tween = TweenService:Create(pulse, info, { Scale = if mine then NODE_PULSE else 1 })
		tween:Play()
		table.insert(pulses, tween)
	end
end

-- How far along the road the track is lit: to the player's node, then on by the share of the next level earned.
local function trackFraction(xp: number, current: number): number
	if current < 1 then
		return 0
	end
	local here = PlayerLevel.XpToReach(current)
	local span = PlayerLevel.XpToReach(current + 1) - here
	local earned = if span > 0 and current < LevelConfig.MaxLevel then math.clamp((xp - here) / span, 0, 1) else 0
	local from = centreOf(current)
	return math.clamp(from + (centreOf(current + 1) - from) * earned, 0, 1)
end

local function paintProgress(xp: number, current: number, animate: boolean)
	if progressLevel then
		progressLevel.Text = tostring(current)
	end
	local here = PlayerLevel.XpToReach(current)
	local span = PlayerLevel.XpToReach(current + 1) - here
	local maxed = current >= LevelConfig.MaxLevel or span <= 0
	local earned = if maxed then 0 else math.clamp(xp - here, 0, span)
	if progressText then
		progressText.Text = if maxed then "MAX LEVEL" else `{Format.Comma(math.floor(earned))} / {Format.Comma(span)} XP`
	end
	local fill = progressFill
	if not fill then
		return
	end
	local goal = UDim2.new(if maxed then 1 else earned / span, 0, fill.Size.Y.Scale, fill.Size.Y.Offset)
	if animate then
		fill.Size = UDim2.new(0, 0, goal.Y.Scale, goal.Y.Offset)
		TweenService:Create(fill, TweenInfo.new(FILL_SECONDS, Enum.EasingStyle.Quart), { Size = goal }):Play()
	else
		fill.Size = goal
	end
end

local function paintTrack(xp: number, current: number, animate: boolean)
	local fill = trackFill
	if not fill then
		return
	end
	local goal = UDim2.new(trackFraction(xp, current), 0, fill.Size.Y.Scale, fill.Size.Y.Offset)
	if not animate then
		fill.Size = goal
		return
	end
	fill.Size = UDim2.new(0, 0, goal.Y.Scale, goal.Y.Offset)
	task.delay(FILL_DELAY, function()
		TweenService:Create(fill, TweenInfo.new(FILL_SECONDS * 1.5, Enum.EasingStyle.Quart), { Size = goal }):Play()
	end)
end

-- UNLOCK VIP shows only to players without it, counting the gold rewards their level has already reached.
local function paintVipButton(current: number)
	local button = vipButton
	if button then
		button.Visible = not LevelTrack.IsVip()
	end
	if vipCount then
		local waiting = #LevelTrack.VipPending(current, true)
		vipCount.Text = if waiting > 0 then `{waiting} REWARDS WAITING` else "A REWARD EVERY LEVEL"
	end
	if clubJoin then
		clubJoin.Visible = SubscriptionConfig.IsLive() and not isClubMember()
	end
end

local function stamp(check: GuiObject?)
	if check and check.Visible then
		UiMotion.Pop(check, STAMP_POP)
	end
end

local function paintColumn(level: number, animate: boolean)
	local view = viewOf[level]
	if not view or roadPaint.generation == 0 then
		return
	end
	local column = view.column
	local current = PlayerLevel.FromXp(roadPaint.xp)
	local free = column.free
	local was = free.waiting
	paintSlot(free, level, current)
	if free.waiting then
		pulseSlot(free, if animate then PULSE_DELAY else 0)
	elseif was then
		UiMotion.Pop(free.root, CLAIM_POP)
		stamp(free.check)
	end
	local vip = column.vip
	if vip then
		local vipWas = vip.waiting
		paintVipSlot(vip, level, current)
		if vip.waiting then
			pulseSlot(vip, if animate then PULSE_DELAY else 0)
		elseif vipWas then
			UiMotion.Pop(vip.root, CLAIM_POP)
			stamp(vip.check)
		end
	end
	paintNode(column, level, current)
end

paintLater = function(level: number)
	paintColumn(level, false)
end

local function paintRoad(xp: number, animate: boolean)
	local current = PlayerLevel.FromXp(xp)
	stopPulse()
	roadPaint.xp = xp
	roadPaint.generation += 1
	for _, view in views do
		local level = view.level
		if level then
			paintColumn(level, animate)
		end
	end
	paintTrack(xp, current, animate)
	paintProgress(xp, current, animate)
	paintVipButton(current)
end

-- Scrolls so `level`'s column sits in the middle of the road.
local function scrollTo(level: number, animate: boolean)
	local view = road
	if not view or columnCount == 0 then
		return
	end
	pinnedLevel = level
	cull()
	local canvas = view.AbsoluteCanvasSize.X
	local width = view.AbsoluteWindowSize.X
	local x = math.clamp(centreOf(level) * canvas - width / 2, 0, math.max(0, canvas - width))
	if scrollTween then
		scrollTween:Cancel()
	end
	if not animate then
		view.CanvasPosition = Vector2.new(x, 0)
		return
	end
	local tween = TweenService:Create(view, TweenInfo.new(SCROLL_SECONDS, Enum.EasingStyle.Quart), {
		CanvasPosition = Vector2.new(x, 0),
	})
	scrollTween = tween
	tween:Play()
end

-- Opens on the oldest reward still to claim on either row, else on the player's next level.
function LevelTrack.Paint(xp: number, animate: boolean)
	if columnCount == 0 then
		return
	end
	local current = PlayerLevel.FromXp(xp)
	paintNext(xp, current, animate)
	paintRoad(xp, animate)
	local free, vip = LevelTrack.Pending(current)[1], LevelTrack.VipPending(current)[1]
	local focus = if free and vip then math.min(free, vip) else free or vip or current + 1
	scrollTo(math.clamp(focus, 1, columnCount), animate)
	if not animate then
		return
	end
	dealUntil = os.clock() + SCROLL_SECONDS
	local shown: { View } = {}
	for _, view in views do
		if view.level then
			table.insert(shown, view)
		end
	end
	table.sort(shown, function(a, b)
		return (a.level or 0) < (b.level or 0)
	end)
	for index, view in shown do
		dealView(view, (index - 1) * DEAL_GAP)
	end
end

-- Repaints in place after a claim, keeping the road where the player has scrolled it.
function LevelTrack.Refresh(xp: number)
	if columnCount == 0 then
		return
	end
	paintRoad(xp, false)
end

-- The CLAIM button on `level`'s free reward while it is showing, so the lobby guide can point at it.
function LevelTrack.ClaimButton(level: number): GuiObject?
	for _, slot in slots do
		local claim = slot.claim
		if slot.shown == level and claim and claim.Visible then
			return claim
		end
	end
	return nil
end

-- Scrolls the road a few levels left (-1) or right (1), for the arrows and a gamepad's bumpers. False at either end.
function LevelTrack.Page(direction: number): boolean
	local view = road
	if not view or columnCount == 0 then
		return false
	end
	local width = view.AbsoluteWindowSize.X
	local at = view.CanvasPosition.X + width / 2
	local level = levelAt(at / math.max(1, view.AbsoluteCanvasSize.X)) + direction * PAGE_COLUMNS
	local before = view.CanvasPosition.X
	scrollTo(math.clamp(level, 1, columnCount), true)
	local maxX = math.max(0, view.AbsoluteCanvasSize.X - width)
	return not ((direction < 0 and before <= 0) or (direction > 0 and before >= maxX - 1))
end

function LevelTrack.Stop()
	stopPulse()
	for target in swells do
		swell(target, false)
	end
end

return LevelTrack
