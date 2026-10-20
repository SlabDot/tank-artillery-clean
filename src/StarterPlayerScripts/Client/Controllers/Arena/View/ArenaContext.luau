--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local TimerKit = require("@game/ReplicatedStorage/Shared/Util/Core/TimerKit")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ArenaScale = require("../Fx/ArenaScale")
local TankModel = require("./TankModel")

-- The arena camera narrows the view to 20 degrees; the lobby goes back to the Roblox default.
local LOBBY_FOV = 70

local BASE_VIEW_WIDTH = 150

-- One bar of the overhead tag: the fill, the red damage chip under it and the "now/max" label on top.
export type TagBar = {
	holder: GuiObject,
	fill: GuiObject,
	chip: GuiObject,
	text: TextLabel,
	color: Color3,
	shown: number?,
	token: number,
}

export type TankView = {
	userId: number,
	name: string,
	-- Sent for every tank, players and bots alike; `look` is a bot's outfit (BotIdentity.Look).
	level: number?,
	skinId: string?,
	explosionId: string?,
	look: any?,
	-- A boss is drawn this many times a normal tank's size.
	scale: number,
	x: number,
	y: number,
	angle: number,
	power: number,
	health: number,
	maxHealth: number,
	armor: number,
	maxArmor: number,
	fuel: number,
	maxFuel: number,
	alive: boolean,
	-- Its player left and nobody drives it: it fades off the field instead of being destroyed.
	left: boolean?,
	ammo: { [string]: number },
	color: Color3,
	team: number,
	displayX: number,
	displayY: number,
	model: TankModel.Model?,
	billboard: BillboardGui?,
	tagScale: UIScale?,
	tagRoot: GuiObject?,
	label: TextLabel?,
	marker: TextLabel?,
	markerAt: UDim2?,
	healthBar: TagBar?,
	armorBar: TagBar?,
	arrow: TextLabel?,
	recoilAt: number?,
	shownAlive: boolean?,
	shownLeft: boolean?,
	markerShown: boolean?,
	aimingTag: boolean?,
	-- Its shot is locked in for this team turn, which its name tag says.
	lockedTag: boolean?,
	arrowShown: boolean?,
	arrowLeft: boolean?,
	arrowPosition: UDim2?,
	damageFx: Attachment?,
	damageStage: number?,
}

-- `airdrop`: nobody's turn while a round-start airdrop lands. A team turn (RoundConfig.TeamTurns) lists every tank on
-- the side in `userIds`, and `team` is theirs; `userId` is then the first of them.
export type Turn = {
	userId: number,
	timer: TimerKit.Timer,
	wind: number,
	pregame: boolean,
	airdrop: boolean?,
	userIds: { number }?,
	team: number?,
}
-- `grab` is where the press landed, in viewport pixels; the aim it started from is kept for a cancelled drag.
export type Drag = { input: InputObject, angle: number, power: number, grab: Vector2 }

local player = Players.LocalPlayer

local ArenaContext = {
	BaseViewWidth = BASE_VIEW_WIDTH,
	player = player,
	janitor = Janitor.new(),
	folder = nil :: Folder?,
	heights = {} :: Terrain.Heights,
	-- The top of the rock standing on the floor, which GroundView draws; the same as heights without caves.
	baseHeights = {} :: Terrain.Heights,
	origin = Vector3.zero,
	seed = 0,
	tanks = {} :: { [number]: TankView },
	tankOrder = {} :: { TankView },
	inArena = false,
	roundPhase = "Lobby",
	roundTimer = TimerKit.Start(0),
	turn = nil :: Turn?,
	angle = TankConfig.AngleStart,
	power = TankConfig.PowerStart,
	weaponId = WeaponConfig.Default,
	held = { angle = 0, power = 0, move = 0 },
	-- An aim the held arrows stop on when they reach it (the first match's coaching), so a held arrow cannot run past.
	aimLock = nil :: { angle: number, power: number }?,
	-- The first-match drive step drives this way itself (0 for not) while the player holds no drive key.
	moveAssist = 0,
	-- This match fights with every weapon at level 1 (RoundConfig.WeaponLevelCapBelowLevel).
	baseWeapons = false,
	-- Sudden Death (RoundConfig.SuddenDeath) has begun; its banner has played.
	suddenDeath = false,
	waitingForShot = false,
	shotActive = false,
	-- The tanks that have locked in their shot this team turn, by user id, and the turn it is.
	locked = {} :: { [number]: boolean },
	turnNumber = nil :: number?,
	-- Shots still in the air or landing: a team turn's chain overlaps them.
	shotsInFlight = 0,
	-- The turn's one shot has been fired; its shell landing does not hand the turn back before the next one starts.
	turnSpent = false,
	viewWidth = BASE_VIEW_WIDTH,
	zoomGoal = BASE_VIEW_WIDTH,
	shotId = 0,
	shellFocus = nil :: Vector2?,
	blastFocus = nil :: { at: Vector2, untilTime: number }?,
	drag = nil :: Drag?,
	markers = nil :: ScreenGui?,
	stageCamera = nil :: CFrame?,
	-- Watching a match this player is not in (WatchService): the arena shows, nothing in it is theirs.
	watching = false,
	-- The tank a spectator's camera stays on between shots; nil follows whoever's turn it is.
	followUserId = nil :: number?,
	-- Where the player's aim guide reaches while it shows, so the camera keeps the whole arc on screen.
	aimBounds = nil :: { left: number, right: number, top: number }?,
}

function ArenaContext.WorldPosition(x: number, y: number): Vector3
	return ArenaContext.origin + Vector3.new(x, y, 0)
end

-- The tank this player drives: their own, or the bot teammate's after a paid Bot Takeover (ControlledTank).
function ArenaContext.MyId(): number
	local controlled = player:GetAttribute("ControlledTank")
	return if type(controlled) == "number" then controlled else player.UserId
end

function ArenaContext.MyTank(): TankView?
	return ArenaContext.tanks[ArenaContext.MyId()]
end

-- Whether `userId`'s tank is one this turn belongs to (every tank on the side in a team turn).
function ArenaContext.InTurn(userId: number): boolean
	local turn = ArenaContext.turn
	if not turn then
		return false
	end
	local ids = turn.userIds
	return turn.userId == userId or (ids ~= nil and table.find(ids, userId) ~= nil)
end

function ArenaContext.IsTeamTurn(): boolean
	local turn = ArenaContext.turn
	return turn ~= nil and turn.userIds ~= nil
end

function ArenaContext.IsMyTurn(): boolean
	local me = ArenaContext.MyId()
	return ArenaContext.InTurn(me)
		and not ArenaContext.locked[me]
		and not ArenaContext.shotActive
		and not ArenaContext.turnSpent
end

-- Driving is also allowed for everyone during the pre-game; aiming and firing are not.
function ArenaContext.CanMove(): boolean
	local mine = ArenaContext.MyTank()
	local turn = ArenaContext.turn
	return mine ~= nil and mine.alive and (ArenaContext.IsMyTurn() or (turn ~= nil and turn.pregame))
end

function ArenaContext.CanAim(): boolean
	local mine = ArenaContext.MyTank()
	return ArenaContext.IsMyTurn() and not ArenaContext.waitingForShot and mine ~= nil and mine.alive
end

-- Watching, or destroyed while the round goes on: the camera is theirs to point at any tank.
function ArenaContext.Spectating(): boolean
	local mine = ArenaContext.MyTank()
	return ArenaContext.inArena and (ArenaContext.watching or (mine ~= nil and not mine.alive))
end

-- Steps the spectator camera to the next living tank; past the last it goes back to following turns.
function ArenaContext.CycleFollow(step: number)
	local alive: { number } = {}
	for _, tank in ArenaContext.tankOrder do
		if tank.alive then
			table.insert(alive, tank.userId)
		end
	end
	local index = 0
	for slot, userId in alive do
		if userId == ArenaContext.followUserId then
			index = slot
		end
	end
	local nextSlot = (index + step) % (#alive + 1)
	ArenaContext.followUserId = if nextSlot == 0 then nil else alive[nextSlot]
end

-- `size` is full size (ArenaScale); the part is drawn shrunk.
function ArenaContext.MakePart(size: Vector3, color: Color3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Size = ArenaScale.Vector(size)
	part.Color = color
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

function ArenaContext.MakeFolder(name: string, parent: Instance): Folder
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

function ArenaContext.Clear()
	ArenaContext.janitor:Cleanup()
	ArenaContext.baseWeapons = false
	ArenaContext.suddenDeath = false
	ArenaContext.folder = nil
	ArenaContext.markers = nil
	ArenaContext.stageCamera = nil
	table.clear(ArenaContext.tanks)
	table.clear(ArenaContext.tankOrder)
	ArenaContext.heights = {}
	ArenaContext.baseHeights = {}
	ArenaContext.seed = 0
	ArenaContext.drag = nil
	ArenaContext.turn = nil
	ArenaContext.inArena = false
	ArenaContext.shotActive = false
	ArenaContext.shotsInFlight = 0
	table.clear(ArenaContext.locked)
	ArenaContext.turnNumber = nil
	ArenaContext.waitingForShot = false
	ArenaContext.turnSpent = false
	ArenaContext.shotId += 1
	ArenaContext.shellFocus, ArenaContext.blastFocus = nil, nil
	ArenaContext.aimBounds = nil
	local held = ArenaContext.held
	held.angle, held.power, held.move = 0, 0, 0
	local camera = Workspace.CurrentCamera
	if camera then
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = LOBBY_FOV
	end
end

return ArenaContext
