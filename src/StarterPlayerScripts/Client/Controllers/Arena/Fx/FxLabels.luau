--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local FxBits = require("./FxBits")
local FxPartPool = require("./FxPartPool")

local FX = SceneryConfig.Fx
local DAMAGE = FX.Damage
local WORDS = FX.Words
local STAR_BURST = FX.StarBurst
local COMIC = FX.Comic
local ANCHOR_SIZE = Vector3.one * 0.2
local WHITE = Color3.new(1, 1, 1)
local POP_SECONDS = 0.2
local SETTLE_SECONDS = 0.15
local LINGER_SECONDS = 0.4
local QUAD = Enum.EasingStyle.Quad
local OUT = Enum.EasingDirection.Out
-- The perfect-shot crosshair (Assets/PerfectShot): the ring closes in from big and turned, the lock snaps on with a
-- flash bursting off it, holds, then fades.
local PERFECT_TEMPLATE = "PerfectShot"
local PERFECT_FROM = 2.4
local PERFECT_TURN = 60
local PERFECT_CLOSE = 0.22
local PERFECT_SNAP = 1.18
local PERFECT_SNAP_SECONDS = 0.14
local PERFECT_FLASH = 1.9
local PERFECT_FLASH_SECONDS = 0.35
local PERFECT_HOLD = 0.55
local PERFECT_FADE = 0.3

export type Ring = {
	from: number,
	to: number,
	color: Color3,
	seconds: number,
	thickness: number,
	delay: number,
}

type Comic = { text: string, color: Color3, textSize: number, popScale: number, tilt: number, seconds: number }

local FxLabels = {}

local log = Log.new("FxLabels")
local pool: FxPartPool.Pool? = nil

local function anchorAt(position: Vector3, lifetime: number): Part?
	local owner = pool
	if not owner then
		return nil
	end
	local cframe = CFrame.new(position)
	local anchor = FxPartPool.Take(owner, cframe, ANCHOR_SIZE, WHITE, Enum.Material.SmoothPlastic, Enum.PartType.Block)
	anchor.Transparency = 1
	FxPartPool.GiveLater(owner, anchor, lifetime)
	return anchor
end

local function billboardOn(anchor: Part, size: UDim2, onTop: boolean): BillboardGui
	local billboard = Instance.new("BillboardGui")
	billboard.Size = size
	billboard.AlwaysOnTop = onTop
	billboard.LightInfluence = 0
	billboard.Adornee = anchor
	return billboard
end

local function comicLabel(position: Vector3, comic: Comic)
	local anchor = anchorAt(position, comic.seconds + LINGER_SECONDS)
	if not anchor then
		return
	end
	local textSize = math.floor(comic.textSize * ScreenFit.Scale())
	local size = UDim2.fromOffset(math.max(160, #comic.text * textSize * 0.8), textSize * 1.8)
	local billboard = billboardOn(anchor, size, true)

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = COMIC.Font
	label.TextSize = textSize
	label.TextColor3 = comic.color
	label.Text = comic.text
	label.Rotation = FxArena.rng:NextNumber(-comic.tilt, comic.tilt)
	label.Parent = billboard

	local stroke = Instance.new("UIStroke")
	stroke.Color = COMIC.Stroke
	stroke.Thickness = math.max(2, textSize * COMIC.StrokePerSize)
	stroke.Parent = label

	local scale = Instance.new("UIScale")
	scale.Scale = 0
	scale.Parent = label
	billboard.Parent = anchor

	local seconds = comic.seconds
	FxArena.Tween(scale, POP_SECONDS, { Scale = comic.popScale }, Enum.EasingStyle.Back)
	task.delay(POP_SECONDS, function()
		if scale.Parent then
			FxArena.Tween(scale, SETTLE_SECONDS, { Scale = 1 }, QUAD, Enum.EasingDirection.InOut)
		end
	end)
	FxArena.Tween(label, seconds, { Rotation = label.Rotation * 0.25 }, Enum.EasingStyle.Elastic)
	FxArena.Tween(anchor, seconds, { Position = position + Vector3.new(0, DAMAGE.RiseStuds, 0) })
	local fadeDelay = seconds * 0.6
	local linear, fadeIn = Enum.EasingStyle.Linear, Enum.EasingDirection.In
	FxArena.Tween(label, seconds * 0.4, { TextTransparency = 1 }, linear, fadeIn, fadeDelay)
	FxArena.Tween(stroke, seconds * 0.4, { Transparency = 1 }, linear, fadeIn, fadeDelay)
end

local function damageColor(damage: number, lethal: boolean): Color3
	local colors = DAMAGE.Colors
	if lethal then
		return colors.Kill
	elseif damage >= DAMAGE.Big then
		return colors.Big
	elseif damage >= DAMAGE.Small then
		return colors.Mid
	end
	return colors.Small
end

function FxLabels.Reset(folder: Folder?)
	pool = if folder then FxPartPool.new(folder, "Label") else nil
end

function FxLabels.Ring(position: Vector3, ring: Ring)
	local anchor = anchorAt(position, ring.delay + ring.seconds + 0.2)
	if not anchor then
		return
	end
	local from, to = ArenaScale.Studs(ring.from), ArenaScale.Studs(ring.to)
	local billboard = billboardOn(anchor, UDim2.fromScale(from, from), false)
	local frame = Instance.new("Frame")
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.Parent = billboard
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = ring.color:Lerp(WHITE, 0.5)
	stroke.Thickness = ring.thickness
	stroke.Parent = frame
	billboard.Parent = anchor

	FxArena.Tween(billboard, ring.seconds, { Size = UDim2.fromScale(to, to) }, QUAD, OUT, ring.delay)
	FxArena.Tween(stroke, ring.seconds, { Transparency = 1, Thickness = 1 }, QUAD, OUT, ring.delay)
end

function FxLabels.Damage(position: Vector3, damage: number, lethal: boolean)
	local weight = math.clamp(damage / DAMAGE.Big, 0, 1)
	comicLabel(position, {
		text = `-{damage}`,
		color = damageColor(damage, lethal),
		textSize = math.floor(DAMAGE.MinTextSize + (DAMAGE.MaxTextSize - DAMAGE.MinTextSize) * weight),
		popScale = 1 + (DAMAGE.PopScale - 1) * math.max(weight, if lethal then 1 else 0),
		tilt = DAMAGE.Tilt,
		seconds = DAMAGE.Seconds,
	})
end

function FxLabels.Word(position: Vector3, kind: string, big: boolean)
	local words = WORDS.Lists[kind]
	local color = WORDS.Colors[kind]
	if not words or not color then
		return
	end
	comicLabel(position, {
		text = FxArena.Pick(words),
		color = color,
		textSize = if big then WORDS.BigTextSize else WORDS.TextSize,
		popScale = if big then 1.4 else 1.2,
		tilt = WORDS.Tilt,
		seconds = WORDS.Seconds,
	})
end

-- What a collected pickup gave, popping up where it was (an airdrop crate's "+1 SKYBREAKER").
function FxLabels.Pickup(position: Vector3, text: string, color: Color3)
	comicLabel(position, {
		text = text,
		color = color,
		textSize = WORDS.BigTextSize,
		popScale = 1.4,
		tilt = WORDS.Tilt,
		seconds = WORDS.Seconds * 1.4,
	})
end

local function starRays(billboard: BillboardGui)
	local offset = FxArena.rng:NextNumber(0, 180 / STAR_BURST.Rays)
	for index = 1, STAR_BURST.Rays do
		local even = index % 2 == 0
		local ray = Instance.new("Frame")
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.5)
		ray.Size = UDim2.fromScale(if even then 0.05 else 0.08, if even then 0.7 else 1)
		ray.Rotation = offset + (index - 1) * 180 / STAR_BURST.Rays
		ray.BorderSizePixel = 0
		ray.BackgroundColor3 = STAR_BURST.Colors[(index - 1) % #STAR_BURST.Colors + 1]
		ray.Parent = billboard
		local fade = { BackgroundTransparency = 1 }
		FxArena.Tween(ray, STAR_BURST.Seconds, fade, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
	end
end

function FxLabels.Perfect(position: Vector3)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local template = assets and assets:FindFirstChild(PERFECT_TEMPLATE)
	if not template or not template:IsA("BillboardGui") then
		log:WarnOnce(PERFECT_TEMPLATE, "ReplicatedStorage.Assets.%s (BillboardGui) is missing", PERFECT_TEMPLATE)
		return
	end
	local lifetime = PERFECT_CLOSE + PERFECT_SNAP_SECONDS + PERFECT_HOLD + PERFECT_FADE
	local anchor = anchorAt(position, lifetime + 0.1)
	if not anchor then
		return
	end
	local billboard = template:Clone()
	ArenaScale.Fit(billboard)
	local fit = ScreenFit.Scale()
	billboard.Size = UDim2.fromOffset(template.Size.X.Offset * fit, template.Size.Y.Offset * fit)
	billboard.Adornee = anchor
	local ring = billboard:FindFirstChild("ring") :: ImageLabel?
	local lock = billboard:FindFirstChild("lock") :: ImageLabel?
	local flash = billboard:FindFirstChild("flash") :: ImageLabel?
	if not ring or not lock or not flash then
		billboard:Destroy()
		return
	end
	local ringScale = ring:FindFirstChildOfClass("UIScale") :: UIScale
	local lockScale = lock:FindFirstChildOfClass("UIScale") :: UIScale
	local flashScale = flash:FindFirstChildOfClass("UIScale") :: UIScale
	ringScale.Scale = PERFECT_FROM
	ring.Rotation = PERFECT_TURN
	ring.ImageTransparency = 1
	billboard.Parent = anchor
	FxArena.Tween(ringScale, PERFECT_CLOSE, { Scale = 1 }, Enum.EasingStyle.Quart)
	FxArena.Tween(ring, PERFECT_CLOSE, { Rotation = 0, ImageTransparency = 0 }, Enum.EasingStyle.Quart)
	task.delay(PERFECT_CLOSE, function()
		if not billboard.Parent then
			return
		end
		ring.ImageTransparency = 1
		lock.ImageTransparency = 0
		lockScale.Scale = PERFECT_SNAP
		FxArena.Tween(lockScale, PERFECT_SNAP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
		flash.ImageTransparency = 0
		flashScale.Scale = 1
		FxArena.Tween(flashScale, PERFECT_FLASH_SECONDS, { Scale = PERFECT_FLASH }, QUAD)
		FxArena.Tween(flash, PERFECT_FLASH_SECONDS, { ImageTransparency = 1 }, QUAD)
		local fadeAt = PERFECT_SNAP_SECONDS + PERFECT_HOLD
		FxArena.Tween(lock, PERFECT_FADE, { ImageTransparency = 1 }, QUAD, Enum.EasingDirection.In, fadeAt)
		task.delay(fadeAt + PERFECT_FADE, function()
			billboard:Destroy()
		end)
	end)
end

function FxLabels.StarBurst(position: Vector3)
	local anchor = anchorAt(position, STAR_BURST.Seconds + 0.2)
	if not anchor then
		return
	end
	local start = ArenaScale.Studs(2)
	local billboard = billboardOn(anchor, UDim2.fromScale(start, start), false)
	starRays(billboard)
	billboard.Parent = anchor
	local reach = ArenaScale.Studs(STAR_BURST.Studs)
	FxArena.Tween(billboard, STAR_BURST.Seconds, { Size = UDim2.fromScale(reach, reach) }, Enum.EasingStyle.Quart)

	local rng = FxArena.rng
	local count = FxArena.Count(STAR_BURST.Bits)
	for index = 1, count do
		local theta = (index / count) * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
		local speed = rng:NextNumber(18, 30)
		FxBits.Spawn({
			position = position,
			velocity = Vector3.new(math.cos(theta) * speed, math.sin(theta) * speed, 0),
			size = Vector3.one * 0.5,
			color = FxArena.Pick(STAR_BURST.Colors),
			life = rng:NextNumber(0.4, 0.6),
			gravity = 15,
			neon = true,
			grounded = false,
		})
	end
end

return FxLabels
