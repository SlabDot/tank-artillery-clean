--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)

local ArenaFx = script.Parent:WaitForChild("Fx")
local FxArena = require(ArenaFx.FxArena)
local FxBits = require(ArenaFx.FxBits)
local FxBlasts = require(ArenaFx.FxBlasts)
local FxBursts = require(ArenaFx.FxBursts)
local FxCamera = require(ArenaFx.FxCamera)
local FxGhosts = require(ArenaFx.FxGhosts)
local FxHits = require(ArenaFx.FxHits)
local FxLabels = require(ArenaFx.FxLabels)
local FxMover = require(ArenaFx.FxMover)
local FxMuzzle = require(ArenaFx.FxMuzzle)
local FxQuality = require(ArenaFx.FxQuality)
local FxScorches = require(ArenaFx.FxScorches)
local FxShells = require(ArenaFx.FxShells)
local FxVfx = require(ArenaFx.FxVfx)
local FxWeapons = require(ArenaFx.FxWeapons)
local FxWind = require(ArenaFx.FxWind)
local SceneryParts = require(ArenaFx.SceneryParts)
local SceneryView = require(ArenaFx.SceneryView)

local ArenaState = Packet("ArenaState")
local ShotFired = Packet("ShotFired")
local BlastResolved = Packet("BlastResolved")
local TankUpdate = Packet("TankUpdate")
local TurnState = Packet("TurnState")
local RoundState = Packet("RoundState")

local FX = SceneryConfig.Fx
local CAMERA = FX.Camera
local MAX_SAMPLES = 2000
-- A projectile starting this close to its shooter came out of the barrel, so it gets a muzzle flash.
local MUZZLE_REACH = 14

local ProjectileFxController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local lastStyle: FxArena.Style = FX.Weapons[FX.DefaultWeapon]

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
	FxWind.Build(folders and folders.wind)
end

local function clear()
	janitor:Cleanup()
	FxCamera.Stop()
	FxMover.Discard()
	FxArena.active = false
	FxArena.folders = nil
	FxArena.wind = 0
	FxArena.slowUntil = 0
	FxArena.lastShooter = 0
	FxArena.grassColor = FX.Debris.Colors[#FX.Debris.Colors]
	FxArena.scorches = true
	table.clear(FxArena.tankSpots)
	table.clear(FxArena.heights)
	resetHelpers(nil)
	lastStyle = FX.Weapons[FX.DefaultWeapon]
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
end

local function isParticipant(tankData: { any }): boolean
	for _, row in tankData do
		if type(row) == "table" and row.userId == player.UserId then
			return true
		end
	end
	return false
end

local function makeFolders(): FxArena.Folders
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
		wind = SceneryParts.Folder("Wind", root),
	}
	root.Parent = Workspace
	return folders
end

local function buildFlash()
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui then
		janitor:Add(FxCamera.BuildFlash(playerGui), "Destroy")
	end
end

local function build(data: { [string]: any })
	clear()
	local heightsData, originData, tankData = data.heights, data.origin, data.tanks
	if type(heightsData) ~= "table" or typeof(originData) ~= "Vector3" or type(tankData) ~= "table" then
		return
	end
	if not isParticipant(tankData) then
		return
	end

	FxArena.origin = originData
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

local function launch(data: { [string]: any }, row: any, style: FxArena.Style, lead: boolean, root: Folder)
	local samples = if type(row) == "table" then readSamples(row.samples) else nil
	if not samples or type(row.flightSeconds) ~= "number" or not FxArena.active or FxArena.folders == nil then
		return
	end
	if (FxArena.folders :: FxArena.Folders).root ~= root then
		return
	end
	local kind = if type(row.kind) == "string" then row.kind else nil
	if fromBarrel(data.userId, samples) then
		FxMuzzle.Fire(data.userId, samples, data.angle, style)
	end
	FxShells.Launch(data.userId, samples, row.flightSeconds, style, kind, lead, data.weaponId)
	FxWeapons.Launch(data.weaponId, samples, style)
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
	Sfx.Play("Tank_Shot")
	for index, row in rows do
		local delay = if type(row) == "table" and type(row.delay) == "number" then row.delay else 0
		if delay > 0 then
			task.delay(delay, launch, data, row, style, index == 1, folders.root)
		else
			launch(data, row, style, index == 1, folders.root)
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
end

local function hitstopFor(rows: { FxHits.HitRow }, direct: boolean): number
	local killed, big = false, direct
	for _, row in rows do
		killed = killed or row.lethal
		big = big or row.damage >= FX.Damage.Big
	end
	return if killed then CAMERA.KillHitstopSeconds elseif big then CAMERA.HitstopSeconds else 0
end

local function onBlast(data: any)
	if not FxArena.active or type(data) ~= "table" then
		return
	end
	local x, y, radius = data.x, data.y, data.radius
	if type(x) ~= "number" or type(y) ~= "number" or type(radius) ~= "number" then
		return
	end

	local rows, hitIds, direct = FxHits.Read(data.hits, x, y)
	local closeSpots = FxHits.CloseCalls(x, y, radius, hitIds)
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
	FxBlasts.Blast(x, y, radius, crater, style, hitstop)
	FxWeapons.Blast(data, style)
	FxVfx.Impact(data.weaponId, FxArena.World(x, y, 0), radius, hitstop)
	if FxArena.scorches then
		FxScorches.Lay(x, crater)
	end
	FxCamera.Shake(radius * CAMERA.ShakePerRadius * (if hitstop > 0 then CAMERA.ShakeBigBonus else 1))
	Sfx.Play("Explosion")
	for _, row in rows do
		if row.lethal then
			Sfx.Play("Tank_Kill")
			break
		end
	end

	if hitstop > 0 then
		task.delay(hitstop, FxHits.Feedback, x, y, rows, closeSpots, direct)
	else
		FxHits.Feedback(x, y, rows, closeSpots, direct)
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
	FxShells.Step()
	FxBits.Step(dt)
	FxWind.Step(dt)
	FxMover.Flush()
	FxGhosts.Step(dt)
	FxScorches.Step(dt)
end

function ProjectileFxController:Init() end

function ProjectileFxController:Start()
	ArenaState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			build(data)
		end
	end)
	ShotFired.OnClientEvent:Connect(onShot)
	BlastResolved.OnClientEvent:Connect(onBlast)
	TankUpdate.OnClientEvent:Connect(rememberTank)
	TurnState.OnClientEvent:Connect(onTurn)
	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.phase == "Lobby" and FxArena.active then
			clear()
		end
	end)
	RunService.Heartbeat:Connect(onHeartbeat)
end

return ProjectileFxController
