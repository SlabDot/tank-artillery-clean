--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")

-- Each skin's own shot in the Versus intro. A ViewportFrame draws no particles, trails or beams, so the weapons' own
-- effects come in two ways that do draw: their models (Assets/WeaponModels) fly as projectiles, and their particle
-- textures go on camera-facing decal cards. A skin without a shot fires the plain shell.
-- `eye` is the viewport camera's position, which the cards turn to face.
export type Shot = { world: Instance, tip: Vector3, direction: Vector3, eye: Vector3 }

local rgb = Color3.fromRGB
local GRAVITY = 30
local SPEED = 55
local LIFE = 0.7
-- Single-frame particle textures from the weapons' effects; a flipbook texture would show its whole grid on a card.
local GLOW = "rbxassetid://8708637750"
local SMOKE = "rbxassetid://17685959887"
local SPECKS = "rbxassetid://17685964937"
local STAR = "rbxassetid://13853120945"
local CARD_DEPTH = 0.05
local MUZZLE_COLOR = rgb(255, 200, 120)
local MUZZLE_SECONDS = 0.2
-- The cannon still booms under a skin's own sound, quieter, so every shot keeps its weight.
local CANNON_VOLUME = 0.35
local SIGNATURE_VOLUME = 1
local FLAME_PUFFS = 24
local FLAME_GAP = 0.025
local FLAME_REACH = 26
local FLAME_SECONDS = 0.5
local FLAME_COLORS = { rgb(255, 245, 160), rgb(255, 190, 60), rgb(255, 120, 30) }
local CONFETTI = { rgb(255, 80, 80), rgb(255, 200, 60), rgb(90, 200, 255), rgb(140, 230, 90), rgb(220, 120, 255) }
local PIXELS = { rgb(80, 255, 120), rgb(80, 200, 255), rgb(255, 90, 200) }
local WEAPON_STUDS = 3.5

local IntroShots = {}

function IntroShots.Between(range: NumberRange): number
	return range.Min + math.random() * (range.Max - range.Min)
end

-- A direction within `angle` radians of `direction`.
function IntroShots.Spread(direction: Vector3, angle: number): Vector3
	local turn = CFrame.Angles((math.random() * 2 - 1) * angle, (math.random() * 2 - 1) * angle, 0)
	return (CFrame.lookAt(Vector3.zero, direction) * turn).LookVector
end

local function settle(part: BasePart, size: Vector3, color: Color3, neon: boolean, world: Instance)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color = color
	part.Size = size
	part.Parent = world
end

function IntroShots.Ball(world: Instance, position: Vector3, size: number, color: Color3, neon: boolean): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	part.Position = position
	settle(part, Vector3.one * size, color, neon, world)
	return part
end

local function block(world: Instance, position: Vector3, size: Vector3, color: Color3, neon: boolean): Part
	local part = Instance.new("Part")
	part.Position = position
	settle(part, size, color, neon, world)
	return part
end

-- Moves `body` (a part or a model) from `from` at `velocity` under `gravity` for `seconds`, tumbling at `spin` radians
-- per second (keeping its facing when 0), then removes it. `bounce` turns it back up off the starting height.
function IntroShots.Fly(
	body: PVInstance,
	from: Vector3,
	velocity: Vector3,
	gravity: number,
	seconds: number,
	spin: number?,
	bounce: boolean?
)
	local started = os.clock()
	local facing = body:GetPivot().Rotation
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		if t >= seconds or not body.Parent then
			connection:Disconnect()
			body:Destroy()
			return
		end
		local offset = velocity * t + Vector3.new(0, -gravity / 2 * t * t, 0)
		if bounce and offset.Y < 0 then
			offset = Vector3.new(offset.X, math.abs(offset.Y) * 0.6, offset.Z)
		end
		body:PivotTo(CFrame.new(from + offset) * facing * CFrame.Angles(0, 0, (spin or 0) * t))
	end)
end

local function tween(target: Instance, seconds: number, props: { [string]: any })
	TweenService:Create(target, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
	task.delay(seconds, target.Destroy, target)
end

-- A camera-facing card showing `texture`, growing from `size` to `grow` and fading as it drifts by `drift`.
local function card(
	shot: Shot,
	texture: string,
	color: Color3,
	at: Vector3,
	size: number,
	grow: number,
	drift: Vector3,
	seconds: number
)
	local plate = Instance.new("Part")
	plate.Transparency = 1
	settle(plate, Vector3.new(size, size, CARD_DEPTH), color, false, shot.world)
	plate.CFrame = CFrame.lookAt(at, shot.eye)
	local decal = Instance.new("Decal")
	decal.Texture = texture
	decal.Color3 = color
	decal.Face = Enum.NormalId.Front
	decal.Parent = plate
	tween(plate, seconds, { Size = Vector3.new(grow, grow, CARD_DEPTH), CFrame = CFrame.lookAt(at + drift, shot.eye) })
	tween(decal, seconds, { Transparency = 1 })
end

local function muzzle(shot: Shot, color: Color3?)
	card(shot, GLOW, color or MUZZLE_COLOR, shot.tip, 1, 6, Vector3.zero, MUZZLE_SECONDS)
end

local function smoke(shot: Shot, count: number, color: Color3, grow: number)
	for _ = 1, count do
		local drift = IntroShots.Spread(shot.direction, 0.7) * grow * 0.6 + Vector3.new(0, grow * 0.4, 0)
		card(shot, SMOKE, color, shot.tip, grow * 0.3, grow, drift, IntroShots.Between(NumberRange.new(0.7, 1.2)))
	end
end

local function sparkle(shot: Shot, texture: string, count: number, color: Color3, reach: number)
	for _ = 1, count do
		local drift = IntroShots.Spread(shot.direction, 0.9) * reach * IntroShots.Between(NumberRange.new(0.4, 1))
		card(shot, texture, color, shot.tip, 1.4, 0.4, drift, IntroShots.Between(NumberRange.new(0.4, 0.7)))
	end
end

-- The cannon's boom under the skin's own sound, at full volume so it carries over the intro.
local function sound(name: string, speed: number?, cannon: boolean?)
	if cannon ~= false then
		Sfx.Play("Tank_Shot", CANNON_VOLUME)
	end
	Sfx.Play(name, SIGNATURE_VOLUME, speed)
end

local function launch(shot: Shot, body: PVInstance, speed: number, gravity: number, spin: number?, bounce: boolean?)
	IntroShots.Fly(body, shot.tip, shot.direction * speed, gravity, LIFE, spin, bounce)
end

-- Points a part's length (its X) along the shot.
local function along(shot: Shot): CFrame
	return CFrame.lookAt(shot.tip, shot.tip + shot.direction) * CFrame.Angles(0, math.pi / 2, 0)
end

local function spray(shot: Shot, count: number, colors: { Color3 }, size: number, angle: number, neon: boolean)
	for _ = 1, count do
		local bit = block(shot.world, shot.tip, Vector3.one * size, colors[math.random(#colors)], neon)
		local velocity = IntroShots.Spread(shot.direction, angle) * IntroShots.Between(NumberRange.new(20, 40))
		IntroShots.Fly(bit, shot.tip, velocity, GRAVITY, IntroShots.Between(NumberRange.new(0.4, 0.8)), 8)
	end
end

-- A weapon's own model as the projectile, nose-first when it has a NoseAngle.
local function weapon(shot: Shot, name: string): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local models = assets and assets:FindFirstChild("WeaponModels")
	local source = models and models:FindFirstChild(name)
	if not source or not source:IsA("Model") then
		return nil
	end
	local model = source:Clone()
	local extents = model:GetExtentsSize()
	model:ScaleTo(WEAPON_STUDS / math.max(extents.X, extents.Y, extents.Z, 0.1))
	local nose = model:GetAttribute("NoseAngle")
	local noseTurn = if type(nose) == "number" then math.rad(nose) else 0
	local heading = math.atan2(shot.direction.Y, shot.direction.X) - noseTurn
	model:PivotTo(CFrame.new(shot.tip) * CFrame.Angles(0, 0, heading))
	model.Parent = shot.world
	return model
end

local SIGNATURES: { [string]: (shot: Shot) -> () } = {}

-- Fire breath: the explosion glow, tinted from white-hot to red, streams out of the barrel and cools to smoke.
SIGNATURES.Dragon = function(shot)
	sound("Flame_Whoosh", 0.9, false)
	for index = 0, FLAME_PUFFS - 1 do
		task.delay(index * FLAME_GAP, function()
			local reach = FLAME_REACH * IntroShots.Between(NumberRange.new(0.6, 1))
			local drift = IntroShots.Spread(shot.direction, 0.18) * reach + Vector3.new(0, reach * 0.12, 0)
			local color = FLAME_COLORS[math.random(#FLAME_COLORS)]
			card(shot, GLOW, color, shot.tip, 1.5, 7, drift, FLAME_SECONDS)
		end)
	end
	task.delay(FLAME_PUFFS * FLAME_GAP, smoke, shot, 4, rgb(90, 80, 80), 6)
end

SIGNATURES.Pirate = function(shot)
	sound("Fire_Heavy", 0.85, false)
	muzzle(shot)
	smoke(shot, 6, rgb(220, 220, 220), 7)
	launch(shot, IntroShots.Ball(shot.world, shot.tip, 1.4, rgb(30, 30, 34), false), SPEED, GRAVITY * 1.4)
end

SIGNATURES.Balloon = function(shot)
	sound("Pop_Small")
	local balloon = IntroShots.Ball(shot.world, shot.tip, 2.2, CONFETTI[math.random(#CONFETTI)], false)
	local rise = Vector3.new(shot.direction.X * 18, 14, shot.direction.Z * 18)
	tween(balloon, 0.55, { Position = shot.tip + rise })
	task.delay(0.55, function()
		Sfx.Play("Bubble_Pop", SIGNATURE_VOLUME)
		local popped = { world = shot.world, tip = shot.tip + rise, direction = Vector3.yAxis, eye = shot.eye }
		spray(popped, 14, CONFETTI, 0.4, 1.4, false)
		sparkle(popped, SPECKS, 6, rgb(255, 255, 255), 6)
	end)
end

SIGNATURES.Pixel = function(shot)
	sound("Zap", 1.4)
	muzzle(shot, PIXELS[2])
	for index = 0, 7 do
		task.delay(index * 0.04, function()
			local pixel = block(shot.world, shot.tip, Vector3.one * 0.8, PIXELS[index % #PIXELS + 1], true)
			launch(shot, pixel, SPEED * 1.1, 0)
		end)
	end
end

SIGNATURES.Arcade = function(shot)
	sound("Reveal_Chime", 1.3)
	muzzle(shot, rgb(255, 60, 220))
	sparkle(shot, STAR, 6, rgb(255, 230, 90), 8)
	launch(shot, IntroShots.Ball(shot.world, shot.tip, 1.3, rgb(255, 60, 220), true), SPEED * 0.8, GRAVITY * 2, 0, true)
end

SIGNATURES.Cardboard = function(shot)
	sound("Pop_Small", 0.8)
	smoke(shot, 2, rgb(200, 170, 120), 4)
	launch(shot, IntroShots.Ball(shot.world, shot.tip, 1.5, rgb(196, 160, 110), false), SPEED * 0.6, GRAVITY * 1.5, 6)
end

SIGNATURES.Scrapyard = function(shot)
	sound("Tank_Hit")
	muzzle(shot)
	sparkle(shot, SPECKS, 6, rgb(255, 200, 120), 8)
	spray(shot, 9, { rgb(110, 110, 116), rgb(150, 120, 90), rgb(70, 72, 78) }, 0.6, 0.35, false)
end

SIGNATURES.Wooden = function(shot)
	sound("Dirt_Mound")
	muzzle(shot)
	local log = block(shot.world, shot.tip, Vector3.new(2.6, 0.9, 0.9), rgb(130, 90, 50), false)
	log.CFrame = along(shot)
	launch(shot, log, SPEED * 0.8, GRAVITY, 9)
end

SIGNATURES.Brick = function(shot)
	sound("Dirt_Mound", 0.8)
	muzzle(shot)
	smoke(shot, 3, rgb(190, 120, 100), 5)
	local brick = block(shot.world, shot.tip, Vector3.new(1.8, 0.9, 0.9), rgb(170, 70, 50), false)
	launch(shot, brick, SPEED * 0.7, GRAVITY * 1.6, 5)
end

SIGNATURES.Pencil = function(shot)
	sound("Pierce_Ding")
	muzzle(shot, rgb(255, 220, 120))
	local pencil = weapon(shot, "PencilPop")
	if pencil then
		launch(shot, pencil, SPEED * 1.3, 0)
	end
end

SIGNATURES.Garden = function(shot)
	sound("Pop_Small", 1.2)
	sparkle(shot, STAR, 5, rgb(255, 140, 200), 8)
	spray(shot, 10, { rgb(90, 200, 70), rgb(255, 130, 190), rgb(255, 230, 90) }, 0.5, 0.5, false)
	local flower = weapon(shot, "BloomBoom")
	if flower then
		launch(shot, flower, SPEED * 0.8, GRAVITY, 4)
	end
end

SIGNATURES.Snow = function(shot)
	sound("Bubble_Pop", 0.7)
	sparkle(shot, SPECKS, 10, rgb(220, 240, 255), 9)
	launch(shot, IntroShots.Ball(shot.world, shot.tip, 1.5, rgb(245, 250, 255), false), SPEED, GRAVITY)
end

-- Bun, patty, lettuce, bun: each layer flies on the same arc, so the stack holds together.
local BURGER = {
	{ color = rgb(220, 150, 70), height = 0.5 },
	{ color = rgb(110, 60, 30), height = 0.4 },
	{ color = rgb(110, 200, 70), height = 0.15 },
	{ color = rgb(220, 150, 70), height = 0.5 },
}

SIGNATURES.Burger = function(shot)
	sound("Splat")
	muzzle(shot)
	local velocity = shot.direction * SPEED * 0.8
	local lift = 0
	for _, layer in BURGER do
		local from = shot.tip + Vector3.new(0, lift, 0)
		local piece = block(shot.world, from, Vector3.new(1.8, layer.height, 1.8), layer.color, false)
		IntroShots.Fly(piece, from, velocity, GRAVITY, LIFE)
		lift += layer.height
	end
end

SIGNATURES.Roadwork = function(shot)
	sound("Tank_Hit", 1.2)
	muzzle(shot)
	local cone = Instance.new("WedgePart")
	cone.Position = shot.tip
	settle(cone, Vector3.new(1, 1.6, 1), rgb(255, 120, 30), false, shot.world)
	launch(shot, cone, SPEED * 0.8, GRAVITY, 10)
end

SIGNATURES.Bumper = function(shot)
	sound("Boing")
	muzzle(shot)
	launch(shot, IntroShots.Ball(shot.world, shot.tip, 1.6, rgb(255, 70, 70), false), SPEED * 0.7, GRAVITY * 2.4, 0, true)
end

-- Plays `skinId`'s own shot from the barrel, cards turned toward `eye`; false when the skin has none and the plain
-- shell should fire.
function IntroShots.Fire(skinId: string, world: Instance, tip: Vector3, direction: Vector3, eye: Vector3): boolean
	local signature = SIGNATURES[skinId]
	if not signature then
		return false
	end
	signature({ world = world, tip = tip, direction = direction, eye = eye })
	return true
end

return IntroShots
