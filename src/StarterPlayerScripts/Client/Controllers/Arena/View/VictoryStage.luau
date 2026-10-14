--!strict
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local ResultsConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ResultsConfig")
local TransitionConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/TransitionConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../Fx/ArenaScale")
local ArenaContext = require("./ArenaContext")
local AvatarPortrait = require("./AvatarPortrait")
local GroundView = require("./GroundView")
local TankModel = require("./TankModel")
local TankPaint = require("./TankPaint")
local HudFx = require("../Hud/HudFx")

type TankView = ArenaContext.TankView
type Entry = {
	model: TankModel.Model,
	base: Vector3,
	angle: number,
	wrecked: boolean,
	cheers: boolean,
	phase: number,
	card: GuiObject?,
}
type Shots = { start: CFrame, wide: CFrame, planeZ: number }
type Stashed = { instance: Instance, parent: Instance }

local ASSETS = "Assets"
local STAGE_ASSET = "VictoryStage"
local CARD_TEMPLATE = "player_card"
local SCENERY = "ArenaScenery"
local ARENA_FX = "ArenaFx"
local BACKDROP = "Backdrop"
local GROUND = "Ground"
-- Scenery planted on the battlefield's own terrain, which would float over the flattened ground.
local TERRAIN_SCENERY = { "Decor", "Underground" }
-- Backdrop pieces this close to the playfield are props and cutouts standing on the terrain.
local PLAYFIELD_DEPTH = 30
local FLAT_MIN = 24
local FLAT_MAX = 150
local LEFT_SLOTS = { "Left1", "Left2" }
local RIGHT_SLOTS = { "Right1", "Right2", "Right3" }
-- A side with more tanks than authored slots carries on outward at its last two slots' spacing, and the wide shot
-- pulls back until the outermost tank, plus this much room, fits as the authored line-up does.
local EDGE_ROOM = 20
local LEFT_ANGLE = 40
local RIGHT_ANGLE = 140
local CARD_DROP = 0.03
local CARD_STAGGER = 0.12
-- Winners hop and wave their barrels while the scene plays.
local HOP_HEIGHT = 1.6
local HOP_PERIOD = 0.9
local WAVE_DEGREES = 18
local WAVE_SPEED = 3.2
-- After the pull-back the camera keeps creeping in, so the shot never sits dead still.
local CREEP_RATE = 1.2
local CREEP_MAX = 14
local ROCKET_LAUNCH_HEIGHT = 2
local ROCKET_SCATTER = 6
local ROCKET_TRAIL_FADE = 0.5
-- The bot has no avatar, so its name and level take the card's full width.
local NO_AVATAR_WIDTH = 0.9
-- The stage is framed for 16:9; other screens move the camera along its view so the same width of ground fits.
local FRAMED_ASPECT = 16 / 9

local VictoryStage = {}

local janitor = Janitor.new()
local playToken = 0
local stashed: { Stashed } = {}
local entries: { Entry } = {}
local spots: { Attachment } = {}
local rocket: BasePart? = nil
local confetti: Instance? = nil
local launchY = 0
local pushedAt: number? = nil

local function onMySide(tank: TankView): boolean
	local myId = ArenaContext.player.UserId
	local me = ArenaContext.tanks[myId]
	return tank.userId == myId or (me ~= nil and me.team > 0 and tank.team == me.team)
end

local function levelOf(userId: number): number?
	local player = Players:GetPlayerByUserId(userId)
	local data = player and player:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	if not xp or not xp:IsA("NumberValue") then
		return nil
	end
	return (PlayerLevel.FromXp(xp.Value))
end

-- The card's `Shade` gradient takes the side colours authored as its AllyTop/AllyBottom or EnemyTop/EnemyBottom.
local function paintSide(card: GuiObject, ally: boolean)
	local shade = card:FindFirstChild("Shade")
	local side = if ally then "Ally" else "Enemy"
	local top, bottom = card:GetAttribute(`{side}Top`), card:GetAttribute(`{side}Bottom`)
	if shade and shade:IsA("UIGradient") and typeof(top) == "Color3" and typeof(bottom) == "Color3" then
		shade.Color = ColorSequence.new(top, bottom)
	end
end

local function fillCard(card: GuiObject, tank: TankView)
	local name = card:FindFirstChild("player_name")
	if name and name:IsA("TextLabel") then
		name.Text = tank.name
	end
	local levelText = card:FindFirstChild("level_text")
	local level = levelOf(tank.userId) or tank.level
	if levelText and levelText:IsA("TextLabel") then
		levelText.Visible = level ~= nil
		levelText.Text = string.format(ResultsConfig.Stage.LevelText, level or 0)
	end
	local icon = card:FindFirstChild("player_icon")
	if not icon or not icon:IsA("ImageLabel") then
		return
	end
	if tank.userId > 0 or tank.look then
		AvatarPortrait.Fill(icon, tank.userId, tank.look)
		return
	end
	icon.Visible = false
	for _, label in { name, levelText } do
		if label and label:IsA("GuiObject") then
			label.Position = UDim2.fromScale(0.5, label.Position.Y.Scale)
			label.Size = UDim2.fromScale(NO_AVATAR_WIDTH, label.Size.Y.Scale)
		end
	end
end

local function placeCard(card: GuiObject, base: Vector3, overlay: GuiObject, camera: Camera)
	local size = overlay.AbsoluteSize
	if size.X <= 0 or size.Y <= 0 then
		return
	end
	local point = camera:WorldToScreenPoint(ArenaScale.Out(base))
	local x = (point.X - overlay.AbsolutePosition.X) / size.X
	local y = (point.Y - overlay.AbsolutePosition.Y) / size.Y + CARD_DROP
	card.Position = UDim2.fromScale(x, y)
end

local function framed(view: CFrame, depth: number, camera: Camera): CFrame
	local size = camera.ViewportSize
	local aspect = size.X / math.max(1, size.Y)
	return view * CFrame.new(0, 0, depth * (FRAMED_ASPECT / aspect - 1))
end

local function stash(instance: Instance?)
	local parent = instance and instance.Parent
	if not instance or not parent then
		return
	end
	table.insert(stashed, { instance = instance, parent = parent })
	instance.Parent = nil
end

-- The arena may already be torn down by the time the stage closes, and its owners destroy what they built even
-- while it is stashed (a destroyed instance's Parent is locked); anything that cannot go home goes away.
local function unstash()
	for _, item in stashed do
		local restored = item.parent:IsDescendantOf(game) and pcall(function()
			item.instance.Parent = item.parent
		end)
		if not restored then
			item.instance:Destroy()
		end
	end
	table.clear(stashed)
end

local function flatLevel(): number
	local total, count = 0, 0
	for _, height in ArenaContext.heights do
		total += height
		count += 1
	end
	return math.clamp(if count > 0 then total / count else FLAT_MIN, FLAT_MIN, FLAT_MAX)
end

-- The map's own ground is rebuilt flat, so the stage stands on the same grass and dirt the match was fought on.
local function flattenGround(arena: Folder, level: number)
	local flat = {}
	for index in ArenaContext.heights do
		flat[index] = level
	end
	ArenaContext.heights = flat
	GroundView.Reset()
	local old = arena:FindFirstChild(GROUND)
	if old then
		old:Destroy()
	end
	GroundView.Build(arena, ArenaContext.seed)
end

local function clearBattlefield(arena: Folder)
	for _, child in arena:GetChildren() do
		if child.Name ~= GROUND then
			stash(child)
		end
	end
	stash(Workspace:FindFirstChild(ARENA_FX))
	local scenery = Workspace:FindFirstChild(SCENERY)
	if not scenery then
		return
	end
	for _, name in TERRAIN_SCENERY do
		stash(scenery:FindFirstChild(name))
	end
	local backdrop = scenery:FindFirstChild(BACKDROP)
	for _, piece in if backdrop then backdrop:GetChildren() else {} do
		local depth = if piece:IsA("PVInstance")
			then ArenaScale.In(piece:GetPivot().Position).Z - ArenaContext.origin.Z
			else nil
		if depth and math.abs(depth) < PLAYFIELD_DEPTH then
			stash(piece)
		end
	end
end

local function explode(spot: Attachment)
	for _, emitter in spot:GetChildren() do
		if emitter:IsA("ParticleEmitter") then
			local count = emitter:GetAttribute("Burst")
			emitter:Emit(if type(count) == "number" then count else 1)
		end
	end
end

local function setEffects(root: Instance, on: boolean)
	for _, effect in root:GetDescendants() do
		if effect:IsA("ParticleEmitter") or effect:IsA("Trail") then
			effect.Enabled = on
		end
	end
end

-- A rocket climbs from the ground behind the tanks to a burst point, trailing sparks, and pops there.
local function launch(token: number)
	local spot = spots[math.random(#spots)]
	local template = rocket
	if not template then
		explode(spot)
		return
	end
	local target = ArenaScale.In(spot.WorldPosition)
	local from = Vector3.new(target.X + (math.random() * 2 - 1) * ROCKET_SCATTER, launchY, target.Z)
	local flare = template:Clone()
	flare.CFrame = CFrame.new(ArenaScale.Out(from))
	flare.Transparency = 0
	flare.Parent = template.Parent
	setEffects(flare, true)
	local info = TweenInfo.new(ResultsConfig.Stage.RocketSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local climb = TweenService:Create(flare, info, { CFrame = CFrame.new(ArenaScale.Out(target)) })
	climb.Completed:Once(function()
		if playToken == token then
			explode(spot)
		end
		flare.Transparency = 1
		setEffects(flare, false)
		task.delay(ROCKET_TRAIL_FADE, function()
			flare:Destroy()
		end)
	end)
	climb:Play()
end

local function cameraShot(shots: Shots): CFrame
	local started = pushedAt
	if not started then
		return shots.start
	end
	local push = ResultsConfig.Stage.PushSeconds
	local elapsed = os.clock() - started
	local alpha = math.clamp(elapsed / push, 0, 1)
	local eased = TweenService:GetValue(alpha, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut)
	local shot = shots.start:Lerp(shots.wide, eased)
	if elapsed > push then
		shot *= CFrame.new(0, 0, -math.min((elapsed - push) * CREEP_RATE, CREEP_MAX))
	end
	return shot
end

local function pose(entry: Entry, now: number)
	local base, angle = entry.base, entry.angle
	if entry.cheers and pushedAt then
		local beat = (now + entry.phase) * math.pi * 2 / HOP_PERIOD
		base += Vector3.new(0, math.max(0, math.sin(beat)) * HOP_HEIGHT, 0)
		angle += math.sin(now * WAVE_SPEED + entry.phase) * WAVE_DEGREES
	end
	TankModel.Pose(entry.model, base, base.Y, base.Y, angle, entry.wrecked)
end

local function sides(): ({ TankView }, { TankView })
	local myId = ArenaContext.player.UserId
	local left, right = {}, {}
	for _, tank in ArenaContext.tankOrder do
		table.insert(if onMySide(tank) then left else right, tank)
	end
	table.sort(left, function(a, b)
		return a.userId == myId and b.userId ~= myId
	end)
	return left, right
end

local function slotSpots(stage: Model, slots: { string }): { Vector3 }
	local found = {}
	for _, name in slots do
		local slot = stage:FindFirstChild(name)
		if slot and slot:IsA("BasePart") then
			table.insert(found, ArenaScale.In(slot.Position))
		end
	end
	return found
end

local function spotAt(authored: { Vector3 }, index: number): Vector3?
	local count = #authored
	if index <= count then
		return authored[index]
	end
	if count < 2 then
		return nil
	end
	local last = authored[count]
	return last + (last - authored[count - 1]) * (index - count)
end

local function placeSide(stage: Model, tanks: { TankView }, slots: { string }, ally: boolean, overlay: GuiObject)
	local angle = if ally then LEFT_ANGLE else RIGHT_ANGLE
	local template = overlay:FindFirstChild(CARD_TEMPLATE)
	local authored = slotSpots(stage, slots)
	for index, tank in tanks do
		local base = spotAt(authored, index)
		if not base then
			break
		end
		local model = TankModel.Build(TankPaint.SkinIdOf(tank.userId), stage, `Tank_{tank.userId}`)
		TankModel.InArena(model)
		local entry: Entry = {
			model = model,
			base = base,
			angle = angle,
			wrecked = not tank.alive,
			cheers = ally and tank.alive,
			phase = math.random(),
		}
		if template and template:IsA("GuiObject") then
			local card = janitor:Add(template:Clone(), "Destroy") :: GuiObject
			card.Name = `card_{tank.userId}`
			card.Visible = false
			fillCard(card, tank)
			paintSide(card, ally)
			card.Parent = overlay
			entry.card = card
		end
		table.insert(entries, entry)
	end
end

-- How much further back the wide shot stands so every tank fits: 1 when the line-up is within the authored slots.
local function crowdZoom(stage: Model, centreX: number): number
	local function reach(points: { Vector3 }): number
		local most = 0
		for _, point in points do
			most = math.max(most, math.abs(point.X - centreX))
		end
		return most + EDGE_ROOM
	end
	local authored = slotSpots(stage, LEFT_SLOTS)
	for _, spot in slotSpots(stage, RIGHT_SLOTS) do
		table.insert(authored, spot)
	end
	local placed = {}
	for _, entry in entries do
		table.insert(placed, entry.base)
	end
	return math.max(1, reach(placed) / reach(authored))
end

-- Pulls the wide shot back by `zoom` and shrinks the name cards with the tanks so neighbours' cards do not overlap.
local function widen(shots: Shots, zoom: number)
	if zoom <= 1 then
		return
	end
	local depth = shots.wide.Position.Z - shots.planeZ
	shots.wide *= CFrame.new(0, 0, depth * (zoom - 1))
	for _, entry in entries do
		local card = entry.card
		if card then
			local size = card.Size
			card.Size = UDim2.new(size.X.Scale / zoom, size.X.Offset / zoom, size.Y.Scale / zoom, size.Y.Offset / zoom)
		end
	end
end

local function stageTemplate(): Model?
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local template = assets and assets:FindFirstChild(STAGE_ASSET)
	local framedShots = template and template:FindFirstChild("CameraView") and template:FindFirstChild("CameraStart")
	if template and template:IsA("Model") and framedShots then
		return template
	end
	return nil
end

function VictoryStage.CanShow(): boolean
	return stageTemplate() ~= nil
		and ArenaContext.inArena
		and ArenaContext.folder ~= nil
		and #ArenaContext.tankOrder > 0
end

-- Turns the arena into the victory scene: the battlefield is cleared, the ground rebuilt flat at its average
-- height, the stage's tanks lined up on it under the map's own sky, and the camera pointed at them. Cards are
-- cloned into `overlay` hidden until Reveal. Run it behind a cover: the ground mesh takes a moment to appear.
function VictoryStage.Build(overlay: GuiObject): boolean
	VictoryStage.Hide()
	local arena, template = ArenaContext.folder, stageTemplate()
	if not VictoryStage.CanShow() or not arena or not template then
		return false
	end
	local level = flatLevel()
	flattenGround(arena, level)
	clearBattlefield(arena)

	local stage = janitor:Add(template:Clone(), "Destroy") :: Model
	ArenaScale.Fit(stage)
	local place = ArenaContext.WorldPosition(Terrain.Width(ArenaContext.heights) / 2, level)
	stage:PivotTo(CFrame.new(ArenaScale.Out(place)))
	stage.Parent = arena

	local left, right = sides()
	placeSide(stage, left, LEFT_SLOTS, true, overlay)
	placeSide(stage, right, RIGHT_SLOTS, false, overlay)

	local fireworks = stage:FindFirstChild("Fireworks")
	for _, child in if fireworks then fireworks:GetChildren() else {} do
		if child:IsA("Attachment") then
			table.insert(spots, child)
		end
	end

	local flare = stage:FindFirstChild("Rocket")
	rocket = if flare and flare:IsA("BasePart") then flare else nil
	confetti = stage:FindFirstChild("Confetti")
	launchY = place.Y + ROCKET_LAUNCH_HEIGHT

	local shots: Shots = {
		start = ArenaScale.InFrame((stage :: any).CameraStart.CFrame),
		wide = ArenaScale.InFrame((stage :: any).CameraView.CFrame),
		planeZ = place.Z,
	}
	widen(shots, crowdZoom(stage, shots.wide.Position.X))
	ArenaContext.stageCamera = shots.start
	janitor:Add(function()
		ArenaContext.stageCamera = nil
		table.clear(entries)
		table.clear(spots)
		rocket, confetti, pushedAt = nil, nil, nil
	end)
	janitor:Add(RunService.RenderStepped:Connect(function()
		local camera = Workspace.CurrentCamera
		if camera then
			local shot = cameraShot(shots)
			ArenaContext.stageCamera = framed(shot, shot.Position.Z - shots.planeZ, camera)
		end
		local now = os.clock()
		for _, entry in entries do
			pose(entry, now)
			if camera and entry.card then
				placeCard(entry.card, entry.base, overlay, camera)
			end
		end
	end))
	return true
end

-- Calls `ready` once the rebuilt ground and the card avatars have loaded, or after MaxLoadSeconds at worst.
function VictoryStage.WhenReady(ready: () -> ())
	local token = playToken
	local avatars: { Instance } = {}
	for _, entry in entries do
		if entry.card then
			table.insert(avatars, entry.card)
		end
	end
	local loaded = #avatars == 0
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(avatars)
		end)
		loaded = true
	end)
	task.spawn(function()
		local deadline = os.clock() + TransitionConfig.MaxLoadSeconds
		while os.clock() < deadline and not (loaded and GroundView.IsDrawn()) do
			RunService.RenderStepped:Wait()
		end
		if playToken == token then
			ready()
		end
	end)
end

-- The camera pulls back from the winner to the whole line-up, the winners start cheering, confetti falls, the
-- cards pop in as the shot settles, and rockets keep going up until Hide.
function VictoryStage.Reveal()
	local config = ResultsConfig.Stage
	pushedAt = os.clock()
	for index, entry in entries do
		local card = entry.card
		if card then
			card.Visible = true
			HudFx.Pop(card, 0, config.PushSeconds * config.CardsAt + (index - 1) * CARD_STAGGER)
		end
	end
	if confetti then
		setEffects(confetti, true)
	end
	if #spots == 0 then
		return
	end
	local token = playToken
	task.spawn(function()
		for _ = 1, config.OpeningVolley do
			launch(token)
			task.wait(config.VolleyStagger)
		end
		while playToken == token do
			task.wait(config.FireworkGap * (1 + (math.random() * 2 - 1) * config.FireworkJitter))
			if playToken == token then
				launch(token)
			end
		end
	end)
end

-- The results card shows over the scene, so only the name cards go.
function VictoryStage.DropCards()
	for _, entry in entries do
		if entry.card then
			entry.card:Destroy()
			entry.card = nil
		end
	end
end

-- Runs as the round returns to the lobby. What was cleared off the battlefield goes back, but the ground stays
-- flat: the arena is torn down straight after.
function VictoryStage.Hide()
	playToken += 1
	janitor:Cleanup()
	unstash()
end

return VictoryStage
