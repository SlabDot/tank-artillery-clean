--!strict
local ContentProvider = game:GetService("ContentProvider")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Ballistics = require("@game/ReplicatedStorage/Shared/Util/Match/Ballistics")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local PullRetry = require("@game/ReplicatedStorage/Shared/Util/Core/PullRetry")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local TimerKit = require("@game/ReplicatedStorage/Shared/Util/Core/TimerKit")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local TransitionConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/TransitionConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ArenaScale = require("../Fx/ArenaScale")
local FxArena = require("../Fx/FxArena")
local AimGuide = require("../View/AimGuide")
local ArenaArsenal = require("../View/ArenaArsenal")
local ArenaCamera = require("../View/ArenaCamera")
local ArenaContext = require("../View/ArenaContext")
local ArenaInput = require("../View/ArenaInput")
local GroundView = require("../View/GroundView")
local TankViews = require("../View/TankViews")

local ArenaState = Packet("ArenaState")
local RequestArenaState = Packet("RequestArenaState")
local TurnState = Packet("TurnState")
local AimUpdate = Packet("AimUpdate")
local ShotFired = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local TankUpdate = Packet("TankUpdate")
local ShotResult = Packet("ShotResult")
local RoundState = Packet("RoundState")
local RequestRoundState = Packet("RequestRoundState")
local LeaveMatch = Packet("LeaveMatch")
local ArsenalSnapshot = Packet("ArsenalSnapshot")
local RequestArsenal = Packet("RequestArsenal")
local TeamLocks = Packet("TeamLocks")
local StopWatching = Packet("StopWatching")
local RequestWatchSync = Packet("RequestWatchSync")

local BLAST_HOLD_SECONDS = 1.2
-- What the player is told when the server turns a shot down, by TurnService:Fire's reason.
local SHOT_REFUSED_TEXT: { [string]: string } = {
	NotYourTurn = "It's not your turn any more",
	LockedIn = "Your shot is already locked in",
	OutOfAmmo = "Out of ammo - pick another weapon",
	UnknownWeapon = "You can't fire that weapon",
}
local SHOT_REFUSED_FALLBACK = "Your shot didn't go through - try again"
local SHELL_LEAD_SECONDS = 0.5
local SHELL_LEAD_SHARE = 0.5
local CAMERA_BIND = "ArenaCamera"
local SCENERY_FOLDER = "ArenaScenery"
-- Read by the loading screen: on joining a match server it stays up until the arena behind it is drawn.
local ARENA_DRAWN_ATTRIBUTE = "ArenaDrawn"
local DRAWN_WAIT_SECONDS = 20

type Flight = { samples: { { number } }, delay: number, seconds: number }

local ArenaController = {}

local context = ArenaContext
local player = context.player
local arsenalReceived = false
local watchedMatchId: any = nil
local sentFollow: number? = nil

local function bannerText(): (string, number)
	if context.roundPhase == "Countdown" then
		return `Starting in {math.ceil(TimerKit.Remaining(context.roundTimer))}`, 0
	end
	local current = context.turn
	if not current then
		return "", 0
	end
	if current.pregame then
		return `Starting in {math.ceil(TimerKit.Remaining(current.timer))}`, 0
	end
	-- Between rounds an airdrop is landing: nobody's turn yet.
	if current.airdrop then
		return "", 0
	end
	local shooter: ArenaContext.TankView? = context.tanks[current.userId]
	local ids = current.userIds
	if ids then
		-- A team turn is the side's while any tank on it lives.
		shooter = nil
		for _, userId in ids do
			local tank = context.tanks[userId]
			if tank and (tank.alive or not shooter) then
				shooter = tank
			end
		end
	end
	-- A tank destroyed on its own turn, or the shot that ended the round, leaves no turn to name.
	if context.roundPhase == "Ending" or (shooter and not shooter.alive) then
		return "", 0
	end
	local who = if ids and context.InTurn(context.MyId())
		then "Your team's turn"
		elseif ids then "Enemy team's turn"
		elseif current.userId == context.MyId() then "Your turn"
		else `{shooter and shooter.name or "..."}'s turn`
	-- Once the shot is fired the clock stops showing until the next turn, so the shooter's callout never pops again.
	if context.shotActive or context.turnSpent then
		return who, 0
	end
	local seconds = math.max(0, math.ceil(TimerKit.Remaining(current.timer)))
	local fraction = TimerKit.Remaining(current.timer) / math.max(0.001, current.timer.duration)
	return `{who} · {seconds}s`, math.clamp(fraction, 0, 1)
end

local function refreshHud()
	local hud = Loader.ArenaHudController
	if not hud then
		return
	end
	local showing = context.inArena and not context.stageCamera
	hud:SetVisible(showing)
	if not showing then
		return
	end

	local mine = context.MyTank()
	local myTurn = context.IsMyTurn()
	local text, fraction = bannerText()
	hud:Update({
		banner = text,
		myTurn = myTurn,
		turnFraction = fraction,
		wind = if context.turn then context.turn.wind else 0,
		participant = mine ~= nil,
		watching = context.watching,
		alive = mine ~= nil and mine.alive,
		canMove = context.CanMove(),
		canFire = myTurn and mine ~= nil and mine.alive and not context.waitingForShot,
		health = if mine then mine.health else 0,
		maxHealth = if mine then mine.maxHealth else 1,
		armor = if mine then mine.armor else 0,
		maxArmor = if mine then mine.maxArmor else 0,
		fuel = if mine then mine.fuel else 0,
		maxFuel = if mine then mine.maxFuel else 1,
		angle = context.angle,
		power = context.power,
		weaponId = context.weaponId,
		ammo = if mine then mine.ammo else {},
		rows = context.tankOrder :: any,
		meUserId = context.MyId(),
	})
end

local function bindHudHandlers()
	Loader.ArenaHudController:SetHandlers({
		hold = function(key: string, value: number)
			if key == "angle" or key == "power" or key == "move" then
				(context.held :: any)[key] = value
			end
		end,
		fire = ArenaInput.Fire,
		weapon = ArenaInput.SelectWeapon,
		leave = function()
			if not context.watching then
				LeaveMatch:Fire({})
				return
			end
			-- The lobby comes back behind the doors; TransitionController opens them on the Lobby state.
			Loader.TransitionController:Cover(function()
				StopWatching:Fire({})
			end)
		end,
	})
end

local function clearArena()
	-- Before Clear: TankViews.Reset walks the tank list that Clear empties, to drop each tank's FX hooks (and its model).
	TankViews.Reset()
	context.Clear()
	GroundView.Reset()
	AimGuide.Reset()
	ArenaCamera.Reset()
	refreshHud()
end

local function includesMe(tankData: { any }): boolean
	for _, row in tankData do
		if type(row) == "table" and row.userId == player.UserId then
			return true
		end
	end
	return false
end

-- The server's rock, column by column, checked before use; nil when it is missing or malformed.
local function readLand(raw: any, columns: number): Terrain.Land?
	if type(raw) ~= "table" or #raw ~= columns then
		return nil
	end
	for _, spans in raw do
		if type(spans) ~= "table" or #spans % 2 ~= 0 then
			return nil
		end
		for _, value in spans do
			if type(value) ~= "number" then
				return nil
			end
		end
	end
	return raw :: Terrain.Land
end

local function buildArena(data: { [string]: any })
	clearArena()
	local heightsData, originData, tankData = data.heights, data.origin, data.tanks
	if type(heightsData) ~= "table" or typeof(originData) ~= "Vector3" or type(tankData) ~= "table" then
		return
	end
	if not includesMe(tankData) and not context.watching then
		return
	end

	context.heights = heightsData
	local land = readLand(data.land, #heightsData)
	if land then
		Terrain.Attach(heightsData, land)
	end
	-- The camera was reset before this map's width was known, so it opens on the whole of it again.
	ArenaCamera.Reset()
	context.origin = originData
	ArenaScale.Set(originData, ArenaConfig.ViewScale)
	context.seed = if type(data.seed) == "number" then data.seed else 0
	local container = context.janitor:Add(Instance.new("Folder"), "Destroy") :: Folder
	container.Name = "ArenaView"
	container.Parent = Workspace
	context.folder = container

	GroundView.Build(container, context.seed)
	local screen = context.janitor:Add(UiTheme.Screen("ArenaMarkers", 5, true), "Destroy") :: ScreenGui
	context.markers = screen
	TankViews.Spawn(tankData, container, screen)
	AimGuide.Build(screen, container)

	local mine = context.tanks[player.UserId]
	if mine then
		context.angle, context.power = mine.angle, mine.power
	end
	context.weaponId = WeaponConfig.Default
	context.inArena = true
	refreshHud()
	-- A watcher arrives mid-match: the turn, field and scoreboard so far come once there is an arena to put them in.
	if context.watching then
		RequestWatchSync:Fire({})
	end
end

local function readFlight(samples: any, seconds: any, delay: any): Flight?
	if type(samples) ~= "table" or type(seconds) ~= "number" or #samples < 2 then
		return nil
	end
	for _, sample in samples do
		if type(sample) ~= "table" or type(sample[1]) ~= "number" or type(sample[2]) ~= "number" then
			return nil
		end
	end
	return { samples = samples, seconds = seconds, delay = if type(delay) == "number" then delay else 0 }
end

local function readFlights(data: { [string]: any }): { Flight }
	local flights = {}
	if type(data.projectiles) == "table" then
		for _, row in data.projectiles do
			local flight = if type(row) == "table" then readFlight(row.samples, row.flightSeconds, row.delay) else nil
			if flight then
				table.insert(flights, flight)
			end
		end
	end
	if #flights == 0 then
		local flight = readFlight(data.samples, data.flightSeconds, 0)
		if flight then
			table.insert(flights, flight)
		end
	end
	return flights
end

local function pointAt(samples: { { number } }, elapsed: number): Vector2
	local index = elapsed / Ballistics.SampleSeconds + 1
	local low = math.clamp(math.floor(index), 1, #samples)
	local high = math.clamp(low + 1, 1, #samples)
	local a, b = samples[low], samples[high]
	local t = math.clamp(index - low, 0, 1)
	return Vector2.new(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)
end

-- The camera follows the earliest projectile still moving, a little ahead along its path so the shell never trails
-- off the edge of the view; between launches it holds on the last one.
local function leadFocus(flights: { Flight }, elapsed: number): Vector2?
	for _, flight in flights do
		local t = elapsed - flight.delay
		if t >= 0 and t < flight.seconds then
			local at = pointAt(flight.samples, t)
			return at:Lerp(pointAt(flight.samples, t + SHELL_LEAD_SECONDS), SHELL_LEAD_SHARE)
		end
	end
	return nil
end

-- Runs on the shot clock the shells fly on, so the camera stays with them through hit-stop and slow motion.
local function followShot(flights: { Flight }, total: number, container: Folder, shotId: number)
	local start = FxArena.Clock()
	while context.folder == container and context.shotId == shotId and FxArena.Clock() - start < total do
		local focus = leadFocus(flights, FxArena.Clock() - start)
		if focus then
			context.shellFocus = focus
		end
		RunService.Heartbeat:Wait()
	end
	if context.shotId == shotId then
		context.shellFocus = nil
	end
end

local function animateShot(data: { [string]: any })
	local container = context.folder
	local flights = readFlights(data)
	if not container or #flights == 0 then
		return
	end

	context.shotActive = true
	context.shotsInFlight += 1
	context.waitingForShot = false
	-- A team turn's chain overlaps its shells; the camera moves on to each new one as it launches.
	context.shotId += 1
	if context.turn and context.turn.userId == data.userId and not context.IsTeamTurn() then
		context.turnSpent = true
	end
	local shooter = context.tanks[data.userId]
	if shooter then
		shooter.recoilAt = os.clock()
		if type(data.angle) == "number" then
			shooter.angle = data.angle
		end
	end
	local total = 0
	for _, flight in flights do
		total = math.max(total, flight.delay + flight.seconds)
	end
	task.spawn(followShot, flights, total, container, context.shotId)
end

local function keepUsableWeapon(ammo: any)
	if type(ammo) ~= "table" or ArenaArsenal.HasAmmo(context.weaponId, ammo) then
		return
	end
	context.weaponId = WeaponConfig.Default
end

local function onBlast(data: any)
	if type(data) ~= "table" or not context.folder then
		return
	end
	if data.final ~= false then
		context.shotsInFlight = math.max(0, context.shotsInFlight - 1)
		if context.shotsInFlight == 0 then
			context.shotActive = false
			context.shellFocus = nil
			context.shotId += 1
		end
	end
	if type(data.x) == "number" and type(data.y) == "number" then
		context.blastFocus = { at = Vector2.new(data.x, data.y), untilTime = os.clock() + BLAST_HOLD_SECONDS }
	end
	if type(data.first) == "number" and type(data.last) == "number" and type(data.slice) == "table" then
		for offset, height in data.slice do
			context.heights[data.first + offset - 1] = height
		end
		local land = readLand(data.land, #data.slice)
		if land then
			Terrain.PatchLand(context.heights, data.first, land)
		end
		GroundView.Dig(data.first, data.last)
	end
	if type(data.tanks) == "table" then
		for _, row in data.tanks do
			TankViews.Merge(row)
		end
	end
end

local function onTurn(data: any)
	if
		type(data) ~= "table"
		or type(data.userId) ~= "number"
		or type(data.startedAt) ~= "number"
		or type(data.duration) ~= "number"
	then
		return
	end
	context.shotActive = false
	context.shotsInFlight = 0
	context.waitingForShot = false
	context.turnSpent = false
	local ids: { number }? = nil
	if type(data.userIds) == "table" then
		local list: { number } = {}
		for _, userId in data.userIds do
			if type(userId) == "number" then
				table.insert(list, userId)
			end
		end
		ids = list
	end
	if data.turnNumber ~= context.turnNumber then
		table.clear(context.locked)
	end
	context.turnNumber = if type(data.turnNumber) == "number" then data.turnNumber else nil
	context.turn = {
		userId = data.userId,
		timer = { startedAt = data.startedAt, duration = data.duration },
		wind = if type(data.wind) == "number" then data.wind else 0,
		pregame = data.pregame == true,
		airdrop = data.airdrop == true,
		userIds = ids,
		team = if type(data.team) == "number" then data.team else nil,
	}
	if data.suddenDeath == true and not context.suddenDeath then
		context.suddenDeath = true
		local versus = Loader.VersusController
		if versus then
			versus:PlaySuddenDeath()
		end
	end
	local mine = context.MyTank()
	if context.InTurn(context.MyId()) and mine then
		context.angle, context.power = mine.angle, mine.power
	end
end

local function onRound(data: any)
	if type(data) ~= "table" or type(data.phase) ~= "string" then
		return
	end
	context.roundPhase = data.phase
	local watching = RoundView.IsWatching(data)
	local follow = if type(data.follow) == "number" then data.follow else nil
	-- Every state resend repeats the server's pick; only a new one moves a camera the watcher may have switched.
	if watching and (not context.watching or data.matchId ~= watchedMatchId or follow ~= sentFollow) then
		context.followUserId = follow
	end
	context.watching = watching
	watchedMatchId = if watching then data.matchId else nil
	sentFollow = if watching then follow else nil
	if data.phase == "Lobby" then
		context.followUserId = nil
	end
	if type(data.startedAt) == "number" and type(data.duration) == "number" then
		context.roundTimer = { startedAt = data.startedAt, duration = data.duration }
	end
	if data.phase == "Lobby" and context.inArena then
		clearArena()
		-- Back in the lobby, anything drawn there through the shared builders is full size again.
		ArenaScale.Set(ArenaScale.origin, 1)
	end
end

local function onRenderStep(dt: number)
	if not context.inArena then
		return
	end
	local markers = context.markers
	if markers then
		markers.Enabled = not context.stageCamera
	end
	ArenaInput.Step(dt)
	TankViews.Animate(dt)
	TankViews.UpdateOverlays()
	AimGuide.Update()
	refreshHud()
end

function ArenaController:Init() end

function ArenaController:Start()
	-- A paid Bot Takeover hands this player a teammate's tank mid-round: aim, HUD and camera follow it from now on.
	player:GetAttributeChangedSignal("ControlledTank"):Connect(function()
		local mine = context.MyTank()
		if context.inArena and mine then
			context.angle, context.power = mine.angle, mine.power
		end
		refreshHud()
	end)
	bindHudHandlers()

	ArenaState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		context.baseWeapons = data.baseWeapons == true
		-- Entering a match swaps the lobby for the arena behind the transition doors; a resync rebuilds in place.
		local entering = not context.inArena
			and type(data.tanks) == "table"
			and (includesMe(data.tanks) or context.watching)
		if not entering then
			buildArena(data)
			return
		end
		local doors = Loader.TransitionController
		doors:Cover(function()
			buildArena(data)
			-- The tanks are asked for first and on their own: queued behind the whole map's scenery, a skin not yet
			-- in the cache (the opponent's) was often still downloading when the doors opened, and popped in.
			local tanks = context.folder and context.folder:FindFirstChild("Tanks")
			local tanksLoaded = tanks == nil
			if tanks then
				task.spawn(function()
					pcall(function()
						ContentProvider:PreloadAsync({ tanks })
					end)
					tanksLoaded = true
				end)
			end
			local sceneryLoaded = false
			task.spawn(function()
				local scenery = Workspace:WaitForChild(SCENERY_FOLDER, TransitionConfig.MaxLoadSeconds)
				local arena = context.folder
				local loading: { Instance } = {}
				for _, folder in { scenery, arena } do
					if folder then
						table.insert(loading, folder)
					end
				end
				pcall(function()
					ContentProvider:PreloadAsync(loading)
				end)
				sceneryLoaded = true
			end)
			local function drawn(): boolean
				return tanksLoaded and sceneryLoaded and GroundView.IsDrawn()
			end
			doors:UncoverWhenDrawn(drawn)
			task.spawn(function()
				local deadline = os.clock() + DRAWN_WAIT_SECONDS
				while not drawn() and os.clock() < deadline do
					task.wait(0.1)
				end
				player:SetAttribute(ARENA_DRAWN_ATTRIBUTE, true)
			end)
		end)
	end)
	TurnState.OnClientEvent:Connect(onTurn)
	TankUpdate.OnClientEvent:Connect(function(data: any)
		TankViews.Merge(data)
		-- A new weapon hand can take away the selected weapon.
		if type(data) == "table" and data.userId == context.MyId() then
			keepUsableWeapon(data.ammo)
		end
	end)
	AimUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.userId ~= context.MyId() then
			TankViews.Merge(data)
		end
	end)
	ShotFired.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		animateShot(data)
		if data.userId == context.MyId() then
			TankViews.Merge({ userId = data.userId, ammo = data.ammo })
			keepUsableWeapon(data.ammo)
		end
	end)
	BlastResolved.OnClientEvent:Connect(onBlast)
	TeamLocks.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.locked) ~= "table" or data.turnNumber ~= context.turnNumber then
			return
		end
		table.clear(context.locked)
		for _, userId in data.locked do
			if type(userId) == "number" then
				context.locked[userId] = true
			end
		end
		if context.locked[context.MyId()] then
			context.waitingForShot = false
		end
	end)
	ShotResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.ok == true then
			return
		end
		context.waitingForShot = false
		local notifications = Loader.NotificationController
		if notifications then
			local reason = if type(data.reason) == "string" then SHOT_REFUSED_TEXT[data.reason] else nil
			notifications:Show(reason or SHOT_REFUSED_FALLBACK, "warn")
		end
	end)
	RoundState.OnClientEvent:Connect(onRound)
	ArsenalSnapshot.OnClientEvent:Connect(function(data: any)
		arsenalReceived = true
		ArenaArsenal.Apply(data)
	end)

	ArenaInput.Connect()
	-- Bound steps run before RenderStepped connections, so the camera is posed here and the effects shake bound
	-- after it (Fx/FxCamera, at Last) moves the final view instead of being overwritten.
	RunService:BindToRenderStep(CAMERA_BIND, Enum.RenderPriority.Camera.Value + 1, ArenaCamera.Update)
	RunService.RenderStepped:Connect(onRenderStep)

	RequestRoundState:Fire({})
	RequestArenaState:Fire({})
	PullRetry.Run(RequestArsenal, function(): boolean
		return arsenalReceived
	end, "ArenaController")
end

return ArenaController
