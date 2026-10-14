--!strict
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local ItemRarity = require("@game/ReplicatedStorage/Shared/Util/Data/ItemRarity")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local ShopText = require("../../Shop/Views/ShopText")
local RewardFly = require("../../Core/Ui/RewardFly")
local UiMotion = require("../../Core/Ui/UiMotion")
local UiFocus = require("../../Core/Ui/UiFocus")
local InputMode = require("../../Core/System/InputMode")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local LobbyPanels = require("../../Lobby/LobbyPanels")
local RevealPreview = require("./RevealPreview")

local OpenCrate = Packet("OpenCrate")
local CrateResult = Packet("CrateResult")
local StarterClaimed = Packet("StarterClaimed")
local FunnelStep = Packet("FunnelStep")

local GUI_NAME = "LobbyReveal"
local ROOT_NAME = "Reveal"
local FOCUS_KEY = "RewardReveal"
-- Held from a PREVIEW press until the garage opens, so nothing auto-opens into the gap between them.
local PREVIEW_FOCUS_KEY = "RewardRevealPreview"
-- Which Pick Any Card item the cards on screen came from.
local PICK = { current = "PickCard" }
local GACHA_ID = "CoinGacha"
-- Items opened on the wheel; `current` is the one on screen.
local WHEEL = { Ids = { WheelSpin = true, LuckyWheel = true }, current = "WheelSpin" }
-- Level-up unlocks reuse the reveal; this source has no crate, so it skips the tap-to-open and the drop odds.
local LEVEL_UP_ID = "LevelUp"
local MAX_QUEUED = 8

local TIERS = { "Common", "Rare", "Epic", "Legendary" }
-- A reward this likely or less (its share of the roll it came from) reads as that tier.
local RARE_CHANCE = 0.3
local EPIC_CHANCE = 0.12
local LEGENDARY_CHANCE = 0.05
local UNLOCK_KINDS: { [string]: boolean } = { Skin = true, Weapon = true, Explosion = true, Sticker = true, Fuel = true }
-- The TextStyle each tier's name is written in, by TIERS index.
local TIER_TEXT = { "ComicSilver", "ComicBlue", "ComicPurple", "Fire" }
-- Cards of a tier above Common take its colour, a shade darker so their white text stays readable.
local TIER_FACE_SHADE = 0.2

type TierStyle = { sparkles: number, confetti: number, flash: number, shake: number, sound: string, banner: string? }
local TIER_STYLE: { [number]: TierStyle } = {
	{ sparkles = 8, confetti = 0, flash = 0.55, shake = 5, sound = "Success" },
	{ sparkles = 14, confetti = 0, flash = 0.4, shake = 7, sound = "Reveal_Chime", banner = "RARE!" },
	{ sparkles = 22, confetti = 40, flash = 0.25, shake = 10, sound = "Reveal_Chime", banner = "EPIC!" },
	{ sparkles = 30, confetti = 90, flash = 0.05, shake = 16, sound = "Reveal_Jackpot", banner = "LEGENDARY!" },
}

local BACKDROP_TRANSPARENCY = 0.05
local FADE_SECONDS = 0.25
local RAYS_BACK_SPEED = 8
local RAYS_FRONT_SPEED = -14
local GLOW_PULSE = 0.04

local DROP_SECONDS = 0.6
local DROP_FROM = 0.75
local TAPS_TO_OPEN = 3
local AUTO_SECONDS = 6
local BOB_HEIGHT = 0.012
local CLIMAX_SECONDS = 0.55
-- The burst hides its cut under the white flash: up, a beat at white, then the cards are already flying as it fades.
local COVER_IN_SECONDS = 0.08
local COVER_HOLD_SECONDS = 0.06
local COVER_OUT_SECONDS = 0.5
local COVER_STRENGTH = 0.08
local TITLE_DROP = 0.12
local CARD_FLOAT = 4
local HOVER_SCALE = 1.08
local HUB_BREATHE = 0.05
local DIMMED_DISC = Color3.fromRGB(125, 125, 140)
-- The tap that hurried the reveal along must not also collect it.
local COLLECT_GUARD_SECONDS = 0.35
-- Taps spammed through a reveal keep landing after it goes: for this long no crate button under it opens another.
local REOPEN_GUARD_SECONDS = 1
-- A crate asked for but not yet answered blocks another request for at most this long.
local REQUEST_WAIT_SECONDS = 2
local WIN_GLOW = 0.4
local WIN_GLOW_PULSE = 0.15
local PRIZE_FLY_SECONDS = 0.6
local PRIZE_SETTLE = 0.45
local PRIZE_BOB = 0.008
local TEXT_FADE_SECONDS = 0.15
local HERO_TITLE = "YOU GOT!"

local CARD_STEP = 0.2
local CARD_FLY_SECONDS = 0.5
local DEAL_SPIN_DEGREES = 360
local DEAL_SOUND = "Reveal_Spin"
local LAND_SOUND = "Card_Flip"
local COUNT_SECONDS = 0.6
local SHINE_SECONDS = 0.7
local BANNER_DELAY = 0.25
local CLAIM_DELAY = 0.45
local MAX_CARDS = 10

local SPIN_SECONDS = 4.2
local SPIN_TURNS = 6
-- Lands somewhere inside the slice rather than dead centre, so every spin looks a little different.
local SPIN_JITTER = 15
local WINDUP_DEGREES = 20
local WINDUP_SECONDS = 0.3
local POINTER_KICK = 28
local WIN_HOLD_SECONDS = 1.1
local BULB_CHASE_SPEED = 6
local BULB_OFF = Color3.fromRGB(90, 70, 40)
local BULB_ON = Color3.fromRGB(255, 240, 190)

-- Pick-a-card timings and layout, in one table: this file is near Luau's 200-local limit.
local PICK_CARD = {
	Fan = { -7, 0, 7 },
	Lift = 0.07,
	ShakeSeconds = 0.45,
	DealStep = 0.12,
	Swaps = 2,
	SwapSeconds = 0.42,
	SwapGap = 0.08,
	SwapArc = 0.12,
	SwapGrow = 0.12,
	Z = 12,
	ExitSeconds = 0.3,
	FlipSeconds = 0.13,
	OthersFlipDelay = 0.7,
	OthersFlipStep = 0.2,
	OthersDim = Color3.fromRGB(95, 95, 110),
}

-- Starter rolls: each row is a strip of weapon tiles that slides under the needle and stops on its weapon.
-- One table, not locals: this module is near Luau's 200-local limit.
local ROLL = {
	TILES = 40,
	START_INDEX = 3,
	WIN_INDEX = 36,
	TILE_HEIGHT = 0.9,
	TILE_GAP = 0.35,
	-- Stops somewhere on the winning tile rather than dead centre, then eases onto it.
	JITTER = 0.3,
	SECONDS = 3.2,
	STAGGER = 0.45,
	ROW_IN = 0.12,
	ROW_FROM = 0.85,
	LENS = 0.18,
	LAND_BOOST = 0.3,
	BOOST_DECAY = 0.88,
	HOLD_SECONDS = 0.8,
	FADE_SECONDS = 0.3,
	BACKDROP = 0.05,
	SKIP_SECONDS = 0.25,
	SETTLE_SECONDS = 0.3,
	DIM = 0.6,
	-- Five strips tick at once; one shared gap keeps the ratchet from turning into a buzz.
	TICK_GAP = 0.04,
	LOADING_WAIT = 30,
	-- A crate's reel needs at least this many different items to read as a real roll.
	MIN_VARIETY = 6,
}

-- A collected medal card sends this many Medals' worth of coins (about six) into the HUD counter, over this long.
local CLAIM_COIN_MEDALS = 90
local CLAIM_COIN_SECONDS = 1.1
local CONFETTI_COLORS = {
	Color3.fromRGB(255, 90, 120),
	Color3.fromRGB(255, 200, 40),
	Color3.fromRGB(70, 200, 255),
	Color3.fromRGB(120, 230, 110),
	Color3.fromRGB(190, 110, 255),
}

type Parts = {
	root: Frame,
	flash: Frame,
	stage: Frame,
	glow: ImageLabel,
	raysBack: ImageLabel,
	raysFront: ImageLabel,
	title: TextLabel,
	subtitle: TextLabel,
	item: Frame,
	itemScale: UIScale,
	itemGlow: ImageLabel,
	itemIcon: ImageLabel,
	rewards: Frame,
	grid: UIGridLayout,
	cell: Frame,
	picks: Frame,
	wheel: Frame,
	wheelScale: UIScale,
	disc: ImageLabel,
	win: ImageLabel,
	bulbs: { Frame },
	pointer: GuiObject,
	hub: GuiButton,
	hubScale: UIScale,
	hubLabel: TextLabel,
	hubIcon: ImageLabel,
	ring: ImageLabel,
	prize: Frame?,
	fx: Frame,
	sparkle: ImageLabel,
	confetti: Frame,
	coin: ImageLabel,
	collect: TextLabel,
	preview: GuiButton?,
	rolls: Frame?,
	rollRows: { GuiObject },
	rollTile: GuiObject?,
}

local RewardRevealController = {}

local janitor = Janitor.new()
local flow = Janitor.new()
local idle = Janitor.new()
local parts: Parts? = nil
local homes: { [GuiObject]: UDim2 } = {}
local sizes: { [GuiObject]: UDim2 } = {}
local tapHandler: (() -> ())? = nil
local queue: { { [string]: any } } = {}
local showing = false
local quietUntil = 0
local requestedAt = -math.huge
local fast = false
-- The wheel plays its own finish sting, so the tier sound after its prize would only pile on top.
local stingPlayed = false
local claiming = false
local collectAt = math.huge
local pickButtons: { GuiButton } = {}
local pickedIndex: number? = nil
local pickReadyAt = 0
local shownCards: { { face: GuiObject, kind: string } } = {}
local shownSource = ""
-- What each crate of the showing result gave on its own (the rewards merge repeats); the reels roll these.
local shownRolls: { any }? = nil
local previewTarget: RevealPreview.Target? = nil
local pendingPreview: RevealPreview.Target? = nil

local function find(parent: Instance, name: string): any
	return parent:FindFirstChild(name, true)
end

local function attribute(name: string): any
	return if parts then parts.root:GetAttribute(name) else nil
end

local function play(name: string, speed: number?, volume: number?)
	Sfx.Play(name, volume, speed)
end

local function tween(target: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	local playing = TweenService:Create(target, info, goal)
	flow:Add(playing, "Cancel")
	playing:Play()
	return playing
end

local function after(seconds: number, callback: () -> ())
	flow:Add(task.delay(seconds, callback), true)
end

-- Waits that collapse to nothing once the player taps to skip.
local function pause(seconds: number)
	if not fast then
		task.wait(seconds)
	end
end

local function scaleOf(object: GuiObject): UIScale
	local scale = object:FindFirstChildOfClass("UIScale")
	if scale then
		return scale
	end
	local created = Instance.new("UIScale")
	created.Parent = object
	return created
end

local function tierColor(tier: number): Color3
	local color = attribute(`Tier_{TIERS[tier]}`)
	return if typeof(color) == "Color3" then color else Color3.new(1, 1, 1)
end

local function stickerArt(id: string): string
	local sticker = StickerConfig.Get(id)
	return if sticker then sticker.image else ""
end

local function iconFor(reward: { [string]: any }): string
	local kind, id = tostring(reward.kind), tostring(reward.id)
	local art = ""
	-- A duplicate shows the skin, blast or sticker it was, not a pile of Medals: the player sees what they rolled.
	if (kind == "Medals" or kind == "XpBoost") and reward.duplicate == true then
		art = if SkinConfig.Exists(id)
			then ImagesConfig.Skin(id)
			elseif StickerConfig.Get(id) then stickerArt(id)
			else ImagesConfig.Explosion(id)
		if art ~= "" then
			return art
		end
	end
	if kind == "Weapon" or kind == "WeaponXp" then
		art = ImagesConfig.Weapon(id)
	elseif kind == "Skin" then
		art = ImagesConfig.Skin(id)
	elseif kind == "Explosion" then
		art = ImagesConfig.Explosion(id)
	elseif kind == "Sticker" then
		art = stickerArt(id)
	elseif kind == "Item" then
		local item = ImagesConfig.Reward(id)
		art = if item ~= "" then item else tostring(attribute(`Icon_{id}`) or "")
	end
	if art ~= "" then
		return art
	end
	if ImagesConfig.Reward(kind) ~= "" then
		return ImagesConfig.Reward(kind)
	end
	local fallback = attribute(`Icon_{kind}`) or attribute("Icon_Default")
	return if type(fallback) == "string" then fallback else ""
end

local Dupe = {
	HOLD_SECONDS = 0.6,
	SHRINK_SECONDS = 0.25,
	STAMP_ROTATION = -12,
	GREY = Color3.fromRGB(110, 110, 110),
}

-- What a duplicate turned into: the Medals or boost art, not the item's.
function Dupe.payoutIcon(reward: { [string]: any }): string
	local own = ImagesConfig.Reward(tostring(reward.kind))
	if own ~= "" then
		return own
	end
	local art = attribute(`Icon_{reward.kind}`) or attribute("Icon_Default")
	return if type(art) == "string" then art else ""
end

function Dupe.hideStamp(face: Instance)
	local stamp = find(face, "dupe_stamp")
	if stamp and stamp:IsA("GuiObject") then
		stamp.Visible = false
	end
end

local function colorFor(kind: string): Color3
	local color = attribute(`Color_{kind}`) or attribute("Color_Default")
	return if typeof(color) == "Color3" then color else Color3.new(1, 1, 1)
end

-- An item's own rarity (a weapon's, or a skin's, effect's or sticker's tier): the reveal shows it, so a player sees
-- how good what they rolled is. Common to Mythic map onto the four effect tiers.
local Rarity = {
	TIER = { Common = 1, Uncommon = 1, Rare = 2, Epic = 3, Legendary = 4, Mythic = 4 } :: { [string]: number },
	-- How strongly a crate's own colour shows behind it before it opens (0 none, 1 full).
	CRATE_BACKDROP = 0.55,
}

function Rarity.of(reward: { [string]: any }): string?
	-- A duplicate pays Medals or a boost, but still shows the skin, effect or sticker it was.
	local kind = if reward.duplicate == true then "Any" else tostring(reward.kind)
	return ItemRarity.Of(kind, tostring(reward.id))
end

Rarity.rank = ItemRarity.Rank
Rarity.color = ItemRarity.Color

-- The rarest item among `rewards`, if any has a rarity of its own.
function Rarity.top(rewards: { any }): string?
	local best: string? = nil
	for _, reward in rewards do
		local name = if type(reward) == "table" then Rarity.of(reward) else nil
		if name and (best == nil or Rarity.rank(name) > Rarity.rank(best)) then
			best = name
		end
	end
	return best
end

-- The crate's own backdrop colour (a `Crate_<id>` attribute on Reveal), so each crate opens on its own look.
function Rarity.crateColor(sourceId: string): Color3?
	local color = attribute(`Crate_{sourceId}`)
	return if typeof(color) == "Color3" then color else nil
end

local function itemArt(sourceId: string): string
	local own = if ImagesConfig.Reward(sourceId) ~= "" then ImagesConfig.Reward(sourceId) else ImagesConfig.Crate(sourceId)
	if own ~= "" then
		return own
	end
	local art = attribute(`Icon_{sourceId}`)
		or (if CrateConfig.Crates[sourceId] then attribute("Icon_Crate") else nil)
		or attribute("Icon_Default")
	return if type(art) == "string" then art else ""
end

local function rewardLines(reward: { [string]: any }): (string, string)
	local kind, id = tostring(reward.kind), tostring(reward.id)
	local weapon = WeaponConfig.Weapons[id]
	if kind == "Medals" then
		return "", "MEDALS"
	elseif kind == "XpBoost" then
		return `{math.floor((tonumber(reward.amount) or 0) / 60)} MIN`, `{RewardsConfig.XpBoost.Multiplier}X XP BOOST`
	elseif kind == "Keys" then
		return "", "KEYS"
	elseif kind == "WeaponXp" then
		return "", `{string.upper(if weapon then weapon.name else id)} XP`
	elseif kind == "Weapon" then
		return "NEW!", string.upper(if weapon then weapon.name else id)
	elseif kind == "Skin" or kind == "Explosion" then
		return "NEW!", string.upper(ShopText.DropName(id))
	elseif kind == "Sticker" then
		local sticker = StickerConfig.Get(id)
		return "NEW STICKER!", string.upper(if sticker then sticker.name else id)
	elseif kind == "Item" then
		local item = CrateConfig.Items[id]
		return "", string.upper(if item then item.name else id)
	elseif kind == "Fuel" then
		return `+{tonumber(reward.amount) or 0}`, "MAX FUEL"
	end
	return "", string.upper(kind)
end

local function rollChance(rolls: { RewardsConfig.CoinRoll }, amount: number): number?
	local total = 0
	for _, roll in rolls do
		total += roll.weight
	end
	for _, roll in rolls do
		if roll.amount == amount and total > 0 then
			return roll.weight / total
		end
	end
	return nil
end

local function dropsOf(sourceId: string): { CrateConfig.Drop }?
	local item = CrateConfig.Items[sourceId]
	if item and item.opener == "SkinTicket" then
		local crate = CrateConfig.Crates[CrateConfig.SkinTicketCrate]
		return if crate then crate.drops else nil
	end
	if item then
		return item.drops
	end
	local crate = CrateConfig.Crates[sourceId]
	return if crate then crate.drops else nil
end

-- The reward's share of the roll it came from, so the tier always matches the odds the server rolled.
local function rewardChance(sourceId: string, reward: { [string]: any }): number?
	local amount = tonumber(reward.amount) or 0
	local card = RewardsConfig.PickCards[sourceId]
	if card then
		return rollChance(card.Amounts, amount)
	elseif sourceId == GACHA_ID then
		return rollChance(RewardsConfig.CoinGacha, amount)
	end
	local drops = dropsOf(sourceId)
	if not drops then
		return nil
	end
	local total = CrateConfig.TotalWeight(drops)
	for _, drop in drops do
		local same = drop.id == reward.id or (drop.kind == reward.kind and (drop.amount or 1) == amount)
		if same and total > 0 then
			return drop.weight / total
		end
	end
	return nil
end

local function tierOf(sourceId: string, reward: { [string]: any }): number
	local fixed = FirstMatchConfig.RevealTiers[sourceId]
	if fixed then
		return table.find(TIERS, fixed) or 1
	end
	if sourceId == CrateConfig.Starter.id then
		local name = CrateConfig.Starter.revealTiers[tostring(reward.id)]
		return if name then table.find(TIERS, name) or 1 else 1
	end
	local chance = rewardChance(sourceId, reward)
	local tier = 1
	if chance then
		tier = if chance <= LEGENDARY_CHANCE then 4 elseif chance <= EPIC_CHANCE then 3 elseif chance <= RARE_CHANCE then 2 else 1
	end
	local rarity = Rarity.of(reward)
	if rarity then
		tier = Rarity.TIER[rarity] or tier
	elseif UNLOCK_KINDS[tostring(reward.kind)] then
		tier = math.max(tier, 3)
	end
	if reward.duplicate == true then
		tier = math.max(1, tier - 1)
	end
	return tier
end

local function topTier(sourceId: string, rewards: { any }): number
	local tier = 1
	for _, reward in rewards do
		if type(reward) == "table" then
			tier = math.max(tier, tierOf(sourceId, reward))
		end
	end
	return tier
end

local function flash(strength: number)
	local view = parts :: Parts
	view.flash.BackgroundTransparency = strength
	tween(view.flash, 0.45, { BackgroundTransparency = 1 })
end

local function shake(strength: number, seconds: number)
	local stage = (parts :: Parts).stage
	local started = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local left = 1 - (os.clock() - started) / seconds
		if left <= 0 then
			stage.Position = UDim2.new()
			stage.Rotation = 0
			connection:Disconnect()
			return
		end
		local power = strength * left
		stage.Position = UDim2.fromOffset((math.random() * 2 - 1) * power, (math.random() * 2 - 1) * power)
		stage.Rotation = (math.random() * 2 - 1) * power * 0.08
	end)
	flow:Add(connection, "Disconnect")
end

local function toFx(point: Vector2): UDim2
	local fx = (parts :: Parts).fx
	local offset = point - fx.AbsolutePosition
	return UDim2.fromOffset(offset.X, offset.Y)
end

local function centerOf(object: GuiObject): Vector2
	return object.AbsolutePosition + object.AbsoluteSize / 2
end

-- UIStroke keeps its own transparency and thickness, so a text fade or shrink that leaves it behind shows bare
-- outlines; every text fade here moves the outline with the glyphs.
local function textAlpha(root: Instance, transparency: number, seconds: number?)
	local labels: { Instance } = root:GetDescendants()
	table.insert(labels, root)
	for _, label in labels do
		if not label:IsA("TextLabel") then
			continue
		end
		local goal: { [string]: any } = { TextTransparency = transparency }
		for _, child in label:GetChildren() do
			if child:IsA("UIStroke") then
				if seconds then
					tween(child, seconds, { Transparency = transparency })
				else
					child.Transparency = transparency
				end
			end
		end
		if seconds then
			tween(label, seconds, goal)
		else
			for key, value in goal do
				(label :: any)[key] = value
			end
		end
	end
end

local function shockwave(at: Vector2, color: Color3, size: number, seconds: number)
	local view = parts :: Parts
	local ring = view.ring:Clone()
	ring.Position = toFx(at)
	ring.Size = UDim2.fromOffset(size * 0.15, size * 0.15)
	ring.ImageColor3 = color
	ring.ImageTransparency = 0
	ring.Visible = true
	ring.Parent = view.fx
	flow:Add(ring, "Destroy")
	tween(ring, seconds, { Size = UDim2.fromOffset(size, size), ImageTransparency = 1 }, Enum.EasingStyle.Quart)
end

local function sparkles(from: Vector2, count: number, color: Color3, reach: number)
	local view = parts :: Parts
	for _ = 1, count do
		local sparkle = view.sparkle:Clone()
		local size = math.random(26, 64)
		local angle = math.random() * math.pi * 2
		local distance = reach * (0.45 + math.random() * 0.75)
		local target = from + Vector2.new(math.cos(angle), math.sin(angle)) * distance
		sparkle.Size = UDim2.fromOffset(size, size)
		sparkle.Position = toFx(from)
		sparkle.ImageColor3 = color:Lerp(Color3.new(1, 1, 1), math.random() * 0.5)
		sparkle.Rotation = math.random(0, 90)
		sparkle.Visible = true
		sparkle.Parent = view.fx
		flow:Add(sparkle, "Destroy")
		local seconds = 0.5 + math.random() * 0.45
		tween(sparkle, seconds, { Position = toFx(target), Rotation = sparkle.Rotation + math.random(-180, 180) }, Enum.EasingStyle.Quart)
		tween(sparkle, seconds, { ImageTransparency = 1, Size = UDim2.fromOffset(size * 0.3, size * 0.3) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
end

local function twinkle(around: GuiObject, color: Color3, count: number)
	local view = parts :: Parts
	for index = 1, count do
		after(index * 0.12 + math.random() * 0.2, function()
			local box = around.AbsoluteSize
			local point = around.AbsolutePosition + Vector2.new(math.random() * box.X, math.random() * box.Y)
			local sparkle = view.sparkle:Clone()
			sparkle.Size = UDim2.fromOffset(0, 0)
			sparkle.Position = toFx(point)
			sparkle.ImageColor3 = color:Lerp(Color3.new(1, 1, 1), 0.4)
			sparkle.Visible = true
			sparkle.Parent = view.fx
			flow:Add(sparkle, "Destroy")
			local size = math.random(30, 52)
			tween(sparkle, 0.25, { Size = UDim2.fromOffset(size, size) }, Enum.EasingStyle.Back)
			after(0.3, function()
				tween(sparkle, 0.35, { Size = UDim2.fromOffset(0, 0), Rotation = 90 })
			end)
		end)
	end
end

local function confettiRain(count: number)
	local view = parts :: Parts
	local width = view.fx.AbsoluteSize.X
	local height = view.fx.AbsoluteSize.Y
	for index = 1, count do
		after(index * 0.02, function()
			local piece = view.confetti:Clone()
			local x = math.random() * width
			piece.Position = UDim2.fromOffset(x, -20)
			piece.Rotation = math.random(0, 360)
			piece.BackgroundColor3 = CONFETTI_COLORS[math.random(#CONFETTI_COLORS)]
			piece.Size = UDim2.fromOffset(math.random(8, 13), math.random(13, 20))
			piece.Visible = true
			piece.Parent = view.fx
			flow:Add(piece, "Destroy")
			local seconds = 1.6 + math.random() * 1.4
			local drift = (math.random() * 2 - 1) * 160
			tween(piece, seconds, {
				Position = UDim2.fromOffset(x + drift, height + 30),
				Rotation = piece.Rotation + math.random(-540, 540),
			}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end)
	end
end

local function tintBackdrop(color: Color3, visibility: number)
	local view = parts :: Parts
	tween(view.glow, 0.3, { ImageColor3 = color, ImageTransparency = 1 - visibility * 0.7 })
	tween(view.raysBack, 0.3, { ImageColor3 = color, ImageTransparency = 1 - visibility * 0.4 })
	tween(view.raysFront, 0.3, { ImageColor3 = color, ImageTransparency = 1 - visibility * 0.75 })
end

-- "TAP" on a touch screen, "CLICK" with a mouse, "PRESS A" on a gamepad.
local function tapWord(): string
	local mode = InputMode.Get()
	return if mode == "Gamepad" then "PRESS A" elseif mode == "Touch" then "TAP" else "CLICK"
end

-- Tier names and banners in their TextStyle (always text, never a pill); untiered prompts in split gold.
local function paintTier(label: TextLabel, tier: number?)
	TextStyle.Apply(label, if tier then TIER_TEXT[tier] else "ComicGold")
end

local function tagTier(tag: TextLabel, tier: number)
	tag.Text = string.upper(TIERS[tier])
	paintTier(tag, tier)
end

local function showSubtitle(text: string, tier: number?)
	local subtitle = (parts :: Parts).subtitle
	subtitle.Text = text
	paintTier(subtitle, tier)
	subtitle.Visible = true
	UiMotion.Pop(subtitle, 1.3)
end

local function countUp(label: TextLabel, target: number, sound: string)
	if fast or target <= 3 then
		label.Text = `+{Format.Comma(target)}`
		return
	end
	local started = os.clock()
	local shown = -1
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local t = math.min(1, (os.clock() - started) / COUNT_SECONDS)
		if fast then
			t = 1
		end
		local value = math.floor(target * (1 - (1 - t) ^ 3) + 0.5)
		if value ~= shown then
			shown = value
			label.Text = `+{Format.Comma(value)}`
			play(sound, 0.9 + t * 0.5, 0.25)
		end
		if t >= 1 then
			connection:Disconnect()
		end
	end)
	flow:Add(connection, "Disconnect")
end

local function shineSweep(face: GuiObject)
	local shine = find(face, "shine")
	local gradient = shine and shine:FindFirstChildOfClass("UIGradient")
	if not gradient then
		return
	end
	gradient.Offset = Vector2.new(-1, 0)
	tween(gradient, SHINE_SECONDS, { Offset = Vector2.new(1, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
end

-- A duplicate first lands as the item it was; then it is stamped DUPLICATE, the item spins away and its payout pops
-- in with the amount counting up.
function Dupe.convert(face: GuiObject, reward: { [string]: any })
	local icon = find(face, "icon") or find(face, "prize_icon")
	local amountLabel = find(face, "amount_text")
	local nameLabel = find(face, "name_text")
	local stamp = find(face, "dupe_stamp")
	local amount, name = rewardLines(reward)
	after(if fast then 0.1 else Dupe.HOLD_SECONDS, function()
		if stamp and stamp:IsA("TextLabel") then
			TextStyle.Apply(stamp, "Red")
			stamp.Visible = true
			stamp.Rotation = Dupe.STAMP_ROTATION
			UiMotion.Pop(stamp, 1.6)
		end
		play("Pop_Small", 0.7)
		shake(4, 0.15)
		if not (icon and icon:IsA("ImageLabel")) then
			return
		end
		local iconScale = scaleOf(icon)
		tween(icon, Dupe.SHRINK_SECONDS, { ImageColor3 = Dupe.GREY, Rotation = 180 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tween(iconScale, Dupe.SHRINK_SECONDS, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		after(Dupe.SHRINK_SECONDS, function()
			Loader.IconArt.Apply(icon, Dupe.payoutIcon(reward))
			icon.ImageColor3 = Color3.new(1, 1, 1)
			icon.Rotation = 0
			tween(iconScale, Dupe.SHRINK_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
			local center = centerOf(icon)
			local color = colorFor(tostring(reward.kind))
			shockwave(center, color, icon.AbsoluteSize.X * 2.2, 0.45)
			sparkles(center, 8, color, icon.AbsoluteSize.X)
			if nameLabel then
				nameLabel.Text = name
			end
			if amountLabel then
				if amount == "" then
					countUp(amountLabel, tonumber(reward.amount) or 0, "MoneyLand")
				else
					amountLabel.Text = amount
					play("Timer_Tick", 1.2)
				end
				UiMotion.Pop(amountLabel, 1.35)
			end
		end)
	end)
end

local claim: () -> ()

-- No button: once everything is shown, a tap anywhere (A on a gamepad) collects it.
local function showClaim()
	local collect = (parts :: Parts).collect
	collect.Text = `{tapWord()} TO COLLECT`
	collect.Visible = true
	textAlpha(collect, 1)
	textAlpha(collect, 0, 0.3)
	UiMotion.Pop(collect, 1.2)
	collectAt = os.clock() + COLLECT_GUARD_SECONDS
	tapHandler = claim
	local preview = (parts :: Parts).preview
	if preview and previewTarget and RevealPreview.Available() then
		preview.Visible = true
		UiMotion.Pop(preview, 1.15)
	end
end

local function cellSizeFor(count: number): UDim2
	if count <= 1 then
		return UDim2.fromScale(0.3, 1)
	elseif count <= 3 then
		return UDim2.fromScale(0.25, 1)
	elseif count <= 5 then
		return UDim2.fromScale(0.18, 1)
	end
	return UDim2.fromScale(0.16, 1)
end

local function finishCards(tier: number, rarity: string?)
	local style = TIER_STYLE[tier]
	pause(BANNER_DELAY)
	if rarity and rarity ~= "Common" then
		showSubtitle(`{string.upper(rarity)}!`, tier)
		TextStyle.Apply((parts :: Parts).subtitle, rarity)
	elseif style.banner then
		showSubtitle(style.banner, tier)
	end
	if not stingPlayed then
		play(style.sound)
	end
	if tier >= 3 then
		flash(style.flash)
		shake(style.shake * 0.6, 0.35)
	end
	if style.confetti > 0 then
		confettiRain(style.confetti)
	end
	pause(CLAIM_DELAY)
	showClaim()
end

local function swapTitle(text: string)
	local title = (parts :: Parts).title
	local home = homes[title]
	textAlpha(title, 1, TEXT_FADE_SECONDS)
	after(TEXT_FADE_SECONDS, function()
		title.Text = text
		title.Position = home - UDim2.fromScale(0, TITLE_DROP * 0.5)
		tween(title, 0.4, { Position = home }, Enum.EasingStyle.Back)
		textAlpha(title, 0, 0.25)
	end)
end

-- One prize gets the stage to itself: it spins in big from `origin`, then its tag, amount and name appear.
local function heroReveal(prize: Frame, sourceId: string, reward: { [string]: any }, origin: Vector2?)
	local tier = tierOf(sourceId, reward)
	local rarity = Rarity.of(reward)
	local color = if rarity then Rarity.color(rarity) else tierColor(tier)
	local icon = find(prize, "prize_icon") :: ImageLabel
	local glow = find(prize, "prize_glow") :: ImageLabel
	local tag = find(prize, "tier_text") :: TextLabel
	local amountLabel = find(prize, "amount_text") :: TextLabel
	local nameLabel = find(prize, "name_text") :: TextLabel
	local amount, name = rewardLines(reward)
	Loader.IconArt.Apply(icon, iconFor(reward))
	icon.ImageColor3 = Color3.new(1, 1, 1)
	scaleOf(icon).Scale = 1
	glow.ImageColor3 = color
	amountLabel.Text = if amount ~= "" then amount else "+0"
	nameLabel.Text = name
	Dupe.hideStamp(prize)
	if reward.duplicate == true then
		amountLabel.Text = ""
		nameLabel.Text = string.upper(ShopText.DropName(tostring(reward.id)))
	end
	tagTier(tag, tier)
	-- The tier banner under the title already names it; a pill on the prize would only repeat it.
	tag.Visible = false
	textAlpha(prize, 1)
	swapTitle(HERO_TITLE)
	table.clear(shownCards)
	table.insert(shownCards, { face = prize :: GuiObject, kind = tostring(reward.kind) })
	local home = homes[prize]
	local scale = scaleOf(prize)
	prize.Position = home
	prize.Visible = true
	if origin then
		local center = centerOf(prize)
		prize.Position = home + UDim2.fromOffset(origin.X - center.X, origin.Y - center.Y)
	end
	prize.Rotation = -200
	scale.Scale = 0.15
	tween(prize, PRIZE_FLY_SECONDS, { Position = home, Rotation = 0 }, Enum.EasingStyle.Back)
	tween(scale, PRIZE_FLY_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	play("Shell_Whoosh", 1.1, 0.3)
	play("UI_Pop", 1)
	after(PRIZE_SETTLE, function()
		local style = TIER_STYLE[tier]
		local center = centerOf(prize)
		shockwave(center, color, prize.AbsoluteSize.X * 2.8, 0.7)
		sparkles(center, style.sparkles, color, prize.AbsoluteSize.X * 1.2)
		twinkle(prize, color, tier * 2 + 2)
		textAlpha(prize, 0, TEXT_FADE_SECONDS)
		if tag.Visible then
			UiMotion.Pop(tag, 1.4)
		end
		if reward.duplicate == true then
			Dupe.convert(prize, reward)
		else
			if amount == "" then
				local sound = if reward.kind == "Medals" then "MoneyLand" else "Timer_Tick"
				countUp(amountLabel, tonumber(reward.amount) or 0, sound)
			end
			UiMotion.Pop(amountLabel, 1.35)
		end
		local glowSize = glow.Size
		idle:Add(RunService.RenderStepped:Connect(function()
			local t = os.clock() * 2
			prize.Position = home + UDim2.fromScale(0, math.sin(t) * PRIZE_BOB)
			icon.Rotation = math.sin(t * 0.65) * 4
			local pulse = 1 + math.sin(t * 1.5) * 0.06
			glow.Size = UDim2.fromScale(glowSize.X.Scale * pulse, glowSize.Y.Scale * pulse)
		end), "Disconnect")
		flow:Add(task.spawn(function()
			task.wait(0.3)
			finishCards(tier, rarity)
		end), true)
	end)
end

-- Every card flies out of `origin` to its place in the grid, then counts up its amount.
local function revealCards(sourceId: string, rewards: { any }, origin: Vector2?)
	local view = parts :: Parts
	local single = if #rewards == 1 and type(rewards[1]) == "table" then rewards[1] else nil
	if single and view.prize then
		heroReveal(view.prize, sourceId, single, origin)
		return
	end
	view.rewards.Visible = true
	view.grid.CellSize = cellSizeFor(math.min(#rewards, MAX_CARDS))
	table.clear(shownCards)
	local cells = {}
	for index, reward in rewards do
		if type(reward) ~= "table" or index > MAX_CARDS then
			continue
		end
		local cell = view.cell:Clone()
		cell.Name = "card"
		cell.LayoutOrder = index
		cell.Visible = true
		local face = find(cell, "face") :: ImageLabel
		local glow = find(cell, "glow") :: ImageLabel
		face.Visible = false
		glow.ImageTransparency = 1
		local tier = tierOf(sourceId, reward)
		local rarity = Rarity.of(reward)
		local color = if rarity then Rarity.color(rarity) else tierColor(tier)
		face.ImageColor3 = if rarity or tier > 1
			then color:Lerp(Color3.new(0, 0, 0), TIER_FACE_SHADE)
			else colorFor(tostring(reward.kind))
		glow.ImageColor3 = color
		local icon = find(face, "icon")
		if icon and icon:IsA("ImageLabel") then
			Loader.IconArt.Apply(icon, iconFor(reward))
		end
		local amount, name = rewardLines(reward)
		local amountLabel = find(face, "amount_text") :: TextLabel
		amountLabel.Text = if amount ~= "" then amount else "+0"
		local nameLabel = find(face, "name_text")
		if nameLabel and nameLabel:IsA("TextLabel") then
			nameLabel.Text = name
		end
		local tag = find(face, "tier_text")
		if tag and tag:IsA("TextLabel") then
			tag.Visible = false
			tagTier(tag, tier)
			if rarity then
				tag.Text = string.upper(rarity)
				TextStyle.Apply(tag, rarity)
			end
		end
		Dupe.hideStamp(face)
		if reward.duplicate == true then
			amountLabel.Text = ""
			if nameLabel and nameLabel:IsA("TextLabel") then
				nameLabel.Text = string.upper(ShopText.DropName(tostring(reward.id)))
			end
		end
		cell.Parent = view.rewards
		flow:Add(cell, "Destroy")
		table.insert(cells, {
			cell = cell,
			face = face,
			glow = glow,
			tier = tier,
			color = color,
			tagged = rarity ~= nil or tier >= 2,
			reward = reward,
			counted = amount == "",
		})
		table.insert(shownCards, { face = face :: GuiObject, kind = tostring(reward.kind) })
	end
	local overall = topTier(sourceId, rewards)
	tapHandler = function()
		fast = true
	end
	flow:Add(task.spawn(function()
		RunService.Heartbeat:Wait()
		local from = origin or centerOf(view.rewards)
		for index, entry in cells do
			local face, cell = entry.face, entry.cell
			local home = centerOf(cell)
			local scale = scaleOf(face)
			face.Position = UDim2.new(0.5, from.X - home.X, 0.5, from.Y - home.Y)
			face.Rotation = (if math.random() < 0.5 then -1 else 1) * DEAL_SPIN_DEGREES + math.random(-25, 25)
			scale.Scale = 0.2
			textAlpha(face, 1)
			face.Visible = true
			local seconds = if fast then 0.15 else CARD_FLY_SECONDS
			tween(face, seconds, { Position = UDim2.fromScale(0.5, 0.5), Rotation = 0 }, Enum.EasingStyle.Back)
			tween(scale, seconds, { Scale = 1 }, Enum.EasingStyle.Back)
			tween(entry.glow, seconds, { ImageTransparency = 0.25 })
			play(DEAL_SOUND, 0.9 + index * 0.05)
			play("UI_Pop", 0.95 + index * 0.07)
			after(seconds, function()
				play(LAND_SOUND, 0.95 + index * 0.04)
				textAlpha(face, 0, TEXT_FADE_SECONDS)
				local reward = entry.reward
				if reward.duplicate == true then
					Dupe.convert(face, reward)
				elseif entry.counted then
					local sound = if reward.kind == "Medals" then "MoneyLand" else "Timer_Tick"
					countUp(find(face, "amount_text") :: TextLabel, tonumber(reward.amount) or 0, sound)
				end
				shineSweep(face)
				if entry.tagged then
					local tag = find(face, "tier_text")
					if tag and tag:IsA("GuiObject") then
						tag.Visible = true
						UiMotion.Pop(tag, 1.4)
					end
				end
				if entry.tier >= 2 then
					sparkles(centerOf(face), TIER_STYLE[entry.tier].sparkles // 2, entry.color, face.AbsoluteSize.X * 0.8)
					twinkle(face, entry.color, entry.tier * 2)
				end
			end)
			pause(CARD_STEP)
		end
		pause(CARD_FLY_SECONDS)
		task.wait(0.2)
		tapHandler = nil
		idle:Add(RunService.RenderStepped:Connect(function()
			local t = os.clock() * 2
			for index, entry in cells do
				entry.face.Position = UDim2.new(0.5, 0, 0.5, math.sin(t + index * 0.9) * CARD_FLOAT)
				entry.glow.ImageTransparency = 0.3 + math.sin(t * 1.5 + index) * 0.1
			end
		end), "Disconnect")
		finishCards(overall, Rarity.top(rewards))
	end), true)
end

local function startBackdropLoop()
	local view = parts :: Parts
	local glowSize = sizes[view.glow]
	flow:Add(RunService.RenderStepped:Connect(function(dt: number)
		view.raysBack.Rotation = (view.raysBack.Rotation + dt * RAYS_BACK_SPEED) % 360
		view.raysFront.Rotation = (view.raysFront.Rotation + dt * RAYS_FRONT_SPEED) % 360
		local pulse = 1 + math.sin(os.clock() * 3) * GLOW_PULSE
		view.glow.Size = UDim2.fromScale(glowSize.X.Scale * pulse, glowSize.Y.Scale * pulse)
	end), "Disconnect")
end

local function resetParts()
	local view = parts :: Parts
	for object, home in homes do
		object.Position = home
		object.Rotation = 0
	end
	for object, size in sizes do
		object.Size = size
	end
	local sections: { GuiObject } = { view.item, view.rewards, view.picks, view.wheel, view.collect, view.subtitle, view.win, view.hubIcon }
	if view.rolls then
		table.insert(sections, view.rolls)
	end
	for _, section in sections do
		section.Visible = false
	end
	view.stage.Position = UDim2.new()
	view.stage.Rotation = 0
	view.flash.BackgroundTransparency = 1
	view.glow.ImageTransparency = 1
	view.raysBack.ImageTransparency = 1
	view.raysFront.ImageTransparency = 1
	view.itemScale.Scale = 1
	view.itemIcon.ImageTransparency = 0
	view.itemGlow.ImageTransparency = 0.45
	view.wheelScale.Scale = 1
	view.disc.Rotation = 0
	view.pointer.Rotation = 0
	view.disc.ImageColor3 = Color3.new(1, 1, 1)
	view.hubScale.Scale = 1
	view.hubLabel.Visible = true
	textAlpha(view.stage, 0)
	collectAt = math.huge
	if view.preview then
		view.preview.Visible = false
	end
	local prize = view.prize
	if prize then
		prize.Visible = false
		scaleOf(prize).Scale = 1
	end
end

local function open(title: string)
	local view = parts :: Parts
	flow:Cleanup()
	idle:Cleanup()
	resetParts()
	fast, claiming, showing = false, false, true
	stingPlayed = false
	tapHandler = nil
	table.clear(shownCards)
	view.title.Text = string.upper(title)
	view.root.BackgroundTransparency = 1
	view.root.Visible = true
	tween(view.root, FADE_SECONDS, { BackgroundTransparency = BACKDROP_TRANSPARENCY })
	local titleHome = homes[view.title]
	view.title.Position = titleHome - UDim2.fromScale(0, TITLE_DROP)
	textAlpha(view.title, 1)
	tween(view.title, 0.45, { Position = titleHome }, Enum.EasingStyle.Back)
	textAlpha(view.title, 0, 0.3)
	play("UI_Open")
	-- The panel the item was opened from (the inventory) would show its own buttons through the backdrop.
	LobbyPanels.SetHidden(true)
	UiFocus.Focus(FOCUS_KEY)
	startBackdropLoop()
end

local onResult: (data: any) -> ()

local function close()
	flow:Cleanup()
	idle:Cleanup()
	tapHandler = nil
	pickedIndex = nil
	showing = false
	quietUntil = os.clock() + REOPEN_GUARD_SECONDS
	if parts then
		parts.root.Visible = false
		resetParts()
	end
	UiFocus.Unfocus(FOCUS_KEY)
	previewTarget = nil
	local nextResult = table.remove(queue, 1)
	if nextResult then
		task.defer(onResult, nextResult)
		return
	end
	local target = pendingPreview
	pendingPreview = nil
	if target then
		RevealPreview.Open(target)
	else
		LobbyPanels.SetHidden(false)
	end
	UiFocus.Unfocus(PREVIEW_FOCUS_KEY)
end

claim = function()
	local view = parts :: Parts
	if claiming or not view.collect.Visible or os.clock() < collectAt then
		return
	end
	claiming = true
	tapHandler = nil
	quietUntil = os.clock() + REOPEN_GUARD_SECONDS
	view.collect.Visible = false
	if view.preview then
		view.preview.Visible = false
	end
	if shownSource == CrateConfig.Starter.id then
		StarterClaimed:Fire({})
	else
		FunnelStep:Fire({ funnel = "Crate", step = "RewardClaimed" })
	end
	play("Collect")
	UiFocus.Unfocus(FOCUS_KEY)
	local longest = 0.3
	for index, entry in shownCards do
		if entry.kind == "Medals" then
			-- Into the lobby HUD's medal counter, which slides back in as the reveal lets go of focus.
			RewardFly.Medals(centerOf(entry.face) + GuiService:GetGuiInset(), CLAIM_COIN_MEDALS)
			longest = CLAIM_COIN_SECONDS
		end
		textAlpha(entry.face, 1, TEXT_FADE_SECONDS)
		after(TEXT_FADE_SECONDS + index * 0.05, function()
			tween(scaleOf(entry.face), 0.25, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		end)
	end
	if view.picks.Visible then
		-- The cards left behind fold away edge-on; the picked one (a shown card) pops and spins out with the rest.
		local step = 0
		for index, button in pickButtons do
			if index == pickedIndex then
				tween(button, 0.25 + TEXT_FADE_SECONDS, { Rotation = 25 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
				continue
			end
			textAlpha(button, 1, TEXT_FADE_SECONDS)
			local size = sizes[button]
			after(step * 0.06, function()
				tween(button, PICK_CARD.ExitSeconds, { Size = UDim2.new(0, 0, size.Y.Scale, size.Y.Offset) }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
				if button:IsA("ImageButton") then
					tween(button, PICK_CARD.ExitSeconds, { ImageTransparency = 1 })
				end
			end)
			step += 1
		end
	end
	textAlpha(view.subtitle, 1, 0.2)
	after(longest, function()
		tween(view.root, FADE_SECONDS, { BackgroundTransparency = 1 })
		tween(view.raysBack, FADE_SECONDS, { ImageTransparency = 1 })
		tween(view.raysFront, FADE_SECONDS, { ImageTransparency = 1 })
		tween(view.glow, FADE_SECONDS, { ImageTransparency = 1 })
		textAlpha(view.title, 1, FADE_SECONDS)
		after(FADE_SECONDS, close)
	end)
end

-- PREVIEW collects the reveal as a tap would, then opens the garage on the new item once the last reveal is gone.
local function preview()
	local view = parts :: Parts
	local target = previewTarget
	local button = view.preview
	if claiming or not target or not button or not button.Visible or os.clock() < collectAt then
		return
	end
	pendingPreview = target
	UiFocus.Focus(PREVIEW_FOCUS_KEY, nil, true)
	claim()
end

local function overPreview(position: Vector3): boolean
	local button = (parts :: Parts).preview
	if not button or not button.Visible then
		return false
	end
	local from, size = button.AbsolutePosition, button.AbsoluteSize
	-- Input positions leave out the top bar inset that this full-screen gui covers; either reading counts.
	local inset = GuiService:GetGuiInset()
	for _, point in { Vector2.new(position.X, position.Y), Vector2.new(position.X, position.Y) + inset } do
		if point.X >= from.X and point.X <= from.X + size.X and point.Y >= from.Y and point.Y <= from.Y + size.Y then
			return true
		end
	end
	return false
end

local function startBob(object: GuiObject, home: UDim2, phase: number, wobble: number)
	idle:Add(RunService.RenderStepped:Connect(function()
		local t = os.clock() * 2 + phase
		object.Position = home + UDim2.fromScale(0, math.sin(t) * BOB_HEIGHT)
		object.Rotation = math.sin(t * 0.75) * wobble
	end), "Disconnect")
end

local function dropIn(object: GuiObject)
	local home = homes[object]
	object.Position = home - UDim2.fromScale(0, DROP_FROM)
	object.Visible = true
	tween(object, DROP_SECONDS, { Position = home }, Enum.EasingStyle.Bounce)
	play("Transition_Close", 1.2, 0.35)
	after(DROP_SECONDS * 0.36, function()
		play("Transition_Slam", 1.1, 0.3)
		shake(5, 0.15)
	end)
end

local crateRolls: (sourceId: string, rewards: { any }) -> boolean

local function burst(sourceId: string, rewards: { any }, tier: number)
	local view = parts :: Parts
	local style = TIER_STYLE[tier]
	idle:Cleanup()
	play("Reveal_Burst")
	play("Blast_Small", 1.3, 0.3)
	tween(view.itemScale, COVER_IN_SECONDS, { Scale = 2.2 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(view.itemIcon, COVER_IN_SECONDS, { ImageTransparency = 1 })
	tween(view.itemGlow, COVER_IN_SECONDS, { ImageTransparency = 1 })
	view.flash.BackgroundTransparency = 1
	tween(view.flash, COVER_IN_SECONDS, { BackgroundTransparency = COVER_STRENGTH }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	after(COVER_IN_SECONDS + COVER_HOLD_SECONDS, function()
		local center = centerOf(view.item)
		local size = view.item.AbsoluteSize.X
		local top = Rarity.top(rewards)
		local color = if top then Rarity.color(top) else tierColor(tier)
		view.item.Visible = false
		tintBackdrop(color, 1)
		shake(style.shake, 0.45)
		shockwave(center, color, size * 3.4, 0.7)
		after(0.1, function()
			shockwave(center, Color3.new(1, 1, 1), size * 2.3, 0.55)
		end)
		sparkles(center, style.sparkles, color, size * 1.4)
		if not crateRolls(sourceId, rewards) then
			revealCards(sourceId, rewards, nil)
		end
		tween(view.flash, COVER_OUT_SECONDS, { BackgroundTransparency = 1 })
	end)
end

-- The item rattles harder and harder, then bursts.
local function climax(sourceId: string, rewards: { any }, tier: number)
	local view = parts :: Parts
	idle:Cleanup()
	tapHandler = nil
	view.subtitle.Visible = false
	play("Transition_Open", 1, 0.5)
	local started = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(function()
		local t = math.min(1, (os.clock() - started) / CLIMAX_SECONDS)
		view.item.Rotation = (math.random() * 2 - 1) * (6 + t * 16)
		view.itemScale.Scale = 1.15 + t * 0.25
		if t >= 1 then
			connection:Disconnect()
			burst(sourceId, rewards, tier)
		end
	end)
	flow:Add(connection, "Disconnect")
end

local function crateFlow(sourceId: string, rewards: { any })
	local view = parts :: Parts
	local tier = topTier(sourceId, rewards)
	local crateColor = Rarity.crateColor(sourceId)
	local start = crateColor or tierColor(1)
	local top = Rarity.top(rewards)
	local goal = if top then Rarity.color(top) else tierColor(tier)
	view.itemIcon.Image = itemArt(sourceId)
	view.itemGlow.ImageColor3 = start
	if crateColor then
		tintBackdrop(crateColor, Rarity.CRATE_BACKDROP)
	end
	dropIn(view.item)
	local taps = 0
	local opened = false
	local function openNow()
		if opened then
			return
		end
		opened = true
		climax(sourceId, rewards, tier)
	end
	local function onTap()
		taps += 1
		local progress = taps / TAPS_TO_OPEN
		local color = start:Lerp(goal, progress)
		local glowSize = sizes[view.itemGlow]
		tween(view.itemGlow, 0.2, {
			ImageColor3 = color,
			ImageTransparency = 0.45 - progress * 0.4,
			Size = UDim2.fromScale(glowSize.X.Scale * (1 + progress * 0.45), glowSize.Y.Scale * (1 + progress * 0.45)),
		})
		tintBackdrop(color, math.max(progress * 0.6, if crateColor then Rarity.CRATE_BACKDROP else 0))
		view.itemScale.Scale = 0.8
		tween(view.itemScale, 0.3, { Scale = 1 + taps * 0.06 }, Enum.EasingStyle.Back)
		view.item.Rotation = if taps % 2 == 0 then 12 else -12
		play("Pop_Small", 0.8 + taps * 0.18)
		play("UI_Pop", 0.9 + taps * 0.15, 0.35)
		sparkles(centerOf(view.item), 3 + taps * 2, color, view.item.AbsoluteSize.X * 0.8)
		shockwave(centerOf(view.item), color, view.item.AbsoluteSize.X * (1.3 + progress * 0.6), 0.4)
		shake(2 + taps * 2, 0.12)
		if taps >= TAPS_TO_OPEN then
			openNow()
		end
	end
	after(DROP_SECONDS, function()
		startBob(view.item, homes[view.item], 0, 3)
		showSubtitle(`{tapWord()} TO OPEN!`)
		tapHandler = onTap
		after(AUTO_SECONDS, openNow)
	end)
end

local Rolls = {}

function Rolls.rarityColor(weaponId: string): Color3
	local weapon = WeaponConfig.Weapons[weaponId]
	for _, info in WeaponConfig.Rarities do
		if weapon and info.id == weapon.rarity then
			return info.color
		end
	end
	return Color3.new(1, 1, 1)
end

function Rolls.paintTile(tile: GuiObject, weaponId: string)
	if tile:IsA("ImageLabel") then
		tile.ImageColor3 = Rolls.rarityColor(weaponId)
	end
	local icon = tile:FindFirstChild("icon")
	if icon and icon:IsA("ImageLabel") then
		Loader.IconArt.Apply(icon, ImagesConfig.Weapon(weaponId))
	end
end

function Rolls.fillerWeapons(): { string }
	local pool = {}
	for _, weaponId in WeaponConfig.Order do
		if ImagesConfig.Weapon(weaponId) ~= "" then
			table.insert(pool, weaponId)
		end
	end
	return pool
end

type RollRow = {
	row: GuiObject,
	strip: Frame,
	tiles: { GuiObject },
	scales: { UIScale },
	pitch: number,
	direction: number,
	color: Color3,
	tier: number,
	boost: number,
	lastIndex: number,
	landed: boolean,
	land: () -> (),
}

function Rolls.stripOffsetFor(roll: RollRow, index: number, jitter: number): UDim2
	return UDim2.fromOffset(roll.row.AbsoluteSize.X / 2 - roll.direction * (index - 1 + jitter) * roll.pitch, 0)
end

-- Which tile sits under the needle right now (1 is the first), fractional while the strip moves.
function Rolls.rollPosition(roll: RollRow): number
	return (roll.row.AbsoluteSize.X / 2 - roll.strip.Position.X.Offset) / (roll.direction * roll.pitch) + 1
end

-- `paint` puts an item on a tile; `win` lands under the needle, the rest of the strip is drawn from `pool`.
function Rolls.buildRoll(
	row: GuiObject,
	template: GuiObject,
	win: any,
	pool: { any },
	direction: number,
	paint: (GuiObject, any) -> ()
): RollRow?
	local strip = row:FindFirstChild("strip")
	if not strip or not strip:IsA("Frame") then
		return nil
	end
	local side = row.AbsoluteSize.Y * ROLL.TILE_HEIGHT
	local aspect = template:FindFirstChildOfClass("UIAspectRatioConstraint")
	local pitch = side * (if aspect then aspect.AspectRatio else 1) + row.AbsoluteSize.Y * ROLL.TILE_GAP
	local tiles, scales = {}, {}
	for index = 1, ROLL.TILES do
		local tile = template:Clone()
		tile.Name = "tile"
		tile.AnchorPoint = Vector2.new(0.5, 0.5)
		tile.Size = UDim2.fromOffset(side, side)
		tile.Position = UDim2.new(0, direction * (index - 1) * pitch, 0.5, 0)
		tile.Visible = true
		paint(tile, if index == ROLL.WIN_INDEX then win else pool[math.random(1, #pool)])
		tile.Parent = strip
		flow:Add(tile, "Destroy")
		tiles[index] = tile
		scales[index] = scaleOf(tile)
	end
	local roll: RollRow = {
		row = row,
		strip = strip,
		tiles = tiles,
		scales = scales,
		pitch = pitch,
		direction = direction,
		color = Color3.new(1, 1, 1),
		tier = 1,
		boost = 0,
		lastIndex = ROLL.START_INDEX,
		landed = false,
		land = function() end,
	}
	strip.Position = Rolls.stripOffsetFor(roll, ROLL.START_INDEX, 0)
	return roll
end

-- Tiles swell as they pass under the needle; the winner gets an extra kick when its row lands.
function Rolls.magnify(roll: RollRow, dt: number)
	local at = Rolls.rollPosition(roll)
	local nearest = math.floor(at + 0.5)
	for index = math.max(1, nearest - 2), math.min(#roll.tiles, nearest + 2) do
		local lens = math.max(0, 1 - math.abs(index - at))
		local boost = if index == ROLL.WIN_INDEX then roll.boost else 0
		roll.scales[index].Scale = 1 + ROLL.LENS * lens + boost
	end
	roll.boost *= ROLL.BOOST_DECAY ^ (dt * 60)
end

function Rolls.landRoll(roll: RollRow, order: number)
	local winner = roll.tiles[ROLL.WIN_INDEX]
	tween(roll.strip, ROLL.SETTLE_SECONDS, { Position = Rolls.stripOffsetFor(roll, ROLL.WIN_INDEX, 0) }, Enum.EasingStyle.Back)
	for index, tile in roll.tiles do
		if index == ROLL.WIN_INDEX then
			continue
		end
		if tile:IsA("ImageLabel") then
			tween(tile, 0.3, { ImageTransparency = ROLL.DIM })
		end
		local icon = tile:FindFirstChild("icon")
		if icon and icon:IsA("ImageLabel") then
			tween(icon, 0.3, { ImageTransparency = ROLL.DIM })
		end
	end
	local style = TIER_STYLE[roll.tier]
	local color = roll.color
	roll.boost = ROLL.LAND_BOOST * (1 + (roll.tier - 1) * 0.5)
	after(ROLL.SETTLE_SECONDS * 0.5, function()
		local center = centerOf(winner)
		shockwave(center, color, winner.AbsoluteSize.X * (2.4 + roll.tier * 0.4), 0.5)
		sparkles(center, style.sparkles, color, winner.AbsoluteSize.X)
		if roll.tier > 1 then
			twinkle(winner, color, roll.tier * 2)
		end
	end)
	play("Pop_Small", 1 + order * 0.08)
	play(if roll.tier > 1 then style.sound else "Pierce_Ding", 1 + order * 0.08, 0.4)
	shake(3 + order + roll.tier * 2, 0.15)
end

-- The rows fade away and the weapons fly out of the middle as ordinary reward cards.
function Rolls.finishRolls(spins: { RollRow }, rewards: { any })
	local view = parts :: Parts
	local rolls = view.rolls :: Frame
	pause(ROLL.HOLD_SECONDS)
	for _, roll in spins do
		if roll.row:IsA("CanvasGroup") then
			tween(roll.row, ROLL.FADE_SECONDS, { GroupTransparency = 1 })
		end
		tween(scaleOf(roll.row), ROLL.FADE_SECONDS, { Scale = 0.9 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	local needle = rolls:FindFirstChild("needle")
	if needle and needle:IsA("GuiObject") then
		needle.Visible = false
	end
	swapTitle(`YOU GOT {#spins} WEAPONS!`)
	play("Reveal_Burst")
	flash(0.6)
	local origin = centerOf(rolls)
	after(ROLL.FADE_SECONDS, function()
		rolls.Visible = false
		revealCards(CrateConfig.Starter.id, rewards, origin)
	end)
end

-- Any reward on a reel tile: its picture on its own rarity colour, else its tier's (its kind's when common).
function Rolls.paintReward(sourceId: string): (GuiObject, any) -> ()
	return function(tile: GuiObject, reward: any)
		if tile:IsA("ImageLabel") then
			local tier = tierOf(sourceId, reward)
			local rarity = Rarity.of(reward)
			tile.ImageColor3 = if rarity
				then Rarity.color(rarity)
				elseif tier > 1 then tierColor(tier)
				else colorFor(tostring(reward.kind))
		end
		local icon = tile:FindFirstChild("icon")
		if icon and icon:IsA("ImageLabel") then
			Loader.IconArt.Apply(icon, iconFor(reward))
		end
	end
end

-- Every pictured item of a kind, as reel fillers.
function Rolls.allOfKind(kind: string): { any }
	local list: { any } = {}
	if kind == "Weapon" then
		for _, id in WeaponConfig.Order do
			table.insert(list, { kind = kind, id = id })
		end
	elseif kind == "Skin" then
		for _, skin in SkinConfig.Skins do
			table.insert(list, { kind = kind, id = skin.id })
		end
	elseif kind == "Explosion" then
		for _, explosion in ExplosionConfig.Explosions do
			table.insert(list, { kind = kind, id = explosion.id })
		end
	elseif kind == "Sticker" then
		for _, sticker in StickerConfig.List do
			table.insert(list, { kind = kind, id = sticker.id })
		end
	end
	return list
end

-- What a crate's reels show between the prizes: everything it can drop that has a picture (none for an opener with
-- no drop table, which then isn't rolled). A guide crate holds just its one scripted prize, so a pool that small is
-- padded with every item of its kinds: a reel of the same thing over and over gives the script away.
function Rolls.crateFillers(sourceId: string): { any }
	local crate = CrateConfig.Crates[sourceId] or CrateConfig.Items[sourceId]
	local drops = if crate then (crate :: any).drops else nil
	local pool = {}
	for _, drop in if type(drops) == "table" then drops else {} do
		local filler = { kind = drop.kind, id = drop.id, amount = drop.amount }
		if iconFor(filler) ~= "" then
			table.insert(pool, filler)
		end
	end
	if #pool > 0 and #pool < ROLL.MIN_VARIETY then
		local kinds: { [string]: boolean } = {}
		for _, filler in pool do
			kinds[filler.kind] = true
		end
		for kind in kinds do
			for _, filler in Rolls.allOfKind(kind) do
				if iconFor(filler) ~= "" then
					table.insert(pool, filler)
				end
			end
		end
	end
	return pool
end

-- One reel per reward in `batch`, rolled together and landed one after another; returns once all have landed and
-- held a moment. A tap lands the rest at once.
function Rolls.spinBatch(sourceId: string, batch: { any }, pool: { any })
	local view = parts :: Parts
	local template = view.rollTile :: GuiObject
	local paint = Rolls.paintReward(sourceId)
	local spins: { RollRow } = {}
	for index, row in view.rollRows do
		local reward = batch[index]
		row.Visible = reward ~= nil
		local strip = row:FindFirstChild("strip")
		if strip then
			for _, old in strip:GetChildren() do
				if old.Name == "tile" then
					old:Destroy()
				end
			end
		end
		if not reward then
			continue
		end
		local roll = Rolls.buildRoll(row, template, reward, pool, if index % 2 == 0 then -1 else 1, paint)
		if roll then
			local tier = tierOf(sourceId, reward)
			local rarity = Rarity.of(reward)
			roll.tier = tier
			roll.color = if rarity
				then Rarity.color(rarity)
				elseif tier > 1 then tierColor(tier)
				else colorFor(tostring(reward.kind))
			table.insert(spins, roll)
		end
	end
	local remaining = #spins
	for order, roll in spins do
		local rowScale = scaleOf(roll.row)
		rowScale.Scale = ROLL.ROW_FROM
		if roll.row:IsA("CanvasGroup") then
			roll.row.GroupTransparency = 1
		end
		after((order - 1) * ROLL.ROW_IN, function()
			tween(rowScale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
			if roll.row:IsA("CanvasGroup") then
				tween(roll.row, 0.3, { GroupTransparency = 0 })
			end
			play("UI_Pop", 0.9 + order * 0.08, 0.5)
		end)
		local jitter = (math.random() * 2 - 1) * ROLL.JITTER
		local seconds = ROLL.SECONDS + (order - 1) * ROLL.STAGGER
		roll.land = function()
			if roll.landed then
				return
			end
			roll.landed = true
			Rolls.landRoll(roll, order)
			remaining -= 1
		end
		after(#spins * ROLL.ROW_IN + 0.25, function()
			if roll.landed then
				return
			end
			play(DEAL_SOUND, 0.9 + order * 0.06)
			tween(roll.strip, seconds, { Position = Rolls.stripOffsetFor(roll, ROLL.WIN_INDEX, jitter) }, Enum.EasingStyle.Quart)
			after(seconds, roll.land)
		end)
	end
	local lastTick = 0
	local ticking = RunService.RenderStepped:Connect(function(dt: number)
		for _, roll in spins do
			Rolls.magnify(roll, dt)
			local index = math.floor(Rolls.rollPosition(roll) + 0.5)
			if index == roll.lastIndex then
				continue
			end
			roll.lastIndex = index
			local now = os.clock()
			if not roll.landed and now - lastTick >= ROLL.TICK_GAP then
				lastTick = now
				play("Angle_Adjust", 1 + math.random() * 0.15, 0.4)
			end
		end
	end)
	flow:Add(ticking, "Disconnect")
	tapHandler = function()
		tapHandler = nil
		for _, roll in spins do
			if not roll.landed then
				tween(roll.strip, ROLL.SKIP_SECONDS, { Position = Rolls.stripOffsetFor(roll, ROLL.WIN_INDEX, 0) }, Enum.EasingStyle.Quad)
				after(ROLL.SKIP_SECONDS, roll.land)
			end
		end
	end
	while remaining > 0 do
		task.wait()
	end
	tapHandler = nil
	task.wait(ROLL.SETTLE_SECONDS + ROLL.HOLD_SECONDS)
	ticking:Disconnect()
	for _, roll in spins do
		if roll.row:IsA("CanvasGroup") then
			tween(roll.row, ROLL.FADE_SECONDS, { GroupTransparency = 1 })
		end
		tween(scaleOf(roll.row), ROLL.FADE_SECONDS, { Scale = 0.9 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	task.wait(ROLL.FADE_SECONDS)
end

-- Every crate opened rolls on the reels first: one reel per crate (up to MAX_CARDS), as many at a time as there are
-- rows (two rounds of five for ten crates). Then the prizes fly out together as cards, or as the one big prize.
function crateRolls(sourceId: string, rewards: { any }): boolean
	local view = parts :: Parts
	local rolls = view.rolls
	local pool = Rolls.crateFillers(sourceId)
	if not rolls or not view.rollTile or #view.rollRows == 0 or #pool == 0 then
		return false
	end
	local list = {}
	for _, reward in shownRolls or rewards do
		if type(reward) == "table" and #list < MAX_CARDS then
			table.insert(list, reward)
		end
	end
	if #list == 0 then
		return false
	end
	local needle = rolls:FindFirstChild("needle")
	if needle and needle:IsA("GuiObject") then
		needle.Visible = true
	end
	rolls.Visible = true
	flow:Add(task.spawn(function()
		-- The rows have no AbsoluteSize until the frame has been laid out once.
		RunService.Heartbeat:Wait()
		local perRound = #view.rollRows
		for first = 1, #list, perRound do
			Rolls.spinBatch(sourceId, table.move(list, first, math.min(#list, first + perRound - 1), 1, {}), pool)
		end
		if needle and needle:IsA("GuiObject") then
			needle.Visible = false
		end
		play("Reveal_Burst")
		flash(0.6)
		local origin = centerOf(rolls)
		rolls.Visible = false
		revealCards(sourceId, rewards, origin)
	end), true)
	return true
end

-- Five strips stacked on top of each other, each rolled onto one of the weapons the server sent.
local function rollFlow(rewards: { any }): boolean
	local view = parts :: Parts
	local rolls, template = view.rolls, view.rollTile
	if not rolls or not template or #view.rollRows == 0 then
		return false
	end
	local pool = Rolls.fillerWeapons()
	if #pool == 0 then
		return false
	end
	local needle = rolls:FindFirstChild("needle")
	if needle and needle:IsA("GuiObject") then
		needle.Visible = true
	end
	rolls.Visible = true
	-- The rows have no AbsoluteSize until the frame has been laid out once.
	RunService.Heartbeat:Wait()
	tween(view.root, FADE_SECONDS, { BackgroundTransparency = ROLL.BACKDROP })
	local spins: { RollRow } = {}
	local shownRewards = {}
	for index, row in view.rollRows do
		local reward = rewards[index]
		local shown = type(reward) == "table" and reward.kind == "Weapon"
		row.Visible = shown
		if not shown then
			continue
		end
		local direction = if index % 2 == 0 then -1 else 1
		local roll = Rolls.buildRoll(row, template, tostring(reward.id), pool, direction, Rolls.paintTile)
		if roll then
			roll.color = Rolls.rarityColor(tostring(reward.id))
			roll.tier = tierOf(CrateConfig.Starter.id, reward)
			table.insert(spins, roll)
			table.insert(shownRewards, reward)
		end
	end
	local remaining = #spins
	for order, roll in spins do
		local rowScale = scaleOf(roll.row)
		rowScale.Scale = ROLL.ROW_FROM
		if roll.row:IsA("CanvasGroup") then
			roll.row.GroupTransparency = 1
		end
		after((order - 1) * ROLL.ROW_IN, function()
			tween(rowScale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
			if roll.row:IsA("CanvasGroup") then
				tween(roll.row, 0.3, { GroupTransparency = 0 })
			end
			play("UI_Pop", 0.9 + order * 0.08, 0.5)
		end)
		local jitter = (math.random() * 2 - 1) * ROLL.JITTER
		local seconds = ROLL.SECONDS + (order - 1) * ROLL.STAGGER
		roll.land = function()
			if roll.landed then
				return
			end
			roll.landed = true
			Rolls.landRoll(roll, order)
			remaining -= 1
			if remaining == 0 then
				tapHandler = nil
				flow:Add(task.spawn(function()
					task.wait(ROLL.SETTLE_SECONDS)
					Rolls.finishRolls(spins, shownRewards)
				end), true)
			end
		end
		after(#spins * ROLL.ROW_IN + 0.25, function()
			if roll.landed then
				return
			end
			tween(roll.strip, seconds, { Position = Rolls.stripOffsetFor(roll, ROLL.WIN_INDEX, jitter) }, Enum.EasingStyle.Quart)
			after(seconds, roll.land)
		end)
	end
	local lastTick = 0
	flow:Add(RunService.RenderStepped:Connect(function(dt: number)
		for _, roll in spins do
			Rolls.magnify(roll, dt)
			local index = math.floor(Rolls.rollPosition(roll) + 0.5)
			if index == roll.lastIndex then
				continue
			end
			roll.lastIndex = index
			local now = os.clock()
			if not roll.landed and now - lastTick >= ROLL.TICK_GAP then
				lastTick = now
				play("Angle_Adjust", 1 + math.random() * 0.15, 0.4)
			end
		end
	end), "Disconnect")
	play("Transition_Open", 0.8, 0.3)
	tapHandler = function()
		fast = true
		tapHandler = nil
		for _, roll in spins do
			if not roll.landed then
				tween(roll.strip, ROLL.SKIP_SECONDS, { Position = Rolls.stripOffsetFor(roll, ROLL.WIN_INDEX, 0) }, Enum.EasingStyle.Quad)
				after(ROLL.SKIP_SECONDS, roll.land)
			end
		end
	end
	return true
end

local function sliceFor(reward: { [string]: any }): number
	local item = CrateConfig.Items[WHEEL.current]
	local drops = item and item.drops
	if not drops then
		return 1
	end
	for index, drop in drops do
		local same = drop.kind == reward.kind or reward.duplicate == true or drop.duplicateXp == tonumber(reward.amount)
		if drop.id == reward.id and same then
			return index
		end
	end
	for index, drop in drops do
		if drop.kind == reward.kind and (drop.amount or 1) == tonumber(reward.amount) then
			return index
		end
	end
	return 1
end

local function labelWheel()
	local disc = (parts :: Parts).disc
	local item = CrateConfig.Items[WHEEL.current]
	local drops = item and item.drops
	if not drops then
		return
	end
	for index, drop in drops do
		local slice = disc:FindFirstChild(`slice_{index}`)
		if not slice then
			continue
		end
		local label = find(slice, "amount_text")
		if label and label:IsA("TextLabel") then
			label.Text = if drop.amount then Format.Comma(drop.amount) else ""
		end
		local icon = find(slice, "icon")
		if icon and icon:IsA("ImageLabel") then
			Loader.IconArt.Apply(icon, iconFor({ kind = drop.kind, id = drop.id }))
		end
	end
end

local function chaseBulbs(speed: () -> number, color: Color3)
	local view = parts :: Parts
	local phase = 0
	idle:Add(RunService.RenderStepped:Connect(function(dt: number)
		phase += dt * speed()
		local step = math.floor(phase)
		for index, bulb in view.bulbs do
			bulb.BackgroundColor3 = if (index + step) % 2 == 0 then color else BULB_OFF
		end
	end), "Disconnect")
end

local function wheelWin(rewards: { any }, tier: number, slice: number, sliceAngle: number)
	local view = parts :: Parts
	local style = TIER_STYLE[tier]
	idle:Cleanup()
	view.pointer.Rotation = 0
	tween(view.disc, 0.3, { ImageColor3 = DIMMED_DISC })
	local reward = rewards[1]
	if type(reward) == "table" then
		Loader.IconArt.Apply(view.hubIcon, iconFor(reward))
		view.hubIcon.Visible = true
		view.hubLabel.Visible = false
		UiMotion.Pop(view.hubIcon, 1.5)
	end
	view.hubScale.Scale = 0.8
	tween(view.hubScale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
	-- The spin lands off-centre on purpose, so the glow follows the slice's real angle, not the pointer's.
	view.win.Rotation = view.disc.Rotation + (slice - 1) * sliceAngle
	view.win.ImageColor3 = Color3.new(1, 1, 1)
	view.win.ImageTransparency = 1
	view.win.Visible = true
	idle:Add(RunService.RenderStepped:Connect(function()
		view.win.ImageTransparency = WIN_GLOW + math.sin(os.clock() * 8) * WIN_GLOW_PULSE
	end), "Disconnect")
	chaseBulbs(function()
		return BULB_CHASE_SPEED * 3
	end, tierColor(tier))
	stingPlayed = true
	play("Wheel_Win")
	play("Pierce_Ding", 1.2, 0.4)
	shake(style.shake * 0.5, 0.3)
	tintBackdrop(tierColor(tier), 1)
	local top = view.wheel.AbsolutePosition + Vector2.new(view.wheel.AbsoluteSize.X / 2, view.wheel.AbsoluteSize.Y * 0.18)
	sparkles(top, style.sparkles, tierColor(tier), view.wheel.AbsoluteSize.X * 0.4)
	shockwave(top, tierColor(tier), view.wheel.AbsoluteSize.X * 0.9, 0.6)
	shockwave(centerOf(view.hub), tierColor(tier), view.hub.AbsoluteSize.X * 3, 0.6)
	after(WIN_HOLD_SECONDS, function()
		idle:Cleanup()
		tween(view.wheelScale, 0.3, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		play("Transition_Close", 1.4, 0.25)
		after(0.3, function()
			view.wheel.Visible = false
			revealCards(WHEEL.current, rewards, top)
		end)
	end)
end

local function spinWheel(rewards: { any }, tier: number)
	local view = parts :: Parts
	local reward = rewards[1]
	if type(reward) ~= "table" then
		return
	end
	tapHandler = nil
	idle:Cleanup()
	view.subtitle.Visible = false
	view.hubLabel.Visible = false
	view.hubScale.Scale = 0.85
	tween(view.hubScale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
	local item = CrateConfig.Items[WHEEL.current]
	local slices = if item and item.drops then #item.drops else 8
	local sliceAngle = 360 / math.max(slices, 1)
	local jitter = (math.random() * 2 - 1) * math.min(SPIN_JITTER, sliceAngle / 3)
	-- Slice 1 sits under the pointer at rest and slices run clockwise, so turning back by a slice's angle brings it up.
	local target = SPIN_TURNS * 360 - (sliceFor(reward) - 1) * sliceAngle + jitter
	play("Angle_Adjust", 0.7)
	tween(view.disc, WINDUP_SECONDS, { Rotation = -WINDUP_DEGREES }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	local lastRotation = -WINDUP_DEGREES
	local speedNow = 0
	after(WINDUP_SECONDS, function()
		play("Transition_Open", 0.8, 0.3)
		tween(view.disc, SPIN_SECONDS, { Rotation = target }, Enum.EasingStyle.Quart)
		local lastSlice = math.floor((view.disc.Rotation + sliceAngle / 2) / sliceAngle)
		local kick = 0
		chaseBulbs(function()
			return BULB_CHASE_SPEED * (0.5 + speedNow / 400)
		end, BULB_ON)
		flow:Add(RunService.RenderStepped:Connect(function(dt: number)
			local rotation = view.disc.Rotation
			speedNow = math.abs(rotation - lastRotation) / math.max(dt, 1e-3)
			lastRotation = rotation
			local slice = math.floor((rotation + sliceAngle / 2) / sliceAngle)
			if slice ~= lastSlice then
				lastSlice = slice
				kick = POINTER_KICK
				play("Angle_Adjust", 1 + math.random() * 0.15, 0.6)
			end
			kick *= 0.8
			view.pointer.Rotation = -kick
		end), "Disconnect")
		after(SPIN_SECONDS, function()
			wheelWin(rewards, tier, sliceFor(reward), sliceAngle)
		end)
	end)
end

local function wheelFlow(rewards: { any })
	local view = parts :: Parts
	local tier = topTier(WHEEL.current, rewards)
	labelWheel()
	view.wheel.Visible = true
	view.wheelScale.Scale = 0
	view.wheel.Rotation = -120
	tween(view.wheelScale, 0.55, { Scale = 1 }, Enum.EasingStyle.Back)
	tween(view.wheel, 0.55, { Rotation = 0 }, Enum.EasingStyle.Back)
	play("Transition_Close", 1.1, 0.35)
	tintBackdrop(tierColor(1), 0.5)
	chaseBulbs(function()
		return BULB_CHASE_SPEED * 0.5
	end, BULB_ON)
	local spun = false
	local function spin()
		if spun then
			return
		end
		spun = true
		spinWheel(rewards, tier)
	end
	after(0.55, function()
		showSubtitle(`{tapWord()} TO SPIN!`)
		tapHandler = spin
		idle:Add(RunService.RenderStepped:Connect(function()
			view.hubScale.Scale = 1 + math.sin(os.clock() * 5) * HUB_BREATHE
		end), "Disconnect")
		after(AUTO_SECONDS, spin)
	end)
	flow:Add(view.hub.Activated:Connect(spin), "Disconnect")
end

local function resetPicks()
	local view = parts :: Parts
	for index, button in pickButtons do
		local back = find(button, "back_text")
		local front = find(button, "front")
		if back and back:IsA("GuiObject") then
			back.Visible = true
		end
		if front and front:IsA("GuiObject") then
			front.Visible = false
		end
		local color = button:GetAttribute("BackColor")
		if button:IsA("ImageButton") and typeof(color) == "Color3" then
			button.ImageColor3 = color
		end
		button.Size = sizes[button]
		button.Position = homes[button]
		button.Rotation = PICK_CARD.Fan[index] or 0
		button.ZIndex = PICK_CARD.Z
		button.Active = true
		if button:IsA("ImageButton") then
			button.ImageTransparency = 0
		end
		scaleOf(button).Scale = 1
		textAlpha(button, 0)
	end
	view.picks.Visible = true
end

local choosing = false

-- Carries a card from one slot to another along an arc: over the others (lifted, bigger, on top) or under them.
local function hopPick(card: GuiButton, from: number, to: number, over: boolean)
	local start, finish = homes[pickButtons[from]], homes[pickButtons[to]]
	local turnFrom, turnTo = PICK_CARD.Fan[from] or 0, PICK_CARD.Fan[to] or 0
	local lift = if over then PICK_CARD.SwapArc else -PICK_CARD.SwapArc * 0.5
	local grow = if over then PICK_CARD.SwapGrow else -PICK_CARD.SwapGrow * 0.5
	local scale = scaleOf(card)
	card.ZIndex = if over then PICK_CARD.Z + 1 else PICK_CARD.Z
	local began = os.clock()
	local moving: RBXScriptConnection
	moving = RunService.RenderStepped:Connect(function()
		local alpha = math.min(1, (os.clock() - began) / PICK_CARD.SwapSeconds)
		local t = TweenService:GetValue(alpha, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
		local arc = math.sin(math.pi * t)
		card.Position = start:Lerp(finish, t) - UDim2.fromScale(0, arc * lift)
		card.Rotation = turnFrom + (turnTo - turnFrom) * t + arc * (if over then -8 else 8)
		scale.Scale = 1 + arc * grow
		if alpha >= 1 then
			moving:Disconnect()
		end
	end)
	flow:Add(moving, "Disconnect")
end

-- The cards are all alike face down, so after each swap they quietly take back their own slots: the server rolls on
-- the pick, so the shuffle is only for show.
local function shufflePicks(done: () -> ())
	showSubtitle("SHUFFLING...")
	local function swap(left: number)
		if left == 0 or #pickButtons < 2 then
			done()
			return
		end
		local a = math.random(1, #pickButtons)
		local b = (a + math.random(1, #pickButtons - 1) - 1) % #pickButtons + 1
		hopPick(pickButtons[a], a, b, true)
		hopPick(pickButtons[b], b, a, false)
		play("Shell_Whoosh", 1.1 + math.random() * 0.3, 0.45)
		after(PICK_CARD.SwapSeconds, function()
			for index, card in pickButtons do
				card.Position = homes[card]
				card.Rotation = PICK_CARD.Fan[index] or 0
				card.ZIndex = PICK_CARD.Z
				scaleOf(card).Scale = 1
			end
			play("Card_Flip", 1.2, 0.5)
			after(PICK_CARD.SwapGap, function()
				swap(left - 1)
			end)
		end)
	end
	swap(PICK_CARD.Swaps)
end

local function choosePick(index: number)
	local view = parts :: Parts
	if pickedIndex or not choosing then
		return
	end
	pickedIndex = index
	choosing = false
	idle:Cleanup()
	view.subtitle.Visible = false
	local button = pickButtons[index]
	-- The others settle back in place, a touch smaller, so the picked card stands out without anything sliding away.
	for other, card in pickButtons do
		card.Active = false
		if other ~= index then
			tween(scaleOf(card), 0.25, { Scale = 0.9 })
			tween(card, 0.25, { Position = homes[card], Rotation = PICK_CARD.Fan[other] or 0 })
		end
	end
	tween(button, 0.3, { Position = homes[button] - UDim2.fromScale(0, PICK_CARD.Lift), Rotation = 0 }, Enum.EasingStyle.Back)
	-- An anticipation squash and pop while the server rolls, instead of a jitter.
	local scale = scaleOf(button)
	tween(scale, PICK_CARD.ShakeSeconds * 0.4, { Scale = HOVER_SCALE * 0.94 }, Enum.EasingStyle.Quad)
	after(PICK_CARD.ShakeSeconds * 0.4, function()
		tween(scale, PICK_CARD.ShakeSeconds * 0.6, { Scale = HOVER_SCALE * 1.06 }, Enum.EasingStyle.Back)
	end)
	play("UI_Pop", 1.2)
	pickReadyAt = os.clock() + PICK_CARD.ShakeSeconds
	OpenCrate:Fire({ crateId = PICK.current, count = 1 })
end

-- Face-down cards. The server rolls every card; the pick only chooses which one is turned first.
function RewardRevealController:PickCard(itemId: string?)
	PICK.current = if itemId and RewardsConfig.PickCards[itemId] then itemId else "PickCard"
	if not parts then
		OpenCrate:Fire({ crateId = PICK.current, count = 1 })
		return
	end
	open(ShopText.SourceName(PICK.current))
	resetPicks()
	pickedIndex = nil
	choosing = false
	tintBackdrop(tierColor(1), 0.5)
	for index, button in pickButtons do
		local home = homes[button]
		button.Position = home + UDim2.fromScale(0, 1)
		button.Rotation = math.random(-30, 30)
		after((index - 1) * PICK_CARD.DealStep, function()
			tween(button, 0.5, { Position = home, Rotation = PICK_CARD.Fan[index] or 0 }, Enum.EasingStyle.Back)
			play("Shell_Whoosh", 1 + index * 0.1, 0.4)
		end)
		flow:Add(button.Activated:Connect(function()
			choosePick(index)
		end), "Disconnect")
		flow:Add(button.MouseEnter:Connect(function()
			if choosing then
				tween(scaleOf(button), 0.15, { Scale = HOVER_SCALE }, Enum.EasingStyle.Back)
				play("UI_Hover")
			end
		end), "Disconnect")
		flow:Add(button.MouseLeave:Connect(function()
			if choosing then
				tween(scaleOf(button), 0.15, { Scale = 1 })
			end
		end), "Disconnect")
	end
	after(#pickButtons * PICK_CARD.DealStep + 0.4, function()
		shufflePicks(function()
			if pickedIndex then
				return
			end
			choosing = true
			for index, button in pickButtons do
				startBob(button, homes[button], index, 0)
			end
			showSubtitle("PICK A CARD!")
		end)
	end)
end

local function flipCard(button: GuiButton, amount: number, color: Color3?, onShown: (() -> ())?)
	local size = sizes[button]
	textAlpha(button, 1, PICK_CARD.FlipSeconds * 0.6)
	tween(button, PICK_CARD.FlipSeconds, { Size = UDim2.new(0, 0, size.Y.Scale, size.Y.Offset) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	play("Shell_Whoosh", 1.5, 0.3)
	after(PICK_CARD.FlipSeconds, function()
		local back = find(button, "back_text")
		local front = find(button, "front")
		if back and back:IsA("GuiObject") then
			back.Visible = false
		end
		if front and front:IsA("GuiObject") then
			front.Visible = true
		end
		local label = find(button, "amount_text")
		if label and label:IsA("TextLabel") then
			label.Text = `+{Format.Comma(amount)}`
		end
		local icon = find(button, "icon")
		if icon and icon:IsA("ImageLabel") then
			Loader.IconArt.Apply(icon, iconFor({ kind = "Medals", id = "Medals" }))
		end
		if color and button:IsA("ImageButton") then
			button.ImageColor3 = color
		end
		tween(button, PICK_CARD.FlipSeconds * 1.6, { Size = size }, Enum.EasingStyle.Back)
		textAlpha(button, 0, PICK_CARD.FlipSeconds * 2)
		if onShown then
			onShown()
		end
	end)
end

local function revealPick(data: { [string]: any })
	local picked = pickedIndex or 1
	local reward = if type(data.rewards) == "table" then data.rewards[1] else nil
	local amount = if type(reward) == "table" then tonumber(reward.amount) or 0 else 0
	local others = if type(data.unpicked) == "table" then data.unpicked else {}
	local tier = if type(reward) == "table" then tierOf(PICK.current, reward) else 1
	local button = pickButtons[picked]
	if not button then
		return
	end
	local best = true
	for _, other in others do
		if (tonumber(other) or 0) > amount then
			best = false
		end
	end
	after(math.max(0, pickReadyAt - os.clock()), function()
		flipCard(button, amount, colorFor("Medals"):Lerp(tierColor(tier), 0.5), function()
			local style = TIER_STYLE[tier]
			play("UI_Pop", 1.3)
			play(style.sound)
			flash(math.max(style.flash, 0.35))
			shake(style.shake * 0.6, 0.3)
			tintBackdrop(tierColor(tier), 1)
			sparkles(centerOf(button), style.sparkles, tierColor(tier), button.AbsoluteSize.X)
			shockwave(centerOf(button), tierColor(tier), button.AbsoluteSize.X * 2.6, 0.6)
			twinkle(button, tierColor(tier), tier * 2)
			swapTitle(`YOU WON {Format.Comma(amount)} MEDALS!`)
			table.insert(shownCards, { face = button :: GuiObject, kind = "Medals" })
			if style.confetti > 0 then
				confettiRain(style.confetti)
			end
		end)
		after(PICK_CARD.OthersFlipDelay, function()
			local otherIndex = 1
			local step = 0
			for index, card in pickButtons do
				if index ~= picked then
					local value = tonumber(others[otherIndex]) or 0
					otherIndex += 1
					after(step * PICK_CARD.OthersFlipStep, function()
						flipCard(card, value, PICK_CARD.OthersDim, function()
							play("UI_Pop", 0.8, 0.3)
						end)
					end)
					step += 1
				end
			end
			after(step * PICK_CARD.OthersFlipStep + PICK_CARD.FlipSeconds * 2, function()
				if best and #others > 0 then
					showSubtitle("BEST PICK!", 4)
					play("Reveal_Chime", 1.2)
					twinkle(button, tierColor(4), 6)
				end
				after(CLAIM_DELAY, showClaim)
			end)
		end)
	end)
end

onResult = function(data: any)
	if type(data) ~= "table" then
		return
	end
	local sourceId = tostring(data.crateId)
	-- The starter rolls are sent on join, while the loading screen is still up.
	if sourceId == CrateConfig.Starter.id and data.waitedForLoading == nil then
		data.waitedForLoading = true
		task.spawn(function()
			ClientReady.WaitForLoadingDone(ROLL.LOADING_WAIT)
			onResult(data)
		end)
		return
	end
	-- In the first match the rolls arrive just after the round starts; they wait for the match-start splash to leave.
	if sourceId == CrateConfig.Starter.id and data.waitedForSplash == nil and Loader.VersusController then
		data.waitedForSplash = true
		Loader.VersusController:WhenClear(function()
			onResult(data)
		end)
		return
	end
	-- A reward granted mid-battle (a level-up, a quest, a gift) is shown back in the lobby, not over the match; only
	-- the first match's starter rolls belong in it.
	if data.ok == true and sourceId ~= CrateConfig.Starter.id and RevealPreview.InMatch() then
		task.spawn(function()
			repeat
				task.wait(1)
			until not RevealPreview.InMatch()
			onResult(data)
		end)
		return
	end
	if data.ok ~= true then
		if RewardsConfig.PickCards[sourceId] ~= nil and pickedIndex then
			close()
		end
		local notifications = Loader.NotificationController
		if notifications then
			notifications:Show(ShopText.Reason(data.reason), "error")
		end
		return
	end
	local rewards = if type(data.rewards) == "table" then data.rewards else {}
	if RewardsConfig.PickCards[sourceId] ~= nil and pickedIndex then
		revealPick(data)
		return
	end
	if not parts then
		return
	end
	if showing then
		local last = queue[#queue]
		if last and sourceId == LEVEL_UP_ID and last.crateId == LEVEL_UP_ID and type(last.rewards) == "table" then
			for _, reward in rewards do
				table.insert(last.rewards, reward)
			end
			last.title = data.title
			return
		end
		table.insert(queue, data)
		-- Everything shown here was already granted, so dropping the oldest waiting reveal loses no reward.
		if #queue > MAX_QUEUED then
			table.remove(queue, 1)
		end
		return
	end
	local count = tonumber(data.count) or 1
	local name = ShopText.SourceName(sourceId)
	shownSource = sourceId
	shownRolls = if type(data.rolls) == "table" and #data.rolls > 0 then data.rolls else nil
	-- The starter rolls lead straight into the first-match guide, so they keep a plain collect.
	previewTarget = if sourceId == CrateConfig.Starter.id then nil else RevealPreview.Target(rewards)
	if sourceId == LEVEL_UP_ID then
		open(tostring(data.title))
		revealCards(sourceId, rewards)
		return
	end
	open(if count > 1 then `{count} x {name}` else name)
	if WHEEL.Ids[sourceId] then
		WHEEL.current = sourceId
		wheelFlow(rewards)
	elseif sourceId == CrateConfig.Starter.id and rollFlow(rewards) then
		return
	else
		crateFlow(sourceId, rewards)
	end
end

local function remember(object: GuiObject)
	homes[object] = object.Position
	sizes[object] = object.Size
end

local function collect(root: Frame): Parts
	local stage = root:FindFirstChild("stage") :: Frame
	local item = stage:FindFirstChild("item") :: Frame
	local rewards = stage:FindFirstChild("rewards") :: Frame
	local wheel = stage:FindFirstChild("wheel") :: Frame
	local fx = stage:FindFirstChild("fx") :: Frame
	local hub = wheel:FindFirstChild("hub") :: GuiButton
	local bulbs: { Frame } = {}
	for _, bulb in (wheel:FindFirstChild("bulbs") :: Frame):GetChildren() do
		if bulb:IsA("Frame") then
			table.insert(bulbs, bulb)
		end
	end
	table.sort(bulbs, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	local rolls = stage:FindFirstChild("rolls") :: Frame?
	local rollRows: { GuiObject } = {}
	local rollTile: GuiObject? = nil
	if rolls then
		for _, row in rolls:GetDescendants() do
			if row.Name == "roll_row" and row:IsA("GuiObject") then
				table.insert(rollRows, row)
			end
		end
		table.sort(rollRows, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		for _, row in rollRows do
			for _, tile in row:GetDescendants() do
				if tile.Name == "roll_tile" and tile:IsA("GuiObject") then
					rollTile = rollTile or tile:Clone()
					tile:Destroy()
				end
			end
		end
	end
	return {
		root = root,
		flash = root:FindFirstChild("flash") :: Frame,
		stage = stage,
		glow = stage:FindFirstChild("glow") :: ImageLabel,
		raysBack = stage:FindFirstChild("rays_back") :: ImageLabel,
		raysFront = stage:FindFirstChild("rays_front") :: ImageLabel,
		title = stage:FindFirstChild("title") :: TextLabel,
		subtitle = stage:FindFirstChild("subtitle") :: TextLabel,
		item = item,
		itemScale = item:FindFirstChildOfClass("UIScale") :: UIScale,
		itemGlow = item:FindFirstChild("item_glow") :: ImageLabel,
		itemIcon = item:FindFirstChild("item_icon") :: ImageLabel,
		rewards = rewards,
		grid = rewards:FindFirstChildOfClass("UIGridLayout") :: UIGridLayout,
		cell = rewards:FindFirstChild("reward_card") :: Frame,
		picks = stage:FindFirstChild("pick_cards") :: Frame,
		wheel = wheel,
		wheelScale = wheel:FindFirstChildOfClass("UIScale") :: UIScale,
		disc = wheel:FindFirstChild("disc") :: ImageLabel,
		win = wheel:FindFirstChild("win") :: ImageLabel,
		bulbs = bulbs,
		pointer = wheel:FindFirstChild("pointer") :: GuiObject,
		hub = hub,
		hubScale = hub:FindFirstChildOfClass("UIScale") :: UIScale,
		hubLabel = hub:FindFirstChild("label") :: TextLabel,
		hubIcon = hub:FindFirstChild("icon") :: ImageLabel,
		ring = fx:FindFirstChild("ring") :: ImageLabel,
		prize = stage:FindFirstChild("prize") :: Frame?,
		fx = fx,
		sparkle = fx:FindFirstChild("sparkle") :: ImageLabel,
		confetti = fx:FindFirstChild("confetti") :: Frame,
		coin = fx:FindFirstChild("coin") :: ImageLabel,
		collect = stage:FindFirstChild("collect_text") :: TextLabel,
		preview = stage:FindFirstChild("preview_button") :: GuiButton?,
		rolls = rolls,
		rollRows = rollRows,
		rollTile = rollTile,
	}
end

local function bind()
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local root = gui:FindFirstChild(ROOT_NAME)
	if not root or not root:IsA("Frame") then
		warn(`[RewardRevealController] {GUI_NAME}/{ROOT_NAME} is missing`)
		return
	end
	local ok, built = pcall(collect, root)
	if not ok then
		warn(`[RewardRevealController] {GUI_NAME} is missing a part: {built}`)
		return
	end
	parts = built
	root.Visible = false
	built.cell.Visible = false
	local remembered: { GuiObject } = { built.item, built.wheel, built.glow, built.itemGlow, built.title }
	for _, object in remembered do
		remember(object)
	end
	if built.prize then
		remember(built.prize)
	end
	for _, card in built.picks:GetChildren() do
		if card.Name == "pick_card" and card:IsA("GuiButton") then
			table.insert(pickButtons, card)
			remember(card)
			if card:IsA("ImageButton") then
				card:SetAttribute("BackColor", card.ImageColor3)
			end
		end
	end
	table.sort(pickButtons, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	-- Bound before anything here adds a UIScale to a button, or UiMotion would skip it as already animated.
	UiMotion.Buttons(root)
	resetParts()
	janitor:Add(UiMotion.Breathe(built.collect), "Cancel")
	-- A `click_block` button behind the reveal keeps taps from reaching the lobby beneath, so it hears the screen taps.
	janitor:Add(((root:FindFirstChild("click_block") or root) :: GuiObject).InputBegan:Connect(function(input: InputObject)
		local press = input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
		local handler = tapHandler
		if press and handler and not overPreview(input.Position) then
			handler()
		end
	end), "Disconnect")
	local previewButton = built.preview
	if previewButton then
		janitor:Add(previewButton.Activated:Connect(preview), "Disconnect")
	end
	-- A gamepad has nothing to tap the screen with: A does it, unless a button (a card, the wheel) is selected for it.
	janitor:Add(UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		local handler = tapHandler
		if input.KeyCode == Enum.KeyCode.ButtonA and not processed and handler and root.Visible then
			handler()
		elseif input.KeyCode == Enum.KeyCode.ButtonX and not processed and root.Visible then
			preview()
		end
	end), "Disconnect")
end

-- Shows what a level-up unlocked (LevelUnlocks lists), queued behind any reveal already on screen. The server has
-- already granted them; this only presents them.
function RewardRevealController:ShowLevelUp(level: number, rewards: { any })
	if #rewards == 0 then
		return
	end
	onResult({ ok = true, crateId = LEVEL_UP_ID, title = `LEVEL {level}!`, rewards = rewards })
end

-- For the crate buttons under the reveal: false while one is showing, just after it goes, or while a request is
-- unanswered; true marks a new request as sent.
function RewardRevealController:TryOpen(): boolean
	local now = os.clock()
	if showing or now < quietUntil or now - requestedAt < REQUEST_WAIT_SECONDS then
		return false
	end
	requestedAt = now
	return true
end

function RewardRevealController:Init() end

function RewardRevealController:Start()
	janitor:Add(flow, "Destroy")
	janitor:Add(idle, "Destroy")
	janitor:Add(CrateResult.OnClientEvent:Connect(function(data: any)
		requestedAt = -math.huge
		onResult(data)
	end), "Disconnect")
	bind()
end

return RewardRevealController
