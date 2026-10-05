--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local ArenaContext = require(script.Parent:WaitForChild("ArenaContext"))
local TankModel = require(script.Parent.Parent:WaitForChild("TankModel"))
local TankPaint = require(script.Parent.Parent:WaitForChild("TankPaint"))

type TankView = ArenaContext.TankView

local TAG_WIDTH = 120
local TAG_HEIGHT = 58
local TAG_COMPACT_HEIGHT = 36
local TAG_CLEARANCE = 4.2
local TAG_MIN_SCALE = 0.6
local TAG_MAX_SCALE = 1.1
local TAG_COMPACT_ZOOM = 1.7
local TAG_REFERENCE_HEIGHT = 720
local TAG_SCREEN_MIN = 0.75
local TANK_GLIDE = 12
local MARKER_BOB = 0.6
local EDGE_ARROW_INSET = 16
local RECOIL_STUDS = 1.2
local RECOIL_SECONDS = 0.25
local MY_NAME_COLOR = Color3.fromRGB(255, 226, 120)
local SKIN_CHECK_SECONDS = 1
local DRIVE_SOUND_STUDS = 0.05
-- Move updates arrive in bursts; without a hold the engine loop stutters between them.
local DRIVE_SOUND_HOLD = 0.3

local TankViews = {}

local tagLayout = { width = 0, viewport = Vector2.zero }
local skins = { shown = {} :: { [number]: string }, checkedAt = 0 }
local engine = { sound = nil :: Sound?, lastDriving = 0 }

local function isMe(tank: TankView): boolean
	return tank.userId == ArenaContext.player.UserId
end

local function applyRecoil(tank: TankView, model: TankModel.Model)
	local recoilAt = tank.recoilAt
	if not recoilAt or not tank.alive then
		return
	end
	local t = (os.clock() - recoilAt) / RECOIL_SECONDS
	if t < 1 then
		model.barrel.CFrame *= CFrame.new(-RECOIL_STUDS * (1 - t) ^ 2, 0, 0)
	else
		tank.recoilAt = nil
	end
end

-- TankModel.Pose animates idle bob, blinks and the flag every call, so tanks are posed every frame; only the
-- tag writes are skipped when nothing changed.
local function placeTank(tank: TankView)
	local model = tank.model
	if not model then
		return
	end
	local heights = ArenaContext.heights
	local x, halfWidth = tank.displayX, TankConfig.BodySize.X / 2
	TankModel.Pose(
		model,
		ArenaContext.WorldPosition(x, tank.displayY),
		Terrain.HeightAt(heights, x - halfWidth),
		Terrain.HeightAt(heights, x + halfWidth),
		tank.angle,
		not tank.alive
	)
	applyRecoil(tank, model)
	local billboard = tank.billboard
	if billboard and tank.shownAlive ~= tank.alive then
		tank.shownAlive = tank.alive
		billboard.Enabled = tank.alive
	end
	local bar = tank.bar
	local health = math.clamp(tank.health / math.max(1, tank.maxHealth), 0, 1)
	if bar and tank.shownHealth ~= health then
		tank.shownHealth = health
		bar.Size = UDim2.fromScale(health, 1)
	end
end

local function layoutTag(tank: TankView, scale: number, compact: boolean, studsPerPixel: number)
	local billboard, root, uiScale, label, back = tank.billboard, tank.tagRoot, tank.tagScale, tank.label, tank.back
	if not billboard or not root or not uiScale or not label or not back then
		return
	end
	local mine = isMe(tank)
	local showName = not compact or mine
	local height = if showName then TAG_HEIGHT else TAG_COMPACT_HEIGHT
	local inset = if compact then 30 else 10
	label.Visible = showName
	label.Text = if not mine then tank.name elseif compact then "You" else `{tank.name} (You)`
	back.Position = UDim2.fromOffset(inset, height - 14)
	back.Size = UDim2.new(1, -inset * 2, 0, 8)
	root.Size = UDim2.fromOffset(TAG_WIDTH, height)
	uiScale.Scale = scale
	billboard.Size = UDim2.fromOffset(TAG_WIDTH * scale, height * scale)
	billboard.StudsOffset = Vector3.new(0, TAG_CLEARANCE + height * scale / 2 * studsPerPixel, 0)
end

local function buildTag(tank: TankView, hull: Part)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "NameTag"
	billboard.Size = UDim2.fromOffset(TAG_WIDTH, TAG_HEIGHT)
	billboard.StudsOffset = Vector3.new(0, 5.5, 0)
	billboard.AlwaysOnTop = true
	billboard.Adornee = hull
	billboard.Parent = hull

	local root = Instance.new("Frame")
	root.Name = "Tag"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromOffset(TAG_WIDTH, TAG_HEIGHT)
	root.Parent = billboard
	local uiScale = Instance.new("UIScale")
	uiScale.Parent = root

	local marker = Instance.new("TextLabel")
	marker.Name = "TurnMarker"
	marker.BackgroundTransparency = 1
	marker.Size = UDim2.new(1, 0, 0, 22)
	marker.Font = Enum.Font.GothamBlack
	marker.TextSize = 22
	marker.TextColor3 = tank.color
	marker.TextStrokeTransparency = 0.3
	marker.Text = "▼"
	marker.Visible = false
	marker.Parent = root

	local label = Instance.new("TextLabel")
	label.Name = "PlayerName"
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromOffset(0, 22)
	label.Size = UDim2.new(1, 0, 0, 18)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextColor3 = if isMe(tank) then MY_NAME_COLOR else Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.5
	label.Text = if isMe(tank) then `{tank.name} (You)` else tank.name
	label.Parent = root

	local back = Instance.new("Frame")
	back.Name = "HealthBack"
	back.BackgroundColor3 = Color3.fromRGB(30, 30, 34)
	back.BorderSizePixel = 0
	back.Position = UDim2.fromOffset(10, TAG_HEIGHT - 14)
	back.Size = UDim2.new(1, -20, 0, 8)
	back.Parent = root

	local bar = Instance.new("Frame")
	bar.Name = "HealthBar"
	bar.BackgroundColor3 = Color3.fromRGB(96, 214, 120)
	bar.BorderSizePixel = 0
	bar.Size = UDim2.fromScale(1, 1)
	bar.Parent = back

	tank.billboard, tank.marker, tank.bar = billboard, marker, bar
	tank.tagRoot, tank.tagScale, tank.label, tank.back = root, uiScale, label, back
end

local function buildArrow(tank: TankView, screen: ScreenGui)
	local arrow = Instance.new("TextLabel")
	arrow.Name = `Arrow_{tank.userId}`
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
	arrow.BackgroundTransparency = 0.35
	arrow.Size = UDim2.fromOffset(130, 30)
	arrow.Font = Enum.Font.GothamBold
	arrow.TextSize = 15
	arrow.TextColor3 = tank.color
	arrow.TextStrokeTransparency = 0.6
	arrow.Visible = false
	arrow.Parent = screen
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = arrow
	tank.arrow = arrow
end

local function readRow(row: any, index: number): TankView?
	if type(row) ~= "table" or type(row.userId) ~= "number" then
		return nil
	end
	local team = if type(row.team) == "number" then row.team else 0
	return {
		userId = row.userId,
		name = tostring(row.name or "Tank"),
		x = row.x,
		y = row.y,
		angle = row.angle,
		power = row.power,
		health = row.health,
		maxHealth = row.maxHealth,
		armor = if type(row.armor) == "number" then row.armor else 0,
		maxArmor = if type(row.maxArmor) == "number" then row.maxArmor else 0,
		fuel = row.fuel,
		maxFuel = row.maxFuel,
		alive = row.alive == true,
		ammo = if type(row.ammo) == "table" then row.ammo else {},
		color = UiTheme.TeamColor(team, index),
		team = team,
		displayX = row.x,
		displayY = row.y,
	}
end

local function setEngine(driving: boolean)
	local now = os.clock()
	if driving then
		engine.lastDriving = now
		if not engine.sound then
			engine.sound = Sfx.PlayLoop("Tank_Moving")
		end
	elseif engine.sound and now - engine.lastDriving >= DRIVE_SOUND_HOLD then
		engine.sound:Destroy()
		engine.sound = nil
	end
end

local function updateTags()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local viewWidth, viewport = ArenaContext.viewWidth, camera.ViewportSize
	if math.abs(viewWidth - tagLayout.width) < 0.25 and viewport == tagLayout.viewport then
		return
	end
	tagLayout.width, tagLayout.viewport = viewWidth, viewport
	local baseWidth = ArenaContext.BaseViewWidth
	local zoom = math.sqrt(baseWidth / viewWidth)
	local screen = math.clamp(viewport.Y / TAG_REFERENCE_HEIGHT, TAG_SCREEN_MIN, 1)
	local scale = math.clamp(zoom * screen, TAG_MIN_SCALE, TAG_MAX_SCALE)
	local compact = viewWidth > baseWidth * TAG_COMPACT_ZOOM
	local studsPerPixel = viewWidth / math.max(1, viewport.X)
	for _, tank in ArenaContext.tankOrder do
		layoutTag(tank, scale, compact, studsPerPixel)
	end
end

local function updateArrow(tank: TankView, arrow: TextLabel, camera: Camera, viewport: Vector2)
	local top = ArenaContext.WorldPosition(tank.displayX, tank.displayY + TankConfig.BodySize.Y)
	local point = camera:WorldToViewportPoint(top)
	local offLeft, offRight = point.X < 0, point.X > viewport.X
	local visible = tank.alive and (offLeft or offRight)
	if tank.arrowShown ~= visible then
		tank.arrowShown = visible
		arrow.Visible = visible
	end
	if not visible then
		return
	end
	local halfWidth = arrow.AbsoluteSize.X / 2 + EDGE_ARROW_INSET
	local x = if offLeft then halfWidth else viewport.X - halfWidth
	local y = math.clamp(point.Y, viewport.Y * 0.2, viewport.Y * 0.7)
	local position = UDim2.fromOffset(x, y)
	if tank.arrowPosition ~= position then
		tank.arrowPosition = position
		arrow.Position = position
	end
	if tank.arrowLeft ~= offLeft then
		tank.arrowLeft = offLeft
		arrow.Text = if offLeft then `◀ {tank.name}` else `{tank.name} ▶`
	end
end

local function updateArrows()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local viewport = camera.ViewportSize
	for _, tank in ArenaContext.tankOrder do
		local arrow = tank.arrow
		if arrow then
			updateArrow(tank, arrow, camera, viewport)
		end
	end
end

-- A skin attribute can land after the tank was built (slow data load); a player who left keeps the last look.
local function refreshSkins()
	local now = os.clock()
	if now - skins.checkedAt < SKIN_CHECK_SECONDS then
		return
	end
	skins.checkedAt = now
	for _, tank in ArenaContext.tankOrder do
		local model = tank.model
		if not model or not Players:GetPlayerByUserId(tank.userId) then
			continue
		end
		local skinId = TankPaint.SkinIdOf(tank.userId)
		if skins.shown[tank.userId] ~= skinId then
			skins.shown[tank.userId] = skinId
			TankModel.ApplyScheme(model, TankPaint.SchemeOf(skinId))
		end
	end
end

function TankViews.Spawn(rows: { any }, container: Instance, screen: ScreenGui)
	local folder = ArenaContext.MakeFolder("Tanks", container)
	for index, row in rows do
		local tank = readRow(row, index)
		if not tank then
			continue
		end
		ArenaContext.tanks[tank.userId] = tank
		table.insert(ArenaContext.tankOrder, tank)
		local skinId = TankPaint.SkinIdOf(tank.userId)
		skins.shown[tank.userId] = skinId
		local model = TankModel.Build(tank.color, folder, `Tank_{tank.userId}`, TankPaint.SchemeOf(skinId))
		tank.model = model
		buildTag(tank, model.hull)
		placeTank(tank)
	end
	for _, tank in ArenaContext.tankOrder do
		if not isMe(tank) then
			buildArrow(tank, screen)
		end
	end
end

function TankViews.Merge(data: any)
	if type(data) ~= "table" or type(data.userId) ~= "number" then
		return
	end
	local tank = ArenaContext.tanks[data.userId]
	if not tank then
		return
	end
	local fromOther = data.userId ~= ArenaContext.player.UserId
	for _, key in { "x", "y", "health", "maxHealth", "armor", "maxArmor", "fuel", "maxFuel" } do
		if type(data[key]) == "number" then
			(tank :: any)[key] = data[key]
		end
	end
	if type(data.alive) == "boolean" then
		tank.alive = data.alive
	end
	if type(data.ammo) == "table" then
		tank.ammo = data.ammo
	end
	if type(data.angle) == "number" and fromOther then
		tank.angle = data.angle
	end
	if type(data.power) == "number" and fromOther then
		tank.power = data.power
	end
end

function TankViews.Animate(dt: number)
	local glide = 1 - math.exp(-TANK_GLIDE * dt)
	local bob = math.abs(math.sin(os.clock() * 5)) * MARKER_BOB
	local current = ArenaContext.turn
	local activeId = if current and not ArenaContext.shotActive then current.userId else nil
	local driving = false
	for _, tank in ArenaContext.tankOrder do
		driving = driving or (tank.alive and math.abs(tank.x - tank.displayX) > DRIVE_SOUND_STUDS)
		tank.displayX += (tank.x - tank.displayX) * glide
		tank.displayY += (tank.y - tank.displayY) * glide
		placeTank(tank)
		local marker = tank.marker
		if not marker then
			continue
		end
		local active = tank.userId == activeId
		if tank.markerShown ~= active then
			tank.markerShown = active
			marker.Visible = active
		end
		if active then
			marker.Position = UDim2.fromOffset(0, -bob * 10)
		end
	end
	setEngine(driving)
	refreshSkins()
end

function TankViews.UpdateOverlays()
	updateTags()
	updateArrows()
end

function TankViews.Reset()
	engine.lastDriving = 0
	setEngine(false)
	tagLayout.width = 0
	table.clear(skins.shown)
end

return TankViews
