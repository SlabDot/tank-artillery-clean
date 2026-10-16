--!strict
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponSoundConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponSoundConfig")
local ServerRole = require("@game/ReplicatedStorage/Shared/Util/Match/ServerRole")

local ArenaScale = require("../Fx/ArenaScale")
local ArenaContext = require("../View/ArenaContext")
local FxArena = require("../Fx/FxArena")
local FxBits = require("../Fx/FxBits")
local FxBlasts = require("../Fx/FxBlasts")
local FxBursts = require("../Fx/FxBursts")
local FxCamera = require("../Fx/FxCamera")
local FxGhosts = require("../Fx/FxGhosts")
local FxHits = require("../Fx/FxHits")
local FxLabels = require("../Fx/FxLabels")
local FxMover = require("../Fx/FxMover")
local FxMuzzle = require("../Fx/FxMuzzle")
local FxQuality = require("../Fx/FxQuality")
local FxScorches = require("../Fx/FxScorches")
local FxShells = require("../Fx/FxShells")
local FxSound = require("../Fx/FxSound")
local FxTunnels = require("../Fx/FxTunnels")
local FxVfx = require("../Fx/FxVfx")
local FxWeaponKits = require("../Fx/FxWeaponKits")
local FxWeapons = require("../Fx/FxWeapons")
local FxWind = require("../Fx/FxWind")
local SceneryParts = require("../Fx/SceneryParts")
local SceneryView = require("../Fx/SceneryView")

local ArenaState = Packet("ArenaState")
local ShotFired = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local TankUpdate = Packet("TankUpdate")
local TurnState = Packet("TurnState")
local RoundState = Packet("RoundState")
local AdminPreview = Packet("AdminPreview")

local FX = SceneryConfig.Fx
local CAMERA = FX.Camera
local MAX_SAMPLES = 2000
-- A projectile starting this close to its shooter came out of the barrel, so it gets a muzzle flash.
local MUZZLE_REACH = 14
-- A weapon's models and effects download the first time they are shown, which left a shell invisible for half its
-- flight. Only what this match can show is fetched, in the background: every weapon in a tank's hand (the one the
-- player selects first) and every tank's explosion. Folders whose art is named by weapon id, in the order a shot
-- shows it; WeaponFx is small and shared, so it is fetched whole.
local WEAPON_ART = { "WeaponModels", "ShellFx", "ImpactFx" }
local SHARED_ART = "WeaponFx"
local EXPLOSION_ART = "ExplosionFx"
local AIRDROP_ART = "AirdropCrates"
local AIRDROP_JET = "WarthogRun"
local SOUNDS = WeaponSoundConfig
local NO_SOUND: WeaponSoundConfig.WeaponSound = {}

type Owner = "arena" | "range"
-- A stage the lobby's weapon range plays shots on: the same Fx, pointed at its own strip.
-- `timeScale` slows the stage's shots down (1 = real time).
export type Stage = { origin: Vector3, heights: { number }, tanks: { any }, parent: Instance?, timeScale: number? }

local ProjectileFxController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local lastStyle: FxArena.Style = FX.Weapons[FX.DefaultWeapon]
local lastImpactAt = 0
-- Bumped on every clear, so a caller holding an old stage id (and delayed blasts) can never draw into a newer one.
local stageId = 0
local owner: Owner? = nil

local playSound = FxSound.Play

local function soundOf(weaponId: any): WeaponSoundConfig.WeaponSound
	return if type(weaponId) == "string" then SOUNDS.Weapons[weaponId] or NO_SOUND else NO_SOUND
end

local function spotPosition(spot: FxArena.TankSpot?): Vector3?
	return if spot then FxArena.World(spot.x, spot.y, 0) else nil
end

local function readSamples(data: any): { { number } }?
	if type(data) ~= "table" or #data < 2 or #data > MAX_SAMPLES then
		return nil
	end
	for _, sample in data do
		if type(sample) ~= "table" or type(sample[1]) ~= "number" or type(sample[2]) ~= "number" then
			return nil
		end
	end
	return data
end

local function resetHelpers(folders: FxArena.Folders?)
	FxShells.Reset(folders and folders.shells)
	FxWeapons.Reset(folders and folders.blasts)
	FxGhosts.Reset(folders and folders.ghosts)
	FxBits.Reset(folders and folders.debris)
	FxBlasts.Reset(folders and folders.blasts)
	FxVfx.Reset(folders and folders.blasts)
	FxBursts.Reset(folders and folders.emitters)
	FxLabels.Reset(folders and folders.labels)
	FxScorches.Reset(folders and folders.scorches)
	FxTunnels.Reset(folders and folders.tunnels)
	FxWind.Build(folders and folders.wind)
end

local function clear()
	stageId += 1
	owner = nil
	janitor:Cleanup()
	FxCamera.Stop()
	FxMover.Discard()
	FxArena.active = false
	FxArena.folders = nil
	FxArena.wind = 0
	FxArena.slowUntil = 0
	FxArena.SetTimeScale(1)
	FxArena.lastShooter = 0
	FxArena.grassColor = FX.Debris.Colors[#FX.Debris.Colors]
	FxArena.scorches = true
	table.clear(FxArena.tankSpots)
	table.clear(FxArena.heights)
	table.clear(FxArena.explosionFor)
	resetHelpers(nil)
	lastStyle = FX.Weapons[FX.DefaultWeapon]
end

local art = { asked = {} :: { [string]: boolean }, queue = {} :: { { Instance } }, busy = false }

local function fetchArt()
	if art.busy then
		return
	end
	art.busy = true
	task.spawn(function()
		while #art.queue > 0 do
			local batch = table.remove(art.queue, 1) :: { Instance }
			pcall(function()
				ContentProvider:PreloadAsync(batch)
			end)
		end
		art.busy = false
	end)
end

-- Queues `key`'s art once; `first` puts it ahead of everything still waiting.
local function wantArt(key: string, pieces: () -> { Instance }, first: boolean?)
	if art.asked[key] then
		return
	end
	art.asked[key] = true
	local batch = pieces()
	if #batch > 0 then
		table.insert(art.queue, if first then 1 else #art.queue + 1, batch)
		fetchArt()
	end
end

local function assetFolder(name: string): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return assets and assets:FindFirstChild(name)
end

-- A weapon's own models (WeaponModels.<id> and its <id>_ parts), shell trail and impact effect.
local function wantWeaponArt(weaponId: string, first: boolean?)
	wantArt(weaponId, function(): { Instance }
		local batch = {}
		for _, name in WEAPON_ART do
			local folder = assetFolder(name)
			local items: { Instance } = if folder then folder:GetChildren() else {}
			for _, item in items do
				if item.Name == weaponId or string.sub(item.Name, 1, #weaponId + 1) == weaponId .. "_" then
					table.insert(batch, item)
				end
			end
		end
		return batch
	end, first)
end

local function wantExplosionArt(explosionId: any)
	if type(explosionId) ~= "string" then
		return
	end
	wantArt(EXPLOSION_ART .. "/" .. explosionId, function(): { Instance }
		local folder = assetFolder(EXPLOSION_ART)
		local found = folder and folder:FindFirstChild(explosionId)
		return if found then { found } else {}
	end)
end

-- The weapons every tank has from the start, the shared weapon effects, and the airdrop crates and their jet.
local function wantBaseArt()
	wantArt(SHARED_ART, function(): { Instance }
		local folder = assetFolder(SHARED_ART)
		return if folder then { folder } else {}
	end)
	wantArt(AIRDROP_ART, function(): { Instance }
		local crates, models = assetFolder(AIRDROP_ART), assetFolder("WeaponModels")
		local jet = models and models:FindFirstChild(AIRDROP_JET)
		local batch: { Instance } = {}
		for _, item in { crates, jet } do
			if item then
				table.insert(batch, item)
			end
		end
		return batch
	end)
	for id, weapon in WeaponConfig.Weapons do
		if weapon.ammo == nil then
			wantWeaponArt(id)
		end
	end
end

local function rememberTank(row: any)
	if type(row) ~= "table" or type(row.userId) ~= "number" or type(row.x) ~= "number" or type(row.y) ~= "number" then
		return
	end
	local previous = FxArena.tankSpots[row.userId]
	local alive = if type(row.alive) == "boolean" then row.alive else previous == nil or previous.alive
	if type(row.health) == "number" and row.health <= 0 then
		alive = false
	end
	FxArena.tankSpots[row.userId] = { x = row.x, y = row.y, alive = alive }
	if type(row.ammo) == "table" then
		for weaponId in row.ammo do
			if type(weaponId) == "string" then
				wantWeaponArt(weaponId)
			end
		end
	end
	local shooter = Players:GetPlayerByUserId(row.userId)
	wantExplosionArt(if shooter then shooter:GetAttribute("ExplosionId") else row.explosionId)
	-- Bots have no ExplosionId attribute to read, so their explosion travels on the tank row.
	if row.userId < 0 and type(row.explosionId) == "string" then
		FxArena.explosionFor[row.userId] = row.explosionId
	end
end

local function isParticipant(tankData: { any }): boolean
	if ArenaContext.watching then
		return true
	end
	for _, row in tankData do
		if type(row) == "table" and row.userId == player.UserId then
			return true
		end
	end
	return false
end

local function makeFolders(parent: Instance?): FxArena.Folders
	local root = Instance.new("Folder")
	root.Name = "ArenaFx"
	janitor:Add(root, "Destroy")
	local folders: FxArena.Folders = {
		root = root,
		shells = SceneryParts.Folder("Shells", root),
		ghosts = SceneryParts.Folder("Ghosts", root),
		debris = SceneryParts.Folder("Debris", root),
		blasts = SceneryParts.Folder("Blasts", root),
		emitters = SceneryParts.Folder("Emitters", root),
		labels = SceneryParts.Folder("Labels", root),
		scorches = SceneryParts.Folder("Scorches", root),
		tunnels = SceneryParts.Folder("Tunnels", root),
		wind = SceneryParts.Folder("Wind", root),
	}
	root.Parent = parent or Workspace
	return folders
end

local function buildFlash()
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui then
		janitor:Add(FxCamera.BuildFlash(playerGui), "Destroy")
	end
end

local function build(data: { [string]: any })
	local heightsData, originData, tankData = data.heights, data.origin, data.tanks
	local valid = type(heightsData) == "table" and typeof(originData) == "Vector3" and type(tankData) == "table"
	-- Someone else's match starting must not wipe the lobby range this player is watching.
	if not valid or not isParticipant(tankData) then
		if owner ~= "range" then
			clear()
		end
		return
	end
	clear()
	wantBaseArt()

	FxArena.origin = originData
	ArenaScale.Set(originData, ArenaConfig.ViewScale)
	FxArena.heights = table.clone(heightsData)
	FxArena.quality = FxQuality.Read()
	for _, row in tankData do
		rememberTank(row)
	end
	if type(data.wind) == "number" then
		FxArena.wind = data.wind
	end
	if type(data.seed) == "number" then
		local theme = SceneryConfig.MapForSeed(data.seed)
		FxArena.grassColor = theme.grass
		FxArena.scorches = theme.cap == nil
	end

	local folders = makeFolders()
	FxArena.folders = folders
	FxArena.active = true
	owner = "arena"
	resetHelpers(folders)
	FxMover.Flush()
	buildFlash()
end

local function fromBarrel(userId: number, samples: { { number } }): boolean
	local spot = FxArena.tankSpots[userId]
	local first, last = samples[1], samples[#samples]
	if not spot or (first[1] == last[1] and first[2] == last[2]) then
		return false
	end
	local dx, dy = first[1] - spot.x, first[2] - spot.y
	return dx * dx + dy * dy <= MUZZLE_REACH * MUZZLE_REACH
end

-- Rides the lead shell: up in pitch as it climbs, down as it falls. The clip fades in from its start, so only its
-- steady middle plays, wrapped round by hand.
local function flightWhistle(samples: { { number } }, flight: number, root: Folder)
	if flight < SOUNDS.ShellWhistleMinFlight or #samples < 2 then
		return
	end
	local loopFrom, loopTo = SOUNDS.ShellWhistleLoop[1], SOUNDS.ShellWhistleLoop[2]
	local low, high = SOUNDS.ShellWhistlePitch[1], SOUNDS.ShellWhistlePitch[2]
	local sound = FxSound.PlayFrom(SOUNDS.ShellWhistle, loopFrom)
	if not sound then
		return
	end
	local apexAt = 1
	for index, point in samples do
		if point[2] > samples[apexAt][2] then
			apexAt = index
		end
	end
	local apex, launchY, landY = samples[apexAt][2], samples[1][2], samples[#samples][2]
	local elapsed = 0
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt * FxArena.timeScale
		local folders = FxArena.folders
		if elapsed >= flight or not FxArena.active or not folders or folders.root ~= root then
			if connection then
				connection:Disconnect()
			end
			sound:Destroy()
			return
		end
		local index = math.clamp(math.floor(elapsed / flight * (#samples - 1)) + 1, 1, #samples)
		local base = if index < apexAt then launchY else landY
		local share = math.clamp((samples[index][2] - base) / math.max(apex - base, 1), 0, 1)
		sound.PlaybackSpeed = low + (high - low) * share
		if sound.TimePosition >= loopTo then
			sound.TimePosition = loopFrom
		end
	end)
end

local function launch(
	data: { [string]: any },
	row: any,
	style: FxArena.Style,
	lead: boolean,
	root: Folder,
	drop: { played: boolean }
)
	local samples = if type(row) == "table" then readSamples(row.samples) else nil
	if not samples or type(row.flightSeconds) ~= "number" or not FxArena.active or FxArena.folders == nil then
		return
	end
	if (FxArena.folders :: FxArena.Folders).root ~= root then
		return
	end
	local kind = if type(row.kind) == "string" then row.kind else nil
	local variant = if type(row.variant) == "number" then row.variant else nil
	local incoming = soundOf(data.weaponId).incoming
	local tip: Vector3? = nil
	if fromBarrel(data.userId, samples) then
		local muzzle = FxArena.muzzles[data.userId]
		tip = if muzzle then muzzle() else nil
		FxMuzzle.Fire(data.userId, samples, data.angle, style, tip)
		if lead then
			flightWhistle(samples, row.flightSeconds, root)
		end
	elseif incoming and not drop.played then
		drop.played = true
		playSound(incoming, FxArena.World(samples[1][1], samples[1][2], 0))
	end
	local level = if type(data.weaponLevel) == "number" then data.weaponLevel else nil
	local stars = if type(data.weaponStars) == "number" then data.weaponStars else nil
	FxShells.Launch(data.userId, samples, row.flightSeconds, style, kind, lead, data.weaponId, variant, tip, level, stars)
end

local function onShot(data: any)
	if not FxArena.active or type(data) ~= "table" or type(data.userId) ~= "number" then
		return
	end
	local folders = FxArena.folders
	if not folders then
		return
	end
	local rows = if type(data.projectiles) == "table" then data.projectiles else { data }
	local style = FxArena.StyleOf(data.weaponId)
	lastStyle = style
	FxArena.lastShooter = data.userId
	local sound = soundOf(data.weaponId)
	playSound(
		sound.fire or SOUNDS.DefaultFire,
		spotPosition(FxArena.tankSpots[data.userId]),
		{ VolumeScale = sound.volume, PlaybackSpeed = sound.firePitch }
	)
	local drop = { played = false }
	for index, row in rows do
		local delay = if type(row) == "table" and type(row.delay) == "number" then row.delay else 0
		if delay > 0 then
			task.delay(FxArena.Real(delay), launch, data, row, style, index == 1, folders.root, drop)
		else
			launch(data, row, style, index == 1, folders.root, drop)
		end
	end
end

local function applySlice(data: { [string]: any })
	local first, last, slice = data.first, data.last, data.slice
	if type(first) ~= "number" or type(last) ~= "number" or type(slice) ~= "table" then
		return
	end
	FxScorches.Wipe(first, last)
	for offset, height in slice do
		if type(height) == "number" then
			FxArena.heights[first + offset - 1] = height
		end
	end
	FxTunnels.Reclip()
end

local function hitstopFor(rows: { FxHits.HitRow }, direct: boolean): number
	local killed, big = false, direct
	for _, row in rows do
		killed = killed or row.lethal
		big = big or row.damage >= FX.Damage.Big
	end
	return if killed then CAMERA.KillHitstopSeconds elseif big then CAMERA.HitstopSeconds else 0
end

local function playImpact(data: { [string]: any }, where: Vector3, radius: number)
	local index = if type(data.index) == "number" then data.index else 1
	local first, final = index <= 1, data.final ~= false
	local now = os.clock()
	if not first and not final and now - lastImpactAt < SOUNDS.SubBlastGap then
		return
	end
	lastImpactAt = now

	local sound = soundOf(data.weaponId)
	local ratio = math.max(radius, 1) / SOUNDS.ReferenceRadius
	local volume = math.clamp(math.sqrt(ratio), SOUNDS.RadiusVolumeMin, SOUNDS.RadiusVolumeMax)
		* (sound.volume or 1)
		* (if first or final then 1 else SOUNDS.SubBlastVolume)
	local pitch = math.clamp(ratio ^ -0.25, SOUNDS.RadiusPitchMin, SOUNDS.RadiusPitchMax) * (sound.impactPitch or 1)
	playSound(sound.impact or SOUNDS.DefaultImpact, where, { VolumeScale = volume, PlaybackSpeed = pitch })
	if first and sound.layer then
		playSound(sound.layer, where, { VolumeScale = sound.volume })
	end
end

-- A weapon with its own impact art leads with it; the generic explosion shrinks to an accent. So does a blast that
-- kills, since the killer's death explosion goes off on the same spot a moment later.
local function explosionAccent(weaponId: any, killing: boolean): number
	if killing then
		return FX.Blast.OwnFxAccent
	end
	if weaponId == WeaponConfig.Default then
		return 1
	end
	local own = FxWeaponKits.For(weaponId) ~= nil or FxVfx.HasImpact(weaponId)
	return if own then FX.Blast.OwnFxAccent else 1
end

local function playTankHit(rows: { FxHits.HitRow })
	local worst: FxHits.HitRow? = nil
	for _, row in rows do
		if row.lethal then
			playSound(SOUNDS.TankKill, spotPosition(row.spot))
			return
		end
		if row.damage > 0 and (not worst or row.damage > worst.damage) then
			worst = row
		end
	end
	if worst then
		playSound(SOUNDS.TankHit, spotPosition(worst.spot))
	end
end

local function addCombo(rows: { FxHits.HitRow }, perfect: FxArena.TankSpot?)
	local combo = Loader.ComboController
	if owner ~= "arena" or not combo then
		return
	end
	local enemies = 0
	for _, row in rows do
		if row.userId ~= FxArena.lastShooter and row.damage > 0 then
			enemies += 1
		end
	end
	combo:Add(enemies, if perfect then FxHits.PerfectPosition(perfect) else nil)
end

local function onBlast(data: any)
	if not FxArena.active or type(data) ~= "table" then
		return
	end
	local x, y, radius = data.x, data.y, data.radius
	if type(x) ~= "number" or type(y) ~= "number" or type(radius) ~= "number" then
		return
	end
	-- A team turn's chain overlaps its shells, so each blast names its own shooter; a shot's first blast starts its
	-- combo count.
	if type(data.userId) == "number" then
		FxArena.lastShooter = data.userId
		if data.index == 1 then
			local combo = Loader.ComboController
			if owner == "arena" and combo then
				combo:Reset(data.userId)
			end
			FxHits.NewShot()
		end
	end

	local rows, hitIds, direct, perfect = FxHits.Read(data.hits, x, y)
	-- A cone's x, y is the shooter's muzzle, so a radius check around it would call the shooter's own neighbours close.
	local closeSpots = if data.shape == "Cone" then {} else FxHits.CloseCalls(x, y, radius, hitIds)
	applySlice(data)
	if type(data.tanks) == "table" then
		for _, row in data.tanks do
			rememberTank(row)
		end
	end

	local hitstop = hitstopFor(rows, direct)
	if hitstop > 0 then
		FxArena.slowUntil = os.clock() + hitstop + CAMERA.SlowMoSeconds
	end
	local crater = if type(data.crater) == "number" then data.crater else radius
	local style = if type(data.weaponId) == "string" then FxArena.StyleOf(data.weaponId) else lastStyle
	local mound = data.mound == true
	local quiet = FxWeapons.Quiet(data)
	local drawn = radius * FX.Blast.VisualScale
	if not quiet then
		local killing = false
		for _, row in rows do
			killing = killing or row.lethal
		end
		FxBlasts.Blast(x, y, drawn, crater, style, hitstop, mound, explosionAccent(data.weaponId, killing))
		FxVfx.Impact(data.weaponId, FxArena.World(x, y, 0), drawn, hitstop)
	end
	FxWeapons.Blast(data, style)
	if FxArena.scorches and not mound and not quiet and crater > 0 and radius > 0 then
		FxScorches.Lay(x, crater)
	end
	FxCamera.Shake(radius * CAMERA.ShakePerRadius * (if hitstop > 0 then CAMERA.ShakeBigBonus else 1))
	-- Radius 0 is a marker or a harmless hint blast (or a fizzle): nothing went bang.
	if radius > 0 then
		playImpact(data, FxArena.World(x, y, 0), radius)
	end
	playTankHit(rows)

	if hitstop > 0 then
		task.delay(hitstop, FxHits.Feedback, x, y, rows, closeSpots, direct, drawn, perfect)
		task.delay(hitstop, addCombo, rows, perfect)
	else
		FxHits.Feedback(x, y, rows, closeSpots, direct, drawn, perfect)
		addCombo(rows, perfect)
	end
end

-- The perfect-shot moment on the nearest opponent (or the player's own tank when alone), for the /perfect preview.
local function previewPerfect()
	local mine = FxArena.tankSpots[player.UserId]
	local target: FxArena.TankSpot? = nil
	local best = math.huge
	for userId, spot in FxArena.tankSpots do
		if userId ~= player.UserId and spot.alive then
			local gap = if mine then math.abs(spot.x - mine.x) else 0
			if gap < best then
				best, target = gap, spot
			end
		end
	end
	local chosen = target or mine
	if chosen then
		FxHits.PreviewPerfect(chosen)
	end
end

local function onTurn(data: any)
	if type(data) ~= "table" or type(data.wind) ~= "number" or not FxArena.active then
		return
	end
	FxArena.wind = data.wind
	FxWind.Resize()
end

local function onHeartbeat(dt: number)
	if not FxArena.active then
		return
	end
	SceneryView.Update(FxArena.origin)
	wantWeaponArt(ArenaContext.weaponId, true)
	FxShells.Step()
	FxBits.Step(dt)
	FxWind.Step(dt)
	FxMover.Flush()
	FxGhosts.Step(dt)
	FxScorches.Step(dt)
end

local function fromArena<T...>(handler: (T...) -> ()): (T...) -> ()
	return function(...)
		if owner == "arena" then
			handler(...)
		end
	end
end

-- Points the Fx at a stage of the caller's own (the lobby weapon range) and returns its id. The arena taking over,
-- or another BeginStage, ends it; calls with a stale id are ignored.
function ProjectileFxController:BeginStage(stage: Stage): number
	clear()
	FxArena.SetTimeScale(stage.timeScale or 1)
	FxArena.origin = stage.origin
	ArenaScale.Set(stage.origin, 1)
	FxArena.heights = table.clone(stage.heights)
	FxArena.quality = FxQuality.Read()
	for _, row in stage.tanks do
		rememberTank(row)
	end
	local folders = makeFolders(stage.parent)
	FxArena.folders = folders
	FxArena.active = true
	owner = "range"
	resetHelpers(folders)
	FxMover.Flush()
	return stageId
end

function ProjectileFxController:IsStage(id: number): boolean
	return id == stageId and owner == "range"
end

-- `data` is a ShotFired payload.
function ProjectileFxController:PlayShot(id: number, data: any)
	if self:IsStage(id) then
		onShot(data)
	end
end

-- `data` is a BlastResolved payload.
function ProjectileFxController:PlayBlast(id: number, data: any)
	if self:IsStage(id) then
		onBlast(data)
	end
end

-- Plays `killerId`'s explosion style over tank `userId` on its own, as the Explosions preview shows it.
function ProjectileFxController:PlayStyleBurst(id: number, userId: number, killerId: number)
	local spot = FxArena.tankSpots[userId]
	if self:IsStage(id) and spot then
		FxBlasts.StyleBurst(spot, killerId)
	end
end

function ProjectileFxController:UpdateTank(id: number, row: any)
	if self:IsStage(id) then
		rememberTank(row)
	end
end

function ProjectileFxController:EndStage(id: number)
	if self:IsStage(id) then
		clear()
	end
end

function ProjectileFxController:Init() end

function ProjectileFxController:Start()
	if ServerRole.IsMatchServer() then
		wantBaseArt()
	end
	ArenaState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			build(data)
		end
	end)
	ShotFired.OnClientEvent:Connect(fromArena(onShot))
	BlastResolved.OnClientEvent:Connect(fromArena(onBlast))
	TankUpdate.OnClientEvent:Connect(fromArena(rememberTank))
	TurnState.OnClientEvent:Connect(fromArena(onTurn))
	AdminPreview.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.kind == "perfect" and FxArena.active then
			previewPerfect()
		end
	end)
	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.phase == "Lobby" and owner == "arena" then
			clear()
		end
	end)
	RunService.Heartbeat:Connect(onHeartbeat)
end

return ProjectileFxController
