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
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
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
local Style = require("./RevealStyle")
local RevealRewards = require("./RevealRewards")

local OpenCrate = Packet("OpenCrate")
local CrateResult = Packet("CrateResult")
local StarterClaimed = Packet("StarterClaimed")
local FunnelStep = Packet("FunnelStep")
local TutorialStep = Packet("TutorialStep")

local GUI_NAME = "LobbyReveal"
local ROOT_NAME = "Reveal"
local FOCUS_KEY = "RewardReveal"
-- Held from a PREVIEW press until the garage opens, so nothing auto-opens into the gap between them.
local PREVIEW_FOCUS_KEY = "RewardRevealPreview"
-- Which Pick Any Card item the cards on screen came from.
local PICK = { current = "PickCard" }
-- Items opened on the wheel; `current` is the one on screen.
local WHEEL = { Ids = { WheelSpin = true, LuckyWheel = true }, current = "WheelSpin" }
-- Level-up unlocks reuse the reveal; this source has no crate, so it skips the tap-to-open and the drop odds.
local LEVEL_UP_ID = "LevelUp"
local MAX_QUEUED = 8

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

local Rarity = RevealRewards.Rarity

local RewardRevealController = {}

local log = Log.new("RewardRevealController")

local janitor = Janitor.new()
local flow = Janitor.new()
local idle = Janitor.new()
local parts: Parts? = nil
local homes: { [GuiObject]: UDim2 } = {}
local sizes: { [GuiObject]: UDim2 } = {}
local tapHandler: (() -> ())? = nil
local queue: { { [string]: any } } = {}
local showing = false
local guard = { quietUntil = 0, requestedAt = -math.huge }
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
	local color = attribute(`Tier_{Style.TIERS[tier]}`)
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

-- The crate's own backdrop colour (a `Crate_<id>` attribute on Reveal), so each crate opens on its own look.
local function crateBackdrop(sourceId: string): Color3?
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
			piece.BackgroundColor3 = Style.CONFETTI_COLORS[math.random(#Style.CONFETTI_COLORS)]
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
	TextStyle.Apply(label, if tier then Style.TIER_TEXT[tier] else "ComicGold")
end

local function tagTier(tag: TextLabel, tier: number)
	tag.Text = string.upper(Style.TIERS[tier])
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
		local t = math.min(1, (os.clock() - started) / Style.COUNT_SECONDS)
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
	tween(gradient, Style.SHINE_SECONDS, { Offset = Vector2.new(1, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
end

-- A duplicate first lands as the item it was; then it is stamped DUPLICATE, the item spins away and its payout pops
-- in with the amount counting up.
function Dupe.convert(face: GuiObject, reward: { [string]: any })
	local icon = find(face, "icon") or find(face, "prize_icon")
	local amountLabel = find(face, "amount_text")
	local nameLabel = find(face, "name_text")
	local stamp = find(face, "dupe_stamp")
	local amount, name = RevealRewards.RewardLines(reward)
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
	collectAt = os.clock() + Style.GUARD_SECONDS.Collect
	tapHandler = claim
	-- The first match waits on these: players who never noticed the collect prompt sat on a frozen reveal and left.
	if shownSource == CrateConfig.Starter.id then
		TutorialStep:Fire({ step = "RollsCollect" })
		after(FirstMatchConfig.RollsCollectSeconds, function()
			if tapHandler == claim then
				claim()
			end
		end)
	end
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
	local style = Style.TIER_STYLE[tier]
	pause(Style.BANNER_DELAY)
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
	pause(Style.CLAIM_DELAY)
	showClaim()
end

local function swapTitle(text: string)
	local title = (parts :: Parts).title
	local home = homes[title]
	textAlpha(title, 1, Style.TEXT_FADE_SECONDS)
	after(Style.TEXT_FADE_SECONDS, function()
		title.Text = text
		title.Position = home - UDim2.fromScale(0, Style.TITLE_DROP * 0.5)
		tween(title, 0.4, { Position = home }, Enum.EasingStyle.Back)
		textAlpha(title, 0, 0.25)
	end)
end

-- One prize gets the stage to itself: it spins in big from `origin`, then its tag, amount and name appear.
local function heroReveal(prize: Frame, sourceId: string, reward: { [string]: any }, origin: Vector2?)
	local tier = RevealRewards.TierOf(sourceId, reward)
	local rarity = Rarity.of(reward)
	local color = if rarity then Rarity.color(rarity) else tierColor(tier)
	local icon = find(prize, "prize_icon") :: ImageLabel
	local glow = find(prize, "prize_glow") :: ImageLabel
	local tag = find(prize, "tier_text") :: TextLabel
	local amountLabel = find(prize, "amount_text") :: TextLabel
	local nameLabel = find(prize, "name_text") :: TextLabel
	local amount, name = RevealRewards.RewardLines(reward)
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
	swapTitle(Style.HERO_TITLE)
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
	tween(prize, Style.PRIZE_FLY_SECONDS, { Position = home, Rotation = 0 }, Enum.EasingStyle.Back)
	tween(scale, Style.PRIZE_FLY_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	play("Shell_Whoosh", 1.1, 0.3)
	play("UI_Pop", 1)
	after(Style.PRIZE_SETTLE, function()
		local style = Style.TIER_STYLE[tier]
		local center = centerOf(prize)
		shockwave(center, color, prize.AbsoluteSize.X * 2.8, 0.7)
		sparkles(center, style.sparkles, color, prize.AbsoluteSize.X * 1.2)
		twinkle(prize, color, tier * 2 + 2)
		textAlpha(prize, 0, Style.TEXT_FADE_SECONDS)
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
			prize.Position = home + UDim2.fromScale(0, math.sin(t) * Style.PRIZE_BOB)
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
	view.grid.CellSize = cellSizeFor(math.min(#rewards, Style.MAX_CARDS))
	table.clear(shownCards)
	local cells = {}
	for index, reward in rewards do
		if type(reward) ~= "table" or index > Style.MAX_CARDS then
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
		local tier = RevealRewards.TierOf(sourceId, reward)
		local rarity = Rarity.of(reward)
		local color = if rarity then Rarity.color(rarity) else tierColor(tier)
		face.ImageColor3 = if rarity or tier > 1
			then color:Lerp(Color3.new(0, 0, 0), Style.TIER_FACE_SHADE)
			else colorFor(tostring(reward.kind))
		glow.ImageColor3 = color
		local icon = find(face, "icon")
		if icon and icon:IsA("ImageLabel") then
			Loader.IconArt.Apply(icon, iconFor(reward))
		end
		local amount, name = RevealRewards.RewardLines(reward)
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
	local overall = RevealRewards.TopTier(sourceId, rewards)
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
			face.Rotation = (if math.random() < 0.5 then -1 else 1) * Style.DEAL_SPIN_DEGREES + math.random(-25, 25)
			scale.Scale = 0.2
			textAlpha(face, 1)
			face.Visible = true
			local seconds = if fast then 0.15 else Style.CARD_FLY_SECONDS
			tween(face, seconds, { Position = UDim2.fromScale(0.5, 0.5), Rotation = 0 }, Enum.EasingStyle.Back)
			tween(scale, seconds, { Scale = 1 }, Enum.EasingStyle.Back)
			tween(entry.glow, seconds, { ImageTransparency = 0.25 })
			play(Style.DEAL_SOUND, 0.9 + index * 0.05)
			play("UI_Pop", 0.95 + index * 0.07)
			after(seconds, function()
				play(Style.LAND_SOUND, 0.95 + index * 0.04)
				textAlpha(face, 0, Style.TEXT_FADE_SECONDS)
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
					sparkles(centerOf(face), Style.TIER_STYLE[entry.tier].sparkles // 2, entry.color, face.AbsoluteSize.X * 0.8)
					twinkle(face, entry.color, entry.tier * 2)
				end
			end)
			pause(Style.CARD_STEP)
		end
		pause(Style.CARD_FLY_SECONDS)
		task.wait(0.2)
		tapHandler = nil
		idle:Add(RunService.RenderStepped:Connect(function()
			local t = os.clock() * 2
			for index, entry in cells do
				entry.face.Position = UDim2.new(0.5, 0, 0.5, math.sin(t + index * 0.9) * Style.CARD_FLOAT)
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
		view.raysBack.Rotation = (view.raysBack.Rotation + dt * Style.RAYS_BACK_SPEED) % 360
		view.raysFront.Rotation = (view.raysFront.Rotation + dt * Style.RAYS_FRONT_SPEED) % 360
		local pulse = 1 + math.sin(os.clock() * 3) * Style.GLOW_PULSE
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
	tween(view.root, Style.FADE_SECONDS, { BackgroundTransparency = Style.BACKDROP_TRANSPARENCY })
	local titleHome = homes[view.title]
	view.title.Position = titleHome - UDim2.fromScale(0, Style.TITLE_DROP)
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
	guard.quietUntil = os.clock() + Style.GUARD_SECONDS.Reopen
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
	guard.quietUntil = os.clock() + Style.GUARD_SECONDS.Reopen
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
			RewardFly.Medals(centerOf(entry.face) + GuiService:GetGuiInset(), Style.CLAIM_COIN.Medals)
			longest = Style.CLAIM_COIN.Seconds
		end
		textAlpha(entry.face, 1, Style.TEXT_FADE_SECONDS)
		after(Style.TEXT_FADE_SECONDS + index * 0.05, function()
			tween(scaleOf(entry.face), 0.25, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		end)
	end
	if view.picks.Visible then
		-- The cards left behind fold away edge-on; the picked one (a shown card) pops and spins out with the rest.
		local step = 0
		for index, button in pickButtons do
			if index == pickedIndex then
				tween(button, 0.25 + Style.TEXT_FADE_SECONDS, { Rotation = 25 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
				continue
			end
			textAlpha(button, 1, Style.TEXT_FADE_SECONDS)
			local size = sizes[button]
			after(step * 0.06, function()
				tween(button, Style.PICK_CARD.ExitSeconds, { Size = UDim2.new(0, 0, size.Y.Scale, size.Y.Offset) }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
				if button:IsA("ImageButton") then
					tween(button, Style.PICK_CARD.ExitSeconds, { ImageTransparency = 1 })
				end
			end)
			step += 1
		end
	end
	textAlpha(view.subtitle, 1, 0.2)
	after(longest, function()
		tween(view.root, Style.FADE_SECONDS, { BackgroundTransparency = 1 })
		tween(view.raysBack, Style.FADE_SECONDS, { ImageTransparency = 1 })
		tween(view.raysFront, Style.FADE_SECONDS, { ImageTransparency = 1 })
		tween(view.glow, Style.FADE_SECONDS, { ImageTransparency = 1 })
		textAlpha(view.title, 1, Style.FADE_SECONDS)
		after(Style.FADE_SECONDS, close)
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
		object.Position = home + UDim2.fromScale(0, math.sin(t) * Style.BOB_HEIGHT)
		object.Rotation = math.sin(t * 0.75) * wobble
	end), "Disconnect")
end

local function dropIn(object: GuiObject)
	local home = homes[object]
	object.Position = home - UDim2.fromScale(0, Style.DROP_FROM)
	object.Visible = true
	tween(object, Style.DROP_SECONDS, { Position = home }, Enum.EasingStyle.Bounce)
	play("Transition_Close", 1.2, 0.35)
	after(Style.DROP_SECONDS * 0.36, function()
		play("Transition_Slam", 1.1, 0.3)
		shake(5, 0.15)
	end)
end

local crateRolls: (sourceId: string, rewards: { any }) -> boolean

local function burst(sourceId: string, rewards: { any }, tier: number)
	local view = parts :: Parts
	local style = Style.TIER_STYLE[tier]
	idle:Cleanup()
	play("Reveal_Burst")
	play("Blast_Small", 1.3, 0.3)
	tween(view.itemScale, Style.COVER.InSeconds, { Scale = 2.2 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(view.itemIcon, Style.COVER.InSeconds, { ImageTransparency = 1 })
	tween(view.itemGlow, Style.COVER.InSeconds, { ImageTransparency = 1 })
	view.flash.BackgroundTransparency = 1
	tween(view.flash, Style.COVER.InSeconds, { BackgroundTransparency = Style.COVER.Strength }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	after(Style.COVER.InSeconds + Style.COVER.HoldSeconds, function()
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
		tween(view.flash, Style.COVER.OutSeconds, { BackgroundTransparency = 1 })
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
		local t = math.min(1, (os.clock() - started) / Style.CLIMAX_SECONDS)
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
	local tier = RevealRewards.TopTier(sourceId, rewards)
	local crateColor = crateBackdrop(sourceId)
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
		local progress = taps / Style.TAPS_TO_OPEN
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
		if taps >= Style.TAPS_TO_OPEN then
			openNow()
		end
	end
	after(Style.DROP_SECONDS, function()
		startBob(view.item, homes[view.item], 0, 3)
		showSubtitle(`{tapWord()} TO OPEN!`)
		tapHandler = onTap
		after(Style.AUTO_SECONDS, openNow)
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
	local side = row.AbsoluteSize.Y * Style.ROLL.TILE_HEIGHT
	local aspect = template:FindFirstChildOfClass("UIAspectRatioConstraint")
	local pitch = side * (if aspect then aspect.AspectRatio else 1) + row.AbsoluteSize.Y * Style.ROLL.TILE_GAP
	local tiles, scales = {}, {}
	for index = 1, Style.ROLL.TILES do
		local tile = template:Clone()
		tile.Name = "tile"
		tile.AnchorPoint = Vector2.new(0.5, 0.5)
		tile.Size = UDim2.fromOffset(side, side)
		tile.Position = UDim2.new(0, direction * (index - 1) * pitch, 0.5, 0)
		tile.Visible = true
		paint(tile, if index == Style.ROLL.WIN_INDEX then win else pool[math.random(1, #pool)])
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
		lastIndex = Style.ROLL.START_INDEX,
		landed = false,
		land = function() end,
	}
	strip.Position = Rolls.stripOffsetFor(roll, Style.ROLL.START_INDEX, 0)
	return roll
end

-- Tiles swell as they pass under the needle; the winner gets an extra kick when its row lands.
function Rolls.magnify(roll: RollRow, dt: number)
	local at = Rolls.rollPosition(roll)
	local nearest = math.floor(at + 0.5)
	for index = math.max(1, nearest - 2), math.min(#roll.tiles, nearest + 2) do
		local lens = math.max(0, 1 - math.abs(index - at))
		local boost = if index == Style.ROLL.WIN_INDEX then roll.boost else 0
		roll.scales[index].Scale = 1 + Style.ROLL.LENS * lens + boost
	end
	roll.boost *= Style.ROLL.BOOST_DECAY ^ (dt * 60)
end

function Rolls.landRoll(roll: RollRow, order: number)
	local winner = roll.tiles[Style.ROLL.WIN_INDEX]
	tween(roll.strip, Style.ROLL.SETTLE_SECONDS, { Position = Rolls.stripOffsetFor(roll, Style.ROLL.WIN_INDEX, 0) }, Enum.EasingStyle.Back)
	for index, tile in roll.tiles do
		if index == Style.ROLL.WIN_INDEX then
			continue
		end
		if tile:IsA("ImageLabel") then
			tween(tile, 0.3, { ImageTransparency = Style.ROLL.DIM })
		end
		local icon = tile:FindFirstChild("icon")
		if icon and icon:IsA("ImageLabel") then
			tween(icon, 0.3, { ImageTransparency = Style.ROLL.DIM })
		end
	end
	local style = Style.TIER_STYLE[roll.tier]
	local color = roll.color
	roll.boost = Style.ROLL.LAND_BOOST * (1 + (roll.tier - 1) * 0.5)
	after(Style.ROLL.SETTLE_SECONDS * 0.5, function()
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
	pause(Style.ROLL.HOLD_SECONDS)
	for _, roll in spins do
		if roll.row:IsA("CanvasGroup") then
			tween(roll.row, Style.ROLL.FADE_SECONDS, { GroupTransparency = 1 })
		end
		tween(scaleOf(roll.row), Style.ROLL.FADE_SECONDS, { Scale = 0.9 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	local needle = rolls:FindFirstChild("needle")
	if needle and needle:IsA("GuiObject") then
		needle.Visible = false
	end
	swapTitle(`YOU GOT {#spins} WEAPONS!`)
	play("Reveal_Burst")
	flash(0.6)
	local origin = centerOf(rolls)
	after(Style.ROLL.FADE_SECONDS, function()
		rolls.Visible = false
		revealCards(CrateConfig.Starter.id, rewards, origin)
	end)
end

-- Any reward on a reel tile: its picture on its own rarity colour, else its tier's (its kind's when common).
function Rolls.paintReward(sourceId: string): (GuiObject, any) -> ()
	return function(tile: GuiObject, reward: any)
		if tile:IsA("ImageLabel") then
			local tier = RevealRewards.TierOf(sourceId, reward)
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
	if #pool > 0 and #pool < Style.ROLL.MIN_VARIETY then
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
			local tier = RevealRewards.TierOf(sourceId, reward)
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
		rowScale.Scale = Style.ROLL.ROW_FROM
		if roll.row:IsA("CanvasGroup") then
			roll.row.GroupTransparency = 1
		end
		after((order - 1) * Style.ROLL.ROW_IN, function()
			tween(rowScale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
			if roll.row:IsA("CanvasGroup") then
				tween(roll.row, 0.3, { GroupTransparency = 0 })
			end
			play("UI_Pop", 0.9 + order * 0.08, 0.5)
		end)
		local jitter = (math.random() * 2 - 1) * Style.ROLL.JITTER
		local seconds = Style.ROLL.SECONDS + (order - 1) * Style.ROLL.STAGGER
		roll.land = function()
			if roll.landed then
				return
			end
			roll.landed = true
			Rolls.landRoll(roll, order)
			remaining -= 1
		end
		after(#spins * Style.ROLL.ROW_IN + 0.25, function()
			if roll.landed then
				return
			end
			play(Style.DEAL_SOUND, 0.9 + order * 0.06)
			tween(roll.strip, seconds, { Position = Rolls.stripOffsetFor(roll, Style.ROLL.WIN_INDEX, jitter) }, Enum.EasingStyle.Quart)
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
			if not roll.landed and now - lastTick >= Style.ROLL.TICK_GAP then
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
				tween(roll.strip, Style.ROLL.SKIP_SECONDS, { Position = Rolls.stripOffsetFor(roll, Style.ROLL.WIN_INDEX, 0) }, Enum.EasingStyle.Quad)
				after(Style.ROLL.SKIP_SECONDS, roll.land)
			end
		end
	end
	while remaining > 0 do
		task.wait()
	end
	tapHandler = nil
	task.wait(Style.ROLL.SETTLE_SECONDS + Style.ROLL.HOLD_SECONDS)
	ticking:Disconnect()
	for _, roll in spins do
		if roll.row:IsA("CanvasGroup") then
			tween(roll.row, Style.ROLL.FADE_SECONDS, { GroupTransparency = 1 })
		end
		tween(scaleOf(roll.row), Style.ROLL.FADE_SECONDS, { Scale = 0.9 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	task.wait(Style.ROLL.FADE_SECONDS)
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
		if type(reward) == "table" and #list < Style.MAX_CARDS then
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
	tween(view.root, Style.FADE_SECONDS, { BackgroundTransparency = Style.ROLL.BACKDROP })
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
			roll.tier = RevealRewards.TierOf(CrateConfig.Starter.id, reward)
			table.insert(spins, roll)
			table.insert(shownRewards, reward)
		end
	end
	local remaining = #spins
	for order, roll in spins do
		local rowScale = scaleOf(roll.row)
		rowScale.Scale = Style.ROLL.ROW_FROM
		if roll.row:IsA("CanvasGroup") then
			roll.row.GroupTransparency = 1
		end
		after((order - 1) * Style.ROLL.ROW_IN, function()
			tween(rowScale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
			if roll.row:IsA("CanvasGroup") then
				tween(roll.row, 0.3, { GroupTransparency = 0 })
			end
			play("UI_Pop", 0.9 + order * 0.08, 0.5)
		end)
		local jitter = (math.random() * 2 - 1) * Style.ROLL.JITTER
		local seconds = Style.ROLL.SECONDS + (order - 1) * Style.ROLL.STAGGER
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
					task.wait(Style.ROLL.SETTLE_SECONDS)
					Rolls.finishRolls(spins, shownRewards)
				end), true)
			end
		end
		after(#spins * Style.ROLL.ROW_IN + 0.25, function()
			if roll.landed then
				return
			end
			tween(roll.strip, seconds, { Position = Rolls.stripOffsetFor(roll, Style.ROLL.WIN_INDEX, jitter) }, Enum.EasingStyle.Quart)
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
			if not roll.landed and now - lastTick >= Style.ROLL.TICK_GAP then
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
				tween(roll.strip, Style.ROLL.SKIP_SECONDS, { Position = Rolls.stripOffsetFor(roll, Style.ROLL.WIN_INDEX, 0) }, Enum.EasingStyle.Quad)
				after(Style.ROLL.SKIP_SECONDS, roll.land)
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
			bulb.BackgroundColor3 = if (index + step) % 2 == 0 then color else Style.BULB_OFF
		end
	end), "Disconnect")
end

local function wheelWin(rewards: { any }, tier: number, slice: number, sliceAngle: number)
	local view = parts :: Parts
	local style = Style.TIER_STYLE[tier]
	idle:Cleanup()
	view.pointer.Rotation = 0
	tween(view.disc, 0.3, { ImageColor3 = Style.DIMMED_DISC })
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
		view.win.ImageTransparency = Style.WIN_GLOW + math.sin(os.clock() * 8) * Style.WIN_GLOW_PULSE
	end), "Disconnect")
	chaseBulbs(function()
		return Style.BULB_CHASE_SPEED * 3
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
	after(Style.WIN_HOLD_SECONDS, function()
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
	local jitter = (math.random() * 2 - 1) * math.min(Style.SPIN_JITTER, sliceAngle / 3)
	-- Slice 1 sits under the pointer at rest and slices run clockwise, so turning back by a slice's angle brings it up.
	local target = Style.SPIN_TURNS * 360 - (sliceFor(reward) - 1) * sliceAngle + jitter
	play("Angle_Adjust", 0.7)
	tween(view.disc, Style.WINDUP_SECONDS, { Rotation = -Style.WINDUP_DEGREES }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	local lastRotation = -Style.WINDUP_DEGREES
	local speedNow = 0
	after(Style.WINDUP_SECONDS, function()
		play("Transition_Open", 0.8, 0.3)
		tween(view.disc, Style.SPIN_SECONDS, { Rotation = target }, Enum.EasingStyle.Quart)
		local lastSlice = math.floor((view.disc.Rotation + sliceAngle / 2) / sliceAngle)
		local kick = 0
		chaseBulbs(function()
			return Style.BULB_CHASE_SPEED * (0.5 + speedNow / 400)
		end, Style.BULB_ON)
		flow:Add(RunService.RenderStepped:Connect(function(dt: number)
			local rotation = view.disc.Rotation
			speedNow = math.abs(rotation - lastRotation) / math.max(dt, 1e-3)
			lastRotation = rotation
			local slice = math.floor((rotation + sliceAngle / 2) / sliceAngle)
			if slice ~= lastSlice then
				lastSlice = slice
				kick = Style.POINTER_KICK
				play("Angle_Adjust", 1 + math.random() * 0.15, 0.6)
			end
			kick *= 0.8
			view.pointer.Rotation = -kick
		end), "Disconnect")
		after(Style.SPIN_SECONDS, function()
			wheelWin(rewards, tier, sliceFor(reward), sliceAngle)
		end)
	end)
end

local function wheelFlow(rewards: { any })
	local view = parts :: Parts
	local tier = RevealRewards.TopTier(WHEEL.current, rewards)
	labelWheel()
	view.wheel.Visible = true
	view.wheelScale.Scale = 0
	view.wheel.Rotation = -120
	tween(view.wheelScale, 0.55, { Scale = 1 }, Enum.EasingStyle.Back)
	tween(view.wheel, 0.55, { Rotation = 0 }, Enum.EasingStyle.Back)
	play("Transition_Close", 1.1, 0.35)
	tintBackdrop(tierColor(1), 0.5)
	chaseBulbs(function()
		return Style.BULB_CHASE_SPEED * 0.5
	end, Style.BULB_ON)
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
			view.hubScale.Scale = 1 + math.sin(os.clock() * 5) * Style.HUB_BREATHE
		end), "Disconnect")
		after(Style.AUTO_SECONDS, spin)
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
		button.Rotation = Style.PICK_CARD.Fan[index] or 0
		button.ZIndex = Style.PICK_CARD.Z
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
	local turnFrom, turnTo = Style.PICK_CARD.Fan[from] or 0, Style.PICK_CARD.Fan[to] or 0
	local lift = if over then Style.PICK_CARD.SwapArc else -Style.PICK_CARD.SwapArc * 0.5
	local grow = if over then Style.PICK_CARD.SwapGrow else -Style.PICK_CARD.SwapGrow * 0.5
	local scale = scaleOf(card)
	card.ZIndex = if over then Style.PICK_CARD.Z + 1 else Style.PICK_CARD.Z
	local began = os.clock()
	local moving: RBXScriptConnection
	moving = RunService.RenderStepped:Connect(function()
		local alpha = math.min(1, (os.clock() - began) / Style.PICK_CARD.SwapSeconds)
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
		after(Style.PICK_CARD.SwapSeconds, function()
			for index, card in pickButtons do
				card.Position = homes[card]
				card.Rotation = Style.PICK_CARD.Fan[index] or 0
				card.ZIndex = Style.PICK_CARD.Z
				scaleOf(card).Scale = 1
			end
			play("Card_Flip", 1.2, 0.5)
			after(Style.PICK_CARD.SwapGap, function()
				swap(left - 1)
			end)
		end)
	end
	swap(Style.PICK_CARD.Swaps)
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
			tween(card, 0.25, { Position = homes[card], Rotation = Style.PICK_CARD.Fan[other] or 0 })
		end
	end
	tween(button, 0.3, { Position = homes[button] - UDim2.fromScale(0, Style.PICK_CARD.Lift), Rotation = 0 }, Enum.EasingStyle.Back)
	-- An anticipation squash and pop while the server rolls, instead of a jitter.
	local scale = scaleOf(button)
	tween(scale, Style.PICK_CARD.ShakeSeconds * 0.4, { Scale = Style.HOVER_SCALE * 0.94 }, Enum.EasingStyle.Quad)
	after(Style.PICK_CARD.ShakeSeconds * 0.4, function()
		tween(scale, Style.PICK_CARD.ShakeSeconds * 0.6, { Scale = Style.HOVER_SCALE * 1.06 }, Enum.EasingStyle.Back)
	end)
	play("UI_Pop", 1.2)
	pickReadyAt = os.clock() + Style.PICK_CARD.ShakeSeconds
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
		after((index - 1) * Style.PICK_CARD.DealStep, function()
			tween(button, 0.5, { Position = home, Rotation = Style.PICK_CARD.Fan[index] or 0 }, Enum.EasingStyle.Back)
			play("Shell_Whoosh", 1 + index * 0.1, 0.4)
		end)
		flow:Add(button.Activated:Connect(function()
			choosePick(index)
		end), "Disconnect")
		flow:Add(button.MouseEnter:Connect(function()
			if choosing then
				tween(scaleOf(button), 0.15, { Scale = Style.HOVER_SCALE }, Enum.EasingStyle.Back)
				play("UI_Hover")
			end
		end), "Disconnect")
		flow:Add(button.MouseLeave:Connect(function()
			if choosing then
				tween(scaleOf(button), 0.15, { Scale = 1 })
			end
		end), "Disconnect")
	end
	after(#pickButtons * Style.PICK_CARD.DealStep + 0.4, function()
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
	textAlpha(button, 1, Style.PICK_CARD.FlipSeconds * 0.6)
	tween(button, Style.PICK_CARD.FlipSeconds, { Size = UDim2.new(0, 0, size.Y.Scale, size.Y.Offset) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	play("Shell_Whoosh", 1.5, 0.3)
	after(Style.PICK_CARD.FlipSeconds, function()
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
		tween(button, Style.PICK_CARD.FlipSeconds * 1.6, { Size = size }, Enum.EasingStyle.Back)
		textAlpha(button, 0, Style.PICK_CARD.FlipSeconds * 2)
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
	local tier = if type(reward) == "table" then RevealRewards.TierOf(PICK.current, reward) else 1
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
			local style = Style.TIER_STYLE[tier]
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
		after(Style.PICK_CARD.OthersFlipDelay, function()
			local otherIndex = 1
			local step = 0
			for index, card in pickButtons do
				if index ~= picked then
					local value = tonumber(others[otherIndex]) or 0
					otherIndex += 1
					after(step * Style.PICK_CARD.OthersFlipStep, function()
						flipCard(card, value, Style.PICK_CARD.OthersDim, function()
							play("UI_Pop", 0.8, 0.3)
						end)
					end)
					step += 1
				end
			end
			after(step * Style.PICK_CARD.OthersFlipStep + Style.PICK_CARD.FlipSeconds * 2, function()
				if best and #others > 0 then
					showSubtitle("BEST PICK!", 4)
					play("Reveal_Chime", 1.2)
					twinkle(button, tierColor(4), 6)
				end
				after(Style.CLAIM_DELAY, showClaim)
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
			ClientReady.WaitForLoadingDone(Style.ROLL.LOADING_WAIT)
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
	-- Reported from here rather than when the server sends them: they wait out the loading screen and the splash.
	if sourceId == CrateConfig.Starter.id then
		TutorialStep:Fire({ step = "Rolls" })
	end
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
		log:WarnOnce(
			`{GUI_NAME}/{ROOT_NAME}`,
			"%s/%s (Frame) is missing; crate and reward reveals are not shown",
			GUI_NAME,
			ROOT_NAME
		)
		return
	end
	local ok, built = pcall(collect, root)
	if not ok then
		log:WarnOnce(
			`{GUI_NAME}/{ROOT_NAME}/parts`,
			"%s/%s is missing a part (%s); crate and reward reveals are not shown",
			GUI_NAME,
			ROOT_NAME,
			tostring(built)
		)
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
	if showing or now < guard.quietUntil or now - guard.requestedAt < Style.GUARD_SECONDS.Request then
		return false
	end
	guard.requestedAt = now
	return true
end

function RewardRevealController:Init() end

function RewardRevealController:Start()
	janitor:Add(flow, "Destroy")
	janitor:Add(idle, "Destroy")
	janitor:Add(CrateResult.OnClientEvent:Connect(function(data: any)
		guard.requestedAt = -math.huge
		onResult(data)
	end), "Disconnect")
	bind()
end

return RewardRevealController
