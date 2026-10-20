--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local TankViewConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankViewConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ArenaScale = require("../Fx/ArenaScale")
local HudStyle = require("../Hud/HudStyle")
local ArenaContext = require("./ArenaContext")
local TankMotion = require("./TankMotion")

-- A dot for at least every this much flight time, so a harder shot spreads them further and the dots themselves show
-- power; a long flight spaces them out to fit the pool.
local AIM_DOT_SECONDS = 0.07
-- How finely the flight to the ground is stepped to find its length.
local FLIGHT_STEP = 0.03
-- Dots never sit closer than this many screen pixels, so a soft shot or a zoomed-out view never clumps into a blob.
local AIM_DOT_MIN_GAP_PIXELS = 22
-- A cone weapon's straight guide places a dot every this many studs.
local CONE_DOT_SPACING = 5.5
local AIM_DOTS_PER_SHELL = 40
-- A weapon firing several shells at once (Spread) shows a guide for each.
local MAX_SHELLS = 1
for _, weapon in WeaponConfig.Weapons do
	if weapon.behavior == "Spread" then
		MAX_SHELLS = math.max(MAX_SHELLS, weapon.tune.count)
	end
end
local AIM_DOT_POOL = AIM_DOTS_PER_SHELL * MAX_SHELLS
-- These turn into something else at the top of their climb, so their guide ends there.
local APEX_BEHAVIORS: { [string]: boolean } = { Seeker = true, Splitter = true }
-- Dots are sized in screen pixels, so they read the same at every zoom: the first this big, shrinking to the last.
local AIM_DOT_PIXELS = 12
local AIM_DOT_END_PIXELS = 6
-- The ink ring round each dot, in pixels a side.
local AIM_DOT_OUTLINE = 3
-- Those pixel sizes are for a screen this tall; others scale them, within these bounds, so a phone's arc stays fine.
local AIM_DOT_SCREEN = 760
local AIM_DOT_MIN_SCALE, AIM_DOT_MAX_SCALE = 0.5, 1.3
-- How much the last dot's ink rim fades. The white core never fades: see-through, it showed the ink behind it and
-- read grey.
local AIM_DOT_FADE = 0.35
local AIM_DOT_COLOR = Color3.fromRGB(255, 255, 255)
local AIM_INK_COLOR = Color3.fromRGB(21, 23, 28)
-- A drag this long (a share of the screen's height) sweeps power from nothing to full, so a phone's small
-- screen still gives fine control. At 0.32 a cursor a third of the screen away was already full power.
local AIM_REACH_SCREEN = 0.5
local AIM_TEMPLATE_FOLDER = "Assets"
local AIM_TEMPLATE = "AimRing"
-- Pixels between the bottom of the tank and the readout under it.
local READOUT_GAP = 6
-- The readout shrinks with the screen (ScreenFit), but no smaller than this, so it stays as readable as the HUD's labels.
local READOUT_MIN_FIT = 0.6
local PEER_AIM = TankViewConfig.Aim
-- Every tank that can be aiming at once: a whole side in a 5v5 team turn, as a watcher sees it.
local PEER_SLOTS = 5

local AimGuide = {}

local log = Log.new("AimGuide")

type Dot = { core: Part, ink: Part }
type TankView = ArenaContext.TankView

local dots: { Dot } = {}
local dotShown: { boolean } = {}
local readout: TextLabel? = nil
local readoutSize = UDim2.new()

-- Another tank's aim while it is that tank's turn: its arc (teammates only, by default) and its readout.
type Peer = { dots: { Part }, shown: { boolean }, readout: TextLabel? }

local peers: { Peer } = {}

-- Only the readout is taken from the authored AimRing; the arc of dots is the whole aim guide.
local function buildReadout(screen: ScreenGui): TextLabel?
	local folder = ReplicatedStorage:FindFirstChild(AIM_TEMPLATE_FOLDER)
	local template = folder and folder:FindFirstChild(AIM_TEMPLATE)
	local source = template and template:FindFirstChild("readout")
	if not source or not source:IsA("TextLabel") then
		log:WarnOnce(
			AIM_TEMPLATE,
			"ReplicatedStorage.%s.%s.readout (TextLabel) is missing; there is no aim readout",
			AIM_TEMPLATE_FOLDER,
			AIM_TEMPLATE
		)
		return nil
	end
	local label = source:Clone()
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Visible = false
	label.Parent = screen
	return label
end

local function onScreen(x: number, y: number): Vector2?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local point = ArenaScale.Screen(ArenaContext.WorldPosition(x, y))
	return Vector2.new(point.X, point.Y)
end

-- The point aim drags are measured from (the top of the player's tank) and the drag length that is full power.
local function pivotOnScreen(): (Vector2?, number)
	local camera = Workspace.CurrentCamera
	local mine = ArenaContext.MyTank()
	if not camera or not mine then
		return nil, 0
	end
	return onScreen(mine.displayX, mine.displayY + TankConfig.BodySize.Y), camera.ViewportSize.Y * AIM_REACH_SCREEN
end

local function hideDot(index: number, dot: Dot)
	if dotShown[index] then
		dotShown[index] = false
		dot.core.Transparency = 1
		dot.ink.Transparency = 1
	end
end

local function weaponLevel(id: string): number
	local levels = Loader.WeaponLevelsController
	if ArenaContext.baseWeapons or not levels then
		return 1
	end
	return math.clamp(levels:GetLevel(id), 1, WeaponUpgradeConfig.MaxLevel)
end

-- Seconds the shell flies before it meets the ground or leaves the map, ignoring wind.
local function flightSeconds(startX: number, startY: number, angle: number, speed: number): number
	local radians = math.rad(angle)
	local vx, vy = math.cos(radians) * speed, math.sin(radians) * speed
	local heights = ArenaContext.heights
	local width = Terrain.Width(heights)
	local t = 0
	while t < PEER_AIM.GuideMaxSeconds do
		t += FLIGHT_STEP
		local x, y = startX + vx * t, startY + vy * t - 0.5 * ArenaConfig.Gravity * t * t
		if x < 0 or x > width or y <= Terrain.HeightAt(heights, x) then
			return t
		end
	end
	return PEER_AIM.GuideMaxSeconds
end

-- A dot every AIM_DOT_SECONDS of the shell's flight (further apart when `seconds` would need more dots than a shell
-- has), ignoring wind, for `seconds`. A dot within `minGap` studs of the last is skipped, except the final one, so
-- the guide always reaches as far. It stops where the path meets the ground or leaves the map.
local function arcPoints(
	startX: number,
	startY: number,
	angle: number,
	speed: number,
	seconds: number,
	minGap: number
): { Vector2 }
	local radians = math.rad(angle)
	local vx, vy = math.cos(radians) * speed, math.sin(radians) * speed
	local heights = ArenaContext.heights
	local width = Terrain.Width(heights)
	local points: { Vector2 } = {}
	local last = Vector2.new(startX, startY)
	local step = math.max(AIM_DOT_SECONDS, seconds / (AIM_DOTS_PER_SHELL - 1))
	local t = 0
	while t < seconds do
		t = math.min(t + step, seconds)
		local point = Vector2.new(startX + vx * t, startY + vy * t - 0.5 * ArenaConfig.Gravity * t * t)
		if point.X < 0 or point.X > width or point.Y <= Terrain.HeightAt(heights, point.X) then
			break
		end
		if t >= seconds and #points > 0 and (point - points[#points]).Magnitude < minGap then
			points[#points] = point
		elseif t >= seconds or (point - last).Magnitude >= minGap then
			table.insert(points, point)
		end
		last = points[#points] or last
	end
	return points
end

-- A cone weapon reaches only as far as its cloud, in a straight line, so its guide stops where the cloud does.
local function conePoints(
	startX: number,
	startY: number,
	angle: number,
	power: number,
	weapon: WeaponConfig.Weapon,
	spacing: number
): { Vector2 }
	local share = (power - TankConfig.PowerMin) / (TankConfig.PowerMax - TankConfig.PowerMin)
	local minRange = weapon.tune.minRange or 0
	local range = weapon.radius * (minRange + (1 - minRange) * math.clamp(share, 0, 1))
	local direction = Vector2.new(math.cos(math.rad(angle)), math.sin(math.rad(angle)))
	local points: { Vector2 } = {}
	for index = 1, math.min(AIM_DOTS_PER_SHELL, math.floor(range / spacing)) do
		table.insert(points, Vector2.new(startX, startY) + direction * spacing * index)
	end
	return points
end

-- One stub of dots per shell the weapon fires, each the way that shell flies at first (PlanCore.Muzzle).
local function guideStubs(
	x: number,
	y: number,
	angle: number,
	power: number,
	weapon: WeaponConfig.Weapon?,
	level: number,
	minGap: number
): { { Vector2 } }
	local originY = y + TankConfig.BodySize.Y
	if weapon and weapon.behavior == "Cone" then
		local startX, startY = Ballistics.Muzzle(x, originY, angle)
		return { conePoints(startX, startY, angle, power, weapon, math.max(CONE_DOT_SPACING, minGap)) }
	end
	local offsets = { 0 }
	if weapon and weapon.behavior == "Spread" then
		offsets = {}
		for index = 1, weapon.tune.count do
			table.insert(offsets, (index - (weapon.tune.count + 1) / 2) * weapon.tune.spread)
		end
	end
	local speed = power * ArenaConfig.SpeedPerPower * (if weapon then weapon.speedMul else 1)
	local share = math.min(1, PEER_AIM.GuideShare + PEER_AIM.GuideSharePerLevel * (level - 1))
	local stubs = {}
	for _, offset in offsets do
		local shellAngle = angle + offset
		local startX, startY = Ballistics.Muzzle(x, originY, shellAngle)
		local reach = flightSeconds(startX, startY, shellAngle, speed) * share
		if weapon and APEX_BEHAVIORS[weapon.behavior] then
			reach = math.min(reach, math.max(0, math.sin(math.rad(shellAngle)) * speed / ArenaConfig.Gravity))
		end
		table.insert(stubs, arcPoints(startX, startY, shellAngle, speed, reach, minGap))
	end
	return stubs
end

type Placed = { point: Vector2, along: number }

-- Every stub's dots in one list, each with how far along its own stub it sits (0 first, 1 last), at most `limit`.
local function flatten(stubs: { { Vector2 } }, limit: number): { Placed }
	local placed: { Placed } = {}
	for _, stub in stubs do
		for index, point in stub do
			if #placed >= limit then
				return placed
			end
			table.insert(placed, { point = point, along = (index - 1) / math.max(1, #stub - 1) })
		end
	end
	return placed
end

-- Ignores wind, so reading the wind is still the player's job.
local function updateDots()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local studsPerPixel = ArenaContext.viewWidth / math.max(1, camera.ViewportSize.X)
	local screenScale = math.clamp(camera.ViewportSize.Y / AIM_DOT_SCREEN, AIM_DOT_MIN_SCALE, AIM_DOT_MAX_SCALE)
	local look = camera.CFrame.LookVector
	local mine = ArenaContext.MyTank()
	local visible = ArenaContext.CanAim() and mine ~= nil
	local angle, power = ArenaContext.angle, ArenaContext.power
	local weaponId = ArenaContext.weaponId
	local weapon = WeaponConfig.Weapons[weaponId]
	local minGap = AIM_DOT_MIN_GAP_PIXELS * screenScale * studsPerPixel
	local placed: { Placed } = {}
	if visible and mine then
		-- From where the tank is drawn, so a rolling tank's guide leaves its barrel, not the server's spot ahead.
		local stubs = guideStubs(mine.displayX, mine.displayY, angle, power, weapon, weaponLevel(weaponId), minGap)
		placed = flatten(stubs, #dots)
	end
	local width = Terrain.Width(ArenaContext.heights)
	for index, dot in dots do
		local entry = placed[index]
		local x, y = if entry then entry.point.X else -1, if entry then entry.point.Y else 0
		if not entry or not visible or x < 0 or x > width or y <= Terrain.HeightAt(ArenaContext.heights, x) then
			hideDot(index, dot)
			continue
		end
		dotShown[index] = true
		local along = entry.along
		local pixels = (AIM_DOT_PIXELS + (AIM_DOT_END_PIXELS - AIM_DOT_PIXELS) * along) * screenScale
		local size = pixels * studsPerPixel
		local inkSize = (pixels + AIM_DOT_OUTLINE * 2 * screenScale) * studsPerPixel
		local position = ArenaContext.WorldPosition(x, y)
		local fade = AIM_DOT_FADE * along
		dot.core.Size = ArenaScale.Vector(Vector3.one * size)
		dot.core.Position = ArenaScale.Out(position)
		dot.core.Transparency = 0
		-- Pushed back from the camera so the white dot sits in front and only the ink's rim shows round it.
		dot.ink.Size = ArenaScale.Vector(Vector3.one * inkSize)
		dot.ink.Position = ArenaScale.Out(position + look * inkSize)
		dot.ink.Transparency = fade
	end
end

local function placeReadout(label: TextLabel, tank: TankView?, angle: number, power: number)
	local base = if tank then onScreen(tank.displayX, tank.displayY) else nil
	label.Visible = base ~= nil
	if not base then
		return
	end
	local fit = math.max(ScreenFit.Scale(), READOUT_MIN_FIT)
	label.Size = UDim2.fromOffset(readoutSize.X.Offset * fit, readoutSize.Y.Offset * fit)
	label.Position = UDim2.fromOffset(base.X, base.Y + READOUT_GAP)
	label.Text = `{math.floor(power + 0.5)}  ·  {math.floor(angle + 0.5)}°`
end

local function updateReadout()
	local label = readout
	if not label then
		return
	end
	local mine = ArenaContext.MyTank()
	placeReadout(label, if mine and ArenaContext.CanAim() then mine else nil, ArenaContext.angle, ArenaContext.power)
end

local function isPeerAiming(tank: TankView): boolean
	local turn = ArenaContext.turn
	return turn ~= nil
		and not turn.pregame
		and not turn.airdrop
		and not ArenaContext.shotActive
		and tank.alive
		and tank.userId ~= ArenaContext.MyId()
		and ArenaContext.InTurn(tank.userId)
		and not ArenaContext.locked[tank.userId]
end

-- A watcher with no tank of their own sees every side as an enemy.
local function isAlly(tank: TankView): boolean
	local mine = ArenaContext.MyTank()
	return mine ~= nil and tank.team ~= 0 and tank.team == mine.team
end

local function hidePeerDots(peer: Peer, from: number)
	for index = from, #peer.dots do
		if peer.shown[index] then
			peer.shown[index] = false
			peer.dots[index].Transparency = 1
		end
	end
end

local function drawPeerArc(
	peer: Peer,
	tank: TankView,
	angle: number,
	power: number,
	studsPerPixel: number,
	screenScale: number
)
	local weapon = WeaponConfig.Weapons[TankMotion.Weapon(tank.userId) or WeaponConfig.Default]
	local minGap = AIM_DOT_MIN_GAP_PIXELS * screenScale * studsPerPixel
	local stubs = guideStubs(tank.displayX, tank.displayY, angle, power, weapon, 1, minGap)
	local placed = flatten(stubs, #peer.dots)
	local heights = ArenaContext.heights
	local width = Terrain.Width(heights)
	local color = if isAlly(tank) then HudStyle.Palette.Ally else HudStyle.Palette.Enemy
	for index, dot in peer.dots do
		local entry = placed[index]
		local point = if entry then entry.point else nil
		if not point or point.X < 0 or point.X > width or point.Y <= Terrain.HeightAt(heights, point.X) then
			-- Hidden one by one: a stub that ends early must not hide the next stub's dots.
			if peer.shown[index] then
				peer.shown[index] = false
				dot.Transparency = 1
			end
			continue
		end
		peer.shown[index] = true
		local along = entry.along
		local pixels = (AIM_DOT_PIXELS + (AIM_DOT_END_PIXELS - AIM_DOT_PIXELS) * along) * screenScale
		dot.Size = ArenaScale.Vector(Vector3.one * pixels * PEER_AIM.ArcDotScale * studsPerPixel)
		dot.Position = ArenaScale.Out(ArenaContext.WorldPosition(point.X, point.Y))
		dot.Color = color
		dot.Transparency = PEER_AIM.ArcTransparency
	end
end

-- Whoever else is aiming now: their barrel turn (TankViews), readout and arc, as TankViewConfig.Aim allows.
local function updatePeers()
	local camera = Workspace.CurrentCamera
	if not camera or #peers == 0 then
		return
	end
	local studsPerPixel = ArenaContext.viewWidth / math.max(1, camera.ViewportSize.X)
	local screenScale = math.clamp(camera.ViewportSize.Y / AIM_DOT_SCREEN, AIM_DOT_MIN_SCALE, AIM_DOT_MAX_SCALE)
	local used = 0
	for _, tank in ArenaContext.tankOrder do
		if used >= #peers or not isPeerAiming(tank) then
			continue
		end
		used += 1
		local peer = peers[used]
		local ally = isAlly(tank)
		local relayedAngle, relayedPower = TankMotion.Aim(tank.userId)
		local angle, power = relayedAngle or tank.angle, relayedPower or tank.power
		local showArc = if ally then PEER_AIM.ShowArcToTeammates else PEER_AIM.ShowArcToEnemies
		if showArc then
			drawPeerArc(peer, tank, angle, power, studsPerPixel, screenScale)
		else
			hidePeerDots(peer, 1)
		end
		local label = peer.readout
		if label then
			placeReadout(label, if ally or PEER_AIM.ShowPowerToEnemies then tank else nil, angle, power)
		end
	end
	for index = used + 1, #peers do
		local peer = peers[index]
		hidePeerDots(peer, 1)
		if peer.readout then
			peer.readout.Visible = false
		end
	end
end

AimGuide.PivotOnScreen = pivotOnScreen

-- The aim's own point on screen: out from the pivot along `angle`, as far as `power` reaches. Drags move it.
function AimGuide.HandleOnScreen(angle: number, power: number): Vector2?
	local pivot, radius = pivotOnScreen()
	if not pivot or radius <= 0 then
		return nil
	end
	local radians = math.rad(angle)
	return pivot + Vector2.new(math.cos(radians), -math.sin(radians)) * radius * power / TankConfig.PowerMax
end

function AimGuide.Build(screen: ScreenGui, container: Instance)
	readout = buildReadout(screen)
	readoutSize = if readout then readout.Size else UDim2.new()
	local folder = ArenaContext.MakeFolder("AimGuide", container)
	local function ball(name: string, color: Color3, material: Enum.Material): Part
		local part = ArenaContext.MakePart(Vector3.one, color, folder)
		part.Name = name
		part.Shape = Enum.PartType.Ball
		part.Material = material
		part.Transparency = 1
		return part
	end
	for index = 1, AIM_DOT_POOL do
		dots[index] = {
			core = ball(`Dot_{index}`, AIM_DOT_COLOR, Enum.Material.Neon),
			ink = ball(`DotInk_{index}`, AIM_INK_COLOR, Enum.Material.SmoothPlastic),
		}
		dotShown[index] = false
	end
	for slot = 1, PEER_SLOTS do
		local peer: Peer = { dots = {}, shown = {}, readout = if readout then buildReadout(screen) else nil }
		for index = 1, PEER_AIM.ArcDots do
			peer.dots[index] = ball(`PeerDot_{slot}_{index}`, AIM_DOT_COLOR, Enum.Material.Neon)
			peer.shown[index] = false
		end
		peers[slot] = peer
	end
end

function AimGuide.Update()
	updateDots()
	updateReadout()
	updatePeers()
end

function AimGuide.Reset()
	table.clear(dots)
	table.clear(dotShown)
	table.clear(peers)
	readout = nil
end

return AimGuide
