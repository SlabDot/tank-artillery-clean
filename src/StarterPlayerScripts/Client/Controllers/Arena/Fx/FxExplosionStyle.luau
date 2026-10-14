--!strict
local Players = game:GetService("Players")

local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")

export type Look = {
	color: Color3,
	hot: Color3,
	ring: Color3,
	sparks: { Color3 }?,
	smoke: ColorSequence?,
	explosion: ExplosionConfig.Explosion,
}

local ANCHOR_SIZE = Vector3.one * 0.2
local GLYPH_DEPTH = 2
local LINEAR = Enum.EasingStyle.Linear
local IN = Enum.EasingDirection.In

local FxExplosionStyle = {}

local function explosionOf(userId: number): ExplosionConfig.Explosion
	local player = Players:GetPlayerByUserId(userId)
	local chosen = ExplosionConfig.Get(
		FxArena.explosionFor[userId] or (if player then player:GetAttribute("ExplosionId") else nil)
	)
	return (chosen or ExplosionConfig.Get(ExplosionConfig.Default)) :: ExplosionConfig.Explosion
end

local function lookOf(explosion: ExplosionConfig.Explosion, weaponColor: Color3, defaultHot: Color3): Look
	local palette = explosion.palette
	if not palette then
		return { color = weaponColor, hot = defaultHot, ring = weaponColor, explosion = explosion }
	end
	return {
		color = palette.fireball:Lerp(weaponColor, ExplosionConfig.WeaponBlend),
		hot = palette.hot,
		ring = palette.ring,
		sparks = palette.sparks,
		smoke = ColorSequence.new(palette.smokeDark, palette.smokeLight),
		explosion = explosion,
	}
end

-- The equipped style of `userId`: what their kills explode in.
function FxExplosionStyle.For(userId: number, weaponColor: Color3, defaultHot: Color3): Look
	return lookOf(explosionOf(userId), weaponColor, defaultHot)
end

-- The default style every shell blast uses, whoever fired it.
function FxExplosionStyle.Default(weaponColor: Color3, defaultHot: Color3): Look
	return lookOf(ExplosionConfig.Get(ExplosionConfig.Default) :: ExplosionConfig.Explosion, weaponColor, defaultHot)
end

local function glyph(folder: Folder, position: Vector3, target: Vector3, explosion: ExplosionConfig.Explosion)
	local seconds = ExplosionConfig.GlyphSeconds
	local textSize = math.floor(ExplosionConfig.GlyphTextSize * ScreenFit.Scale())
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = ArenaScale.Vector(ANCHOR_SIZE)
	anchor.Position = ArenaScale.Out(position)

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(textSize * 1.6, textSize * 1.6)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Adornee = anchor
	billboard.Parent = anchor

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.TextSize = textSize
	label.Text = FxArena.Pick(explosion.glyphs)
	label.TextColor3 = FxArena.Pick(explosion.glyphColors)
	label.TextStrokeTransparency = 0.6
	label.Rotation = FxArena.rng:NextNumber(-25, 25)
	label.Parent = billboard
	anchor.Parent = folder

	FxArena.Tween(anchor, seconds, { Position = target })
	FxArena.Tween(label, seconds * 0.5, { TextTransparency = 1, TextStrokeTransparency = 1 }, LINEAR, IN, seconds * 0.5)
	task.delay(seconds + 0.1, anchor.Destroy, anchor)
end

local function burst(position: Vector3, radius: number, explosion: ExplosionConfig.Explosion)
	local folders = FxArena.folders
	if not FxArena.active or not folders or #explosion.glyphs == 0 or #explosion.glyphColors == 0 then
		return
	end
	local rng = FxArena.rng
	local count = FxArena.Count(ExplosionConfig.GlyphCount)
	for index = 1, count do
		local theta = (index / count) * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
		local reach = radius * ExplosionConfig.GlyphReach * rng:NextNumber(0.7, 1.1)
		local offset = Vector3.new(math.cos(theta) * reach, math.abs(math.sin(theta)) * reach + radius * 0.3, 0)
		local start = position + Vector3.new(0, 0, GLYPH_DEPTH)
		glyph(folders.labels, start, start + offset, explosion)
	end
end

function FxExplosionStyle.Glyphs(position: Vector3, radius: number, look: Look, delay: number)
	if delay > 0 then
		task.delay(delay, burst, position, radius, look.explosion)
	else
		burst(position, radius, look.explosion)
	end
end

return FxExplosionStyle
