--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local TankViewConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankViewConfig")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local ArenaContext = require("./ArenaContext")
local TankModel = require("./TankModel")
local TankMotion = require("./TankMotion")
local TankPaint = require("./TankPaint")
local ArenaScale = require("../Fx/ArenaScale")
local FxArena = require("../Fx/FxArena")
local FxKitArt = require("../Fx/FxKitArt")
local FxLabels = require("../Fx/FxLabels")
local HudStyle = require("../Hud/HudStyle")

type TankView = ArenaContext.TankView
type TagBar = ArenaContext.TagBar

local TAG_ASSETS = "Assets"
local TAG_TEMPLATE = "TankTag"
-- Authored emitters: Smoke runs below HEALTH_WARN, the rest (fire, embers) join it below HEALTH_LOW.
local DAMAGE_TEMPLATE = "TankDamage"
local DAMAGE_SMOKE = "Smoke"
local TAG_CLEARANCE = 4.2 * TankConfig.Scale
-- A tank leans to the rock under its track ends, looked for this far above its tracks so a slope up still counts.
local TILT_REACH = 4
local MAX_SCALE = 3
-- Written on the hull so the quip bubble can stack above the tag without knowing how the tag is laid out.
local TAG_TOP_ATTRIBUTE = "TagTopStuds"
local STUDS_PER_PIXEL_ATTRIBUTE = "StudsPerPixel"
-- The tag's size against its authored one, before zoom and screen size bend it. Kept small so bars never crowd the
-- field; the floor keeps a name readable when zoomed right out.
local TAG_SIZE = 1
local TAG_MIN_SCALE = 0.55
local TAG_MAX_SCALE = 1.1
local TAG_COMPACT_ZOOM = 1.7
local TANK_GLIDE = 12
local MOTION = TankViewConfig.Motion
local MARKER_BOB = 1
local YOUR_TURN_TAG = "YOU - YOUR TURN"
local YOU_LOCKED_TAG = "YOU - LOCKED IN"
local LOCKED_SUFFIX = " - LOCKED IN"
-- An off-screen tank's name sits on the screen edge it is past (`Assets/EdgeArrow`), this share of the screen in.
local EDGE_ARROW_TEMPLATE = "EdgeArrow"
local EDGE_ARROW_INSET = 0.012
local EDGE_ARROW_TOP = 0.2
local EDGE_ARROW_BOTTOM = 0.7
local RECOIL_STUDS = 1.2
local RECOIL_SECONDS = 0.25
local ME_COLOR = HudStyle.Palette.Me
local ALLY_COLOR = HudStyle.Palette.Ally
local ENEMY_COLOR = HudStyle.Palette.Enemy
local HEALTH_WARN = 0.5
local HEALTH_LOW = 0.25
-- Orange, not yellow: yellow is your own side colour.
local HEALTH_WARN_COLOR = Color3.fromRGB(255, 145, 40)
local HEALTH_LOW_COLOR = Color3.fromRGB(235, 80, 60)
local CHIP_DELAY = 0.35
local CHIP_SECONDS = 0.45
local SKIN_CHECK_SECONDS = 1
local DRIVE_SOUND_STUDS = 0.05
-- Move updates arrive in bursts; without a hold the engine loop stutters between them.
local DRIVE_SOUND_HOLD = 0.3
-- A tank whose player left fades out under a puff and a "LEFT" word instead of exploding.
local LEFT_FADE_SECONDS = 0.6
local LEFT_WORD = "LEFT"
local LEFT_COLOR = Color3.fromRGB(200, 200, 210)
local LEFT_PUFFS = 5
local LEFT_SMOKE = Color3.fromRGB(170, 170, 180)

local TankViews = {}

local log = Log.new("TankViews")
local tagLayout = { width = 0, viewport = Vector2.zero }
local skins = { shown = {} :: { [number]: string }, checkedAt = 0 }
local engine = { sound = nil :: Sound?, lastDriving = 0 }

local function isMe(tank: TankView): boolean
	return tank.userId == ArenaContext.MyId()
end

local function recoilOf(tank: TankView): number
	local recoilAt = tank.recoilAt
	if not recoilAt or not tank.alive then
		return 0
	end
	local t = (os.clock() - recoilAt) / RECOIL_SECONDS
	if t >= 1 then
		tank.recoilAt = nil
		return 0
	end
	return RECOIL_STUDS * (1 - t) ^ 2
end

local function healthColor(bar: TagBar, fraction: number): Color3
	return if fraction <= HEALTH_LOW then HEALTH_LOW_COLOR elseif fraction <= HEALTH_WARN then HEALTH_WARN_COLOR else bar.color
end

-- After a hit the red chip keeps the old width for a beat, so the chunk that was lost shows, then shrinks to the
-- fill. Anything else moves the chip with the fill.
local function paintBar(bar: TagBar?, value: number, maxValue: number, recolor: boolean)
	if not bar then
		return
	end
	local fraction = if maxValue > 0 then math.clamp(value / maxValue, 0, 1) else 0
	local previous = bar.shown
	if previous == fraction then
		return
	end
	bar.shown = fraction
	bar.fill.Size = UDim2.fromScale(fraction, 1)
	bar.text.Text = `{math.max(0, math.ceil(value))}/{math.ceil(maxValue)}`
	if recolor then
		bar.fill.BackgroundColor3 = healthColor(bar, fraction)
	end
	bar.token += 1
	local token = bar.token
	if previous and fraction < previous then
		task.delay(CHIP_DELAY, function()
			if bar.token == token then
				UiTheme.Tween(bar.chip, CHIP_SECONDS, { Size = UDim2.fromScale(fraction, 1) })
			end
		end)
	else
		bar.chip.Size = UDim2.fromScale(fraction, 1)
	end
end

local function paintTagBars(tank: TankView)
	paintBar(tank.healthBar, tank.health, tank.maxHealth, true)
	local armor = tank.armorBar
	if armor then
		armor.holder.Visible = tank.maxArmor > 0 and not tank.aimingTag
		paintBar(armor, tank.armor, tank.maxArmor, false)
	end
end

local function damageStage(tank: TankView): number
	if not tank.alive or type(tank.health) ~= "number" or type(tank.maxHealth) ~= "number" or tank.maxHealth <= 0 then
		return 0
	end
	local fraction = tank.health / tank.maxHealth
	return if fraction <= HEALTH_LOW then 2 elseif fraction <= HEALTH_WARN then 1 else 0
end

local function paintDamage(tank: TankView)
	local fx = tank.damageFx
	local stage = damageStage(tank)
	if not fx or tank.damageStage == stage then
		return
	end
	tank.damageStage = stage
	for _, emitter in fx:GetChildren() do
		if emitter:IsA("ParticleEmitter") then
			emitter.Enabled = if emitter.Name == DAMAGE_SMOKE then stage >= 1 else stage >= 2
		end
	end
end

-- `quiet` hides it at once with no puff, for a tank that had already left when this client joined.
local function vanish(tank: TankView, model: TankModel.Model, quiet: boolean?)
	tank.shownLeft = true
	if tank.billboard then
		tank.billboard.Enabled = false
	end
	if tank.arrow then
		tank.arrow.Visible = false
	end
	if tank.damageFx then
		tank.damageFx:Destroy()
		tank.damageFx = nil
	end
	TankModel.Vanish(model, if quiet then 0 else LEFT_FADE_SECONDS)
	if quiet then
		return
	end
	local hull = ArenaContext.WorldPosition(tank.displayX, tank.displayY + TankConfig.BodySize.Y)
	FxKitArt.Puff(hull, LEFT_PUFFS, LEFT_SMOKE, LEFT_FADE_SECONDS)
	FxLabels.Pickup(hull, LEFT_WORD, LEFT_COLOR)
end

-- TankModel.Pose animates idle bob, wheel spin and lean every call, so tanks are posed every frame; only the
-- tag writes are skipped when nothing changed. A tank whose player left is faded out once and no longer posed.
local function placeTank(tank: TankView, dt: number?)
	local model = tank.model
	if not model or tank.shownLeft then
		return
	end
	if tank.left then
		vanish(tank, model)
		return
	end
	local heights = ArenaContext.heights
	local x, halfWidth = tank.displayX, TankConfig.BodySize.X / 2
	model.recoil = recoilOf(tank)
	local groundLeft, groundRight = TankMotion.Tilt(
		tank.userId,
		Terrain.GroundBelow(heights, x - halfWidth, tank.displayY + TILT_REACH),
		Terrain.GroundBelow(heights, x + halfWidth, tank.displayY + TILT_REACH),
		dt
	)
	local angle = if isMe(tank) then tank.angle else TankMotion.Aim(tank.userId) or tank.angle
	TankModel.Pose(
		model,
		ArenaContext.WorldPosition(x, tank.displayY),
		groundLeft,
		groundRight,
		angle,
		not tank.alive
	)
	-- While the player aims, their own bars step aside so they never hide the shot, but the tag and turn marker stay
	-- so it is always clear which tank is theirs.
	local locked = ArenaContext.IsTeamTurn() and not ArenaContext.shotActive and ArenaContext.locked[tank.userId] == true
	if tank.lockedTag ~= locked then
		tank.lockedTag = locked
		tagLayout.width = 0
	end
	local aiming = isMe(tank) and ArenaContext.CanAim()
	if tank.aimingTag ~= aiming then
		tank.aimingTag = aiming
		-- The tag's text is only rewritten on a relayout, which otherwise waits for the zoom to change.
		tagLayout.width = 0
		if tank.healthBar then
			tank.healthBar.holder.Visible = not aiming
		end
	end
	local shown = tank.alive
	local billboard = tank.billboard
	if billboard and tank.shownAlive ~= shown then
		tank.shownAlive = shown
		billboard.Enabled = shown
	end
	if model and not tank.alive and model.outline then
		TankModel.SetOutline(model, nil)
	end
	paintTagBars(tank)
	paintDamage(tank)
end

local function layoutTag(tank: TankView, scale: number, compact: boolean, studsPerPixel: number)
	local billboard, root, uiScale, label = tank.billboard, tank.tagRoot, tank.tagScale, tank.label
	if not billboard or not root or not uiScale or not label then
		return
	end
	local mine = isMe(tank)
	label.Text = if not mine then (if tank.lockedTag then tank.name .. LOCKED_SUFFIX else tank.name)
		elseif tank.aimingTag then YOUR_TURN_TAG
		elseif tank.lockedTag then YOU_LOCKED_TAG
		elseif compact then "You"
		else `{tank.name} (You)`
	local width, height = root.Size.X.Offset, root.Size.Y.Offset
	uiScale.Scale = scale
	billboard.Size = UDim2.fromOffset(width * scale, height * scale)
	billboard.StudsOffset = ArenaScale.Vector(Vector3.new(0, TAG_CLEARANCE + height * scale / 2 * studsPerPixel, 0))
	local hull = billboard.Adornee
	if hull then
		hull:SetAttribute(TAG_TOP_ATTRIBUTE, TAG_CLEARANCE + height * scale * studsPerPixel)
		hull:SetAttribute(STUDS_PER_PIXEL_ATTRIBUTE, studsPerPixel)
	end
end

local function readBar(root: Instance, name: string): TagBar?
	local holder = root:FindFirstChild(`{name}_bar`)
	local fill = holder and holder:FindFirstChild(`{name}_fill`)
	local chip = holder and holder:FindFirstChild(`{name}_chip`)
	local text = holder and holder:FindFirstChild(`{name}_text`)
	if
		not holder
		or not holder:IsA("GuiObject")
		or not fill
		or not fill:IsA("GuiObject")
		or not chip
		or not chip:IsA("GuiObject")
		or not text
		or not text:IsA("TextLabel")
	then
		return nil
	end
	return { holder = holder, fill = fill, chip = chip, text = text, color = fill.BackgroundColor3, token = 0 }
end

-- The tag is authored as ReplicatedStorage.Assets.TankTag; each tank gets a copy on its hull.
local function buildTag(tank: TankView, hull: Part)
	local assets = ReplicatedStorage:FindFirstChild(TAG_ASSETS)
	local template = assets and assets:FindFirstChild(TAG_TEMPLATE)
	if not template or not template:IsA("BillboardGui") then
		log:WarnOnce(
			TAG_TEMPLATE,
			"ReplicatedStorage.%s.%s (BillboardGui) is missing; tanks have no name tags",
			TAG_ASSETS,
			TAG_TEMPLATE
		)
		return
	end
	local billboard = template:Clone()
	local root = billboard:FindFirstChild("tag")
	local uiScale = root and root:FindFirstChildOfClass("UIScale")
	local label = root and root:FindFirstChild("player_name")
	local marker = root and root:FindFirstChild("turn_marker")
	if not root or not root:IsA("GuiObject") or not uiScale or not label or not label:IsA("TextLabel") then
		log:WarnOnce(
			`{TAG_TEMPLATE}/tag`,
			"ReplicatedStorage.%s.%s is missing tag, its UIScale or tag/player_name; tanks have no name tags",
			TAG_ASSETS,
			TAG_TEMPLATE
		)
		billboard:Destroy()
		return
	end
	ArenaScale.Fit(billboard)
	billboard.Adornee = hull
	billboard.Parent = hull
	label.Text = if isMe(tank) then `{tank.name} (You)` else tank.name
	if marker and marker:IsA("TextLabel") then
		marker.Visible = false
		tank.marker, tank.markerAt = marker, marker.Position
	end
	tank.billboard, tank.tagRoot, tank.tagScale, tank.label = billboard, root, uiScale, label
	tank.healthBar, tank.armorBar = readBar(root, "health"), readBar(root, "armor")
end

local function sideColor(tank: TankView): Color3
	if isMe(tank) then
		return ME_COLOR
	end
	local mine = ArenaContext.MyTank()
	local ally = mine ~= nil and tank.team ~= 0 and tank.team == mine.team
	return if ally then ALLY_COLOR else ENEMY_COLOR
end

-- Needs every tank spawned first: whether a tank is a teammate depends on which one is the player's.
local function paintSide(tank: TankView)
	local color = sideColor(tank)
	if tank.label then
		tank.label.TextColor3 = color
	end
	if tank.marker then
		tank.marker.TextColor3 = color
	end
	local bar = tank.healthBar
	if bar then
		bar.color = color
		bar.fill.BackgroundColor3 = color
	end
	if tank.model then
		TankModel.SetOutline(tank.model, color)
	end
end

local function buildDamage(tank: TankView, hull: BasePart)
	local assets = ReplicatedStorage:FindFirstChild(TAG_ASSETS)
	local template = assets and assets:FindFirstChild(DAMAGE_TEMPLATE)
	if not template or not template:IsA("Attachment") then
		log:WarnOnce(DAMAGE_TEMPLATE, "ReplicatedStorage.%s.%s (Attachment) is missing", TAG_ASSETS, DAMAGE_TEMPLATE)
		return
	end
	local fx = template:Clone()
	ArenaScale.Fit(fx)
	fx.Parent = hull
	tank.damageFx = fx
end

local function buildArrow(tank: TankView, screen: ScreenGui)
	local assets = ReplicatedStorage:FindFirstChild(TAG_ASSETS)
	local template = assets and assets:FindFirstChild(EDGE_ARROW_TEMPLATE)
	if not template or not template:IsA("TextLabel") then
		log:WarnOnce(EDGE_ARROW_TEMPLATE, "ReplicatedStorage.%s.%s (TextLabel) is missing", TAG_ASSETS, EDGE_ARROW_TEMPLATE)
		return
	end
	local arrow = template:Clone()
	arrow.Name = `Arrow_{tank.userId}`
	arrow.Text = tank.name
	arrow.TextColor3 = sideColor(tank)
	arrow.Visible = false
	arrow.Parent = screen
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
		level = if type(row.level) == "number" then row.level else nil,
		skinId = if type(row.skinId) == "string" then row.skinId else nil,
		explosionId = if type(row.explosionId) == "string" then row.explosionId else nil,
		look = if type(row.look) == "table" then row.look else nil,
		scale = if type(row.scale) == "number" then math.clamp(row.scale, 1, MAX_SCALE) else 1,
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
		left = row.left == true,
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
	local scale = math.clamp(TAG_SIZE * zoom * ScreenFit.Scale(), TAG_MIN_SCALE, TAG_MAX_SCALE)
	local compact = viewWidth > baseWidth * TAG_COMPACT_ZOOM
	local studsPerPixel = viewWidth / math.max(1, viewport.X)
	for _, tank in ArenaContext.tankOrder do
		layoutTag(tank, scale, compact, studsPerPixel)
	end
end

type EdgeName = { tank: TankView, arrow: TextLabel, y: number }

local function showArrow(tank: TankView, arrow: TextLabel, visible: boolean)
	if tank.arrowShown ~= visible then
		tank.arrowShown = visible
		arrow.Visible = visible
	end
end

-- Names on one edge keep their tank's height where they can, but never overlap: each sits at least a name's height
-- below the one above it, and the column slides back up if that runs off the bottom of the band.
local function stack(names: { EdgeName }, viewport: Vector2)
	table.sort(names, function(a, b)
		return a.y < b.y
	end)
	local top, bottom = viewport.Y * EDGE_ARROW_TOP, viewport.Y * EDGE_ARROW_BOTTOM
	local function step(entry: EdgeName): number
		local gap = entry.arrow:GetAttribute("Gap")
		return entry.arrow.AbsoluteSize.Y + viewport.Y * (if type(gap) == "number" then gap else 0)
	end
	for index, entry in names do
		entry.y = math.max(entry.y, top)
		if index > 1 then
			entry.y = math.max(entry.y, names[index - 1].y + step(entry))
		end
	end
	for index = #names, 1, -1 do
		local entry = names[index]
		local below = names[index + 1]
		entry.y = math.min(entry.y, if below then below.y - step(entry) else bottom)
	end
end

local function placeArrow(tank: TankView, entry: EdgeName, left: boolean, viewport: Vector2)
	local arrow = entry.arrow
	if tank.arrowLeft ~= left then
		tank.arrowLeft = left
		arrow.AnchorPoint = Vector2.new(if left then 0 else 1, 0.5)
		arrow.TextXAlignment = if left then Enum.TextXAlignment.Left else Enum.TextXAlignment.Right
	end
	local inset = viewport.X * EDGE_ARROW_INSET
	local position = UDim2.fromOffset(if left then inset else viewport.X - inset, math.floor(entry.y + 0.5))
	if tank.arrowPosition ~= position then
		tank.arrowPosition = position
		arrow.Position = position
	end
end

local function updateArrows()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local viewport = camera.ViewportSize
	local sides: { [boolean]: { EdgeName } } = { [true] = {}, [false] = {} }
	for _, tank in ArenaContext.tankOrder do
		local arrow = tank.arrow
		if not arrow then
			continue
		end
		local top = ArenaContext.WorldPosition(tank.displayX, tank.displayY + TankConfig.BodySize.Y)
		local point = ArenaScale.Screen(top)
		local offLeft, offRight = point.X < 0, point.X > viewport.X
		local visible = tank.alive and (offLeft or offRight)
		showArrow(tank, arrow, visible)
		if visible then
			table.insert(sides[offLeft], { tank = tank, arrow = arrow, y = point.Y })
		end
	end
	for left, names in sides do
		stack(names, viewport)
		for _, entry in names do
			placeArrow(entry.tank, entry, left, viewport)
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
			TankModel.SetSkin(model, skinId)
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
		local model = TankModel.Build(skinId, folder, `Tank_{tank.userId}`, TankModel.TrackStuds * tank.scale)
		TankModel.InArena(model)
		tank.model = model
		FxArena.muzzles[tank.userId] = function(): Vector3?
			return (TankModel.Muzzle(model))
		end
		FxArena.heads[tank.userId] = {
			has = function(): boolean
				return TankModel.HasHead(model)
			end,
			sneeze = function(windup: number)
				TankModel.Sneeze(model, windup)
			end,
		}
		buildTag(tank, model.hull)
		buildDamage(tank, model.hull)
		if tank.left then
			vanish(tank, model, true)
		end
		placeTank(tank)
	end
	for _, tank in ArenaContext.tankOrder do
		paintSide(tank)
		if not isMe(tank) and not tank.left then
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
	local fromOther = data.userId ~= ArenaContext.MyId()
	for _, key in { "x", "y", "health", "maxHealth", "armor", "maxArmor", "fuel", "maxFuel" } do
		if type(data[key]) == "number" then
			(tank :: any)[key] = data[key]
		end
	end
	if type(data.x) == "number" or type(data.y) == "number" then
		TankMotion.Moved(tank.userId, tank.x, tank.y)
	end
	if type(data.alive) == "boolean" then
		tank.alive = data.alive
	end
	if data.left == true then
		tank.left = true
	end
	-- A leaver's tank driven on by a stand-in bot takes the bot's name.
	if type(data.name) == "string" and data.name ~= tank.name then
		tank.name = data.name
		tagLayout.width = 0
		if tank.arrow then
			tank.arrow.Text = data.name
		end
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
	if fromOther and (type(data.angle) == "number" or type(data.power) == "number") then
		local weaponId = if type(data.weaponId) == "string" then data.weaponId else nil
		TankMotion.Aimed(tank.userId, tank.angle, tank.power, weaponId)
	end
end

function TankViews.Animate(dt: number)
	local glide = 1 - math.exp(-TANK_GLIDE * dt)
	local bob = math.abs(math.sin(os.clock() * 5)) * MARKER_BOB
	local current = ArenaContext.turn
	local activeId = if current and not ArenaContext.shotActive then current.userId else nil
	local driving = false
	for _, tank in ArenaContext.tankOrder do
		local slidX, slidY = TankMotion.Position(tank.userId, if isMe(tank) then MOTION.OwnDelay else MOTION.Delay)
		if not slidX or not slidY then
			TankMotion.Moved(tank.userId, tank.x, tank.y)
		end
		local x, y = slidX or tank.x, slidY or tank.y
		-- Only a tank on its turn (or in the pre-game) is driving; a slide during a shot is a blast's push or a fall,
		-- which the engine loop has no business playing over.
		local mayDrive = not ArenaContext.shotActive
			and (ArenaContext.InTurn(tank.userId) or (current ~= nil and current.pregame))
		driving = driving or (tank.alive and mayDrive and math.abs(tank.x - x) > DRIVE_SOUND_STUDS)
		tank.displayX = x
		-- The server only settles living tanks; a wreck drops onto whatever ground is left under it.
		if tank.alive then
			tank.displayY = y
		else
			local restY = Terrain.GroundBelow(ArenaContext.heights, x, y + TILT_REACH)
			tank.displayY += (math.min(restY, y) - tank.displayY) * glide
		end
		placeTank(tank, dt)
		local marker = tank.marker
		if not marker then
			continue
		end
		-- A team turn marks every tank on the side still to lock in its shot.
		local active = if current and current.userIds
			then not ArenaContext.shotActive and ArenaContext.InTurn(tank.userId) and not ArenaContext.locked[tank.userId]
			else tank.userId == activeId
		if tank.markerShown ~= active then
			tank.markerShown = active
			marker.Visible = active
		end
		if active then
			marker.Position = (tank.markerAt or UDim2.new()) - UDim2.fromOffset(0, bob * 10)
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
	for _, tank in ArenaContext.tankOrder do
		FxArena.muzzles[tank.userId] = nil
		FxArena.heads[tank.userId] = nil
	end
	engine.lastDriving = 0
	setEngine(false)
	TankMotion.Reset()
	tagLayout.width = 0
	table.clear(skins.shown)
end

return TankViews
