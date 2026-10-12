--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxMover = require(script.Parent:WaitForChild("FxMover"))
local FxQuality = require(script.Parent:WaitForChild("FxQuality"))
local SceneryContext = require(script.Parent:WaitForChild("SceneryContext"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))
local SceneryView = require(script.Parent:WaitForChild("SceneryView"))

local SCENERY = SceneryConfig.Scenery
local BIRDS = SCENERY.Birds
local BALLOONS = SCENERY.Balloons
local TAU = math.pi * 2
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local BASKET_COLOR = Color3.fromRGB(128, 88, 52)
local BURNER_COLOR = Color3.fromRGB(255, 170, 60)
local ROPE_SIZE = Vector3.new(0.12, 2.6, 0.12)
local ROPE_OFFSET = Vector3.new(0.8, -5.5, 0)
local LEFT = Vector3.new(-1, 1, 1)
local BALLOON_REACH = 6

type Bird = {
	left: Part,
	right: Part,
	x: number,
	y: number,
	z: number,
	speed: number,
	phase: number,
	span: number,
	drawnX: number,
}
type Rigged = { part: Part, offset: Vector3 }
type Balloon = { rig: { Rigged }, burner: Part, x: number, y: number, z: number, phase: number, drawnX: number }

local SceneryCritters = {}

local birds: { Bird } = {}
local balloons: { Balloon } = {}
local origin = Vector3.zero
local wrapLow = 0
local wrapHigh = 0

local function buildBird(context: SceneryContext.Context, folder: Folder, color: Color3)
	local rng = context.rng
	local span = BIRDS.WingLength * rng:NextNumber(0.8, 1.3)
	local wing = Vector3.new(span, span * 0.16, 0.3)
	local model = SceneryParts.Model("Bird", folder)
	local hidden = CFrame.new(origin)
	table.insert(birds, {
		left = SceneryParts.Part("LeftWing", wing, color, hidden, model),
		right = SceneryParts.Part("RightWing", wing, color, hidden, model),
		x = rng:NextNumber(wrapLow, wrapHigh),
		y = rng:NextNumber(BIRDS.HeightMin, BIRDS.HeightMax),
		z = -rng:NextNumber(BIRDS.DepthMin, BIRDS.DepthMax),
		speed = rng:NextNumber(BIRDS.SpeedMin, BIRDS.SpeedMax) * (if rng:NextNumber() < 0.5 then -1 else 1),
		phase = rng:NextNumber(0, TAU),
		span = span,
		drawnX = math.huge,
	})
end

local function buildBalloon(context: SceneryContext.Context, folder: Folder)
	local rng = context.rng
	local colors = BALLOONS.Colors
	local color = colors[rng:NextInteger(1, #colors)]
	local stripe = colors[rng:NextInteger(1, #colors)]:Lerp(WHITE, 0.55)
	local model = SceneryParts.Model("Balloon", folder)
	local hidden = CFrame.new(origin)
	local burner = SceneryParts.Blob("Burner", Vector3.new(0.6, 1.1, 0.6), BURNER_COLOR, hidden, model, {
		material = Enum.Material.Neon,
	})
	local envelope = SceneryParts.Blob("Envelope", Vector3.new(8, 9.5, 8), color, hidden, model)
	local band = SceneryParts.Blob("Stripe", Vector3.new(8.3, 2.4, 8.3), stripe, hidden, model)
	local basket = SceneryParts.Part("Basket", Vector3.one * 1.9, BASKET_COLOR, hidden, model)
	local rig: { Rigged } = {
		{ part = envelope, offset = Vector3.zero },
		{ part = band, offset = Vector3.yAxis * 0.6 },
		{ part = basket, offset = Vector3.new(0, -7.4, 0) },
		{ part = SceneryParts.Part("Rope", ROPE_SIZE, BASKET_COLOR, hidden, model), offset = ROPE_OFFSET * LEFT },
		{ part = SceneryParts.Part("Rope", ROPE_SIZE, BASKET_COLOR, hidden, model), offset = ROPE_OFFSET },
		{ part = burner, offset = Vector3.new(0, -5.2, 0) },
	}
	table.insert(balloons, {
		rig = rig,
		burner = burner,
		x = rng:NextNumber(0, context.width),
		y = rng:NextNumber(BALLOONS.HeightMin, BALLOONS.HeightMax),
		z = -BALLOONS.Depth,
		phase = rng:NextNumber(0, TAU),
		drawnX = math.huge,
	})
end

local function placeBird(bird: Bird, clock: number)
	local flap = 0.35 + 0.4 * math.sin(clock * BIRDS.FlapSpeed + bird.phase)
	local center = CFrame.new(origin + Vector3.new(bird.x, bird.y + math.sin(clock + bird.phase) * 1.5, bird.z))
	FxMover.Queue(bird.left, center * CFrame.Angles(0, 0, -flap) * CFrame.new(-bird.span / 2, 0, 0))
	FxMover.Queue(bird.right, center * CFrame.Angles(0, 0, flap) * CFrame.new(bird.span / 2, 0, 0))
	bird.drawnX = bird.x
end

local function placeBalloon(balloon: Balloon, clock: number)
	local center = origin + Vector3.new(balloon.x, balloon.y + math.sin(clock * 0.5 + balloon.phase) * 3, balloon.z)
	for _, piece in balloon.rig do
		FxMover.Queue(piece.part, CFrame.new(center + piece.offset))
	end
	balloon.burner.Transparency = 0.2 + 0.5 * math.abs(math.sin(clock * 11 + balloon.phase))
	balloon.drawnX = balloon.x
end

local function inView(x: number, drawnX: number, z: number, reach: number): boolean
	return SceneryView.Sees(x, z, reach) or SceneryView.Sees(drawnX, z, reach)
end

function SceneryCritters.Build(context: SceneryContext.Context)
	origin = context.origin
	wrapLow, wrapHigh = -SCENERY.Overhang, context.width + SCENERY.Overhang
	local folder = SceneryParts.Folder("Critters", context.root)
	local theme = context.theme
	local birdColor = theme.ridges[#theme.ridges]:Lerp(BLACK, 0.55)
	for _ = 1, FxQuality.Count(context.quality, BIRDS.Count) do
		buildBird(context, folder, birdColor)
	end
	for _ = 1, BALLOONS.Count do
		buildBalloon(context, folder)
	end
	for _, bird in birds do
		placeBird(bird, 0)
	end
	for _, balloon in balloons do
		placeBalloon(balloon, 0)
	end
end

function SceneryCritters.Step(clock: number, dt: number, drift: number)
	for _, bird in birds do
		bird.x = SceneryContext.Wrap(bird.x + bird.speed * dt, wrapLow, wrapHigh)
		if inView(bird.x, bird.drawnX, bird.z, bird.span) then
			placeBird(bird, clock)
		end
	end
	for _, balloon in balloons do
		balloon.x = SceneryContext.Wrap(balloon.x + BALLOONS.Drift * drift * dt, wrapLow, wrapHigh)
		if inView(balloon.x, balloon.drawnX, balloon.z, BALLOON_REACH) then
			placeBalloon(balloon, clock)
		end
	end
end

function SceneryCritters.Clear()
	table.clear(birds)
	table.clear(balloons)
end

return SceneryCritters
