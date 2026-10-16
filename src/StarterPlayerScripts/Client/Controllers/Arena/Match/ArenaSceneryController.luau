--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")

local ArenaScale = require("../Fx/ArenaScale")
local FxMover = require("../Fx/FxMover")
local FxQuality = require("../Fx/FxQuality")
local SceneryAnimals = require("../Fx/SceneryAnimals")
local ArenaContext = require("../View/ArenaContext")
local SceneryBackdrop = require("../Fx/SceneryBackdrop")
local SceneryBounds = require("../Fx/SceneryBounds")
local SceneryClouds = require("../Fx/SceneryClouds")
local SceneryContext = require("../Fx/SceneryContext")
local SceneryCritters = require("../Fx/SceneryCritters")
local SceneryDecor = require("../Fx/SceneryDecor")
local SceneryLighting = require("../Fx/SceneryLighting")
local SceneryRidges = require("../Fx/SceneryRidges")
local ScenerySky = require("../Fx/ScenerySky")
local SceneryTitle = require("../Fx/SceneryTitle")
local SceneryUnderground = require("../Fx/SceneryUnderground")
local SceneryView = require("../Fx/SceneryView")
local UiFocus = require("../../Core/Ui/UiFocus")

local ArenaState = Packet("ArenaState")
local BlastResolved = Packet("BlastResolved")
local TurnState = Packet("TurnState")
local RoundState = Packet("RoundState")

local SCENERY = SceneryConfig.Scenery
local TICK_SECONDS = 1 / SCENERY.AnimateRate

local ArenaSceneryController = {}

local player = Players.LocalPlayer
local janitor = Janitor.new()
local origin = Vector3.zero
local heights: Terrain.Heights = {}
local driftDirection = 1
local driftBoost = 1
local clock = 0
local sinceTick = 0
local built = false
local titledSeed: number? = nil
local pendingTitle: SceneryConfig.Theme? = nil
local active = false
local matchLabel: string? = nil

local function animate(dt: number)
	clock += dt
	SceneryView.Update(origin)
	local drift = driftDirection * driftBoost
	ScenerySky.Step(clock)
	SceneryClouds.Step(dt, drift)
	SceneryCritters.Step(clock, dt, drift)
	SceneryBackdrop.Step(clock, dt, drift)
	SceneryUnderground.Step(clock)
	FxMover.Flush()
end

-- Where each tank was drawn last frame, so a moving one knocks animals aside.
local tankX: { [number]: number } = {}

local function bumpAnimals()
	for _, tank in ArenaContext.tankOrder do
		local x = tank.displayX
		local last = tankX[tank.userId]
		tankX[tank.userId] = x
		if last and tank.alive and math.abs(x - last) > 0 then
			SceneryAnimals.Bump(x, TankConfig.BodySize.X / 2, x - last)
		end
	end
end

local function onHeartbeat(dt: number)
	ScenerySky.FollowCamera()
	bumpAnimals()
	if SceneryAnimals.Step(dt) then
		FxMover.Flush()
	end
	sinceTick += dt
	if sinceTick < TICK_SECONDS then
		return
	end
	animate(sinceTick)
	sinceTick = 0
end

-- Held back until the match is live and the start splash and first weapon roll are gone, so it is not hidden
-- behind them.
local function showTitle()
	UiFocus.WhenClear(function()
		local theme = pendingTitle
		if theme and built and active then
			pendingTitle = nil
			SceneryTitle.Show(theme, janitor, matchLabel)
		end
	end)
end

local function clear()
	janitor:Cleanup()
	FxMover.Discard()
	ScenerySky.Clear()
	SceneryClouds.Clear()
	SceneryCritters.Clear()
	SceneryDecor.Clear()
	SceneryAnimals.Clear()
	table.clear(tankX)
	SceneryBackdrop.Clear()
	SceneryUnderground.Clear()
	table.clear(heights)
	clock = 0
	sinceTick = 0
	built = false
	pendingTitle = nil
end

local function isParticipant(tankData: any): boolean
	if type(tankData) ~= "table" then
		return false
	end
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

local function tankColumns(tankData: any): { number }
	local list = {}
	for _, row in tankData do
		if type(row) == "table" and type(row.x) == "number" then
			table.insert(list, row.x)
		end
	end
	return list
end

local function build(data: { [string]: any })
	clear()
	local heightsData, originData = data.heights, data.origin
	if type(heightsData) ~= "table" or typeof(originData) ~= "Vector3" or not isParticipant(data.tanks) then
		return
	end

	origin = originData
	ArenaScale.Set(originData, ArenaConfig.ViewScale)
	heights = table.clone(heightsData)
	local seed = if type(data.seed) == "number" then data.seed else 0
	local theme = SceneryConfig.MapForSeed(seed)

	local root = Instance.new("Folder")
	root.Name = "ArenaScenery"
	janitor:Add(root, "Destroy")

	local width = Terrain.Width(heights)
	local context: SceneryContext.Context = {
		origin = origin,
		width = width,
		theme = theme,
		rng = Random.new(seed),
		quality = FxQuality.Read(),
		root = root,
	}
	SceneryLighting.Apply(theme, context.quality, janitor)
	ScenerySky.Build(context)
	SceneryBackdrop.Build(context, heights)
	SceneryRidges.Build(context)
	if theme.clouds then
		SceneryClouds.Build(context)
	end
	if theme.critters then
		SceneryCritters.Build(context)
	end
	SceneryBounds.Build(context)
	SceneryDecor.Build(context, heights)
	SceneryUnderground.Build(context)
	SceneryAnimals.Build(context, heights, tankColumns(data.tanks), seed)
	-- Parenting the finished tree once avoids a render/physics update for every part as it is built.
	root.Parent = Workspace

	ScenerySky.FollowCamera()
	animate(0)
	janitor:Add(RunService.Heartbeat:Connect(onHeartbeat))
	built = true
	-- A mid-match resync resends ArenaState; only a new arena earns the title again.
	if titledSeed ~= seed then
		titledSeed = seed
		pendingTitle = theme
		if active then
			showTitle()
		end
	end
end

local function onBlast(data: any)
	if not built or type(data) ~= "table" then
		return
	end
	local first, last, slice = data.first, data.last, data.slice
	if type(first) ~= "number" or type(last) ~= "number" or type(slice) ~= "table" then
		return
	end
	for offset, height in slice do
		if type(height) == "number" then
			heights[first + offset - 1] = height
		end
	end
	SceneryDecor.Prune(first, last)
	SceneryBackdrop.Settle(heights)
	-- A cone's x, y is the shooter's muzzle and a mound only piles dirt; neither should fling anything.
	local flings = data.shape ~= "Cone" and not data.mound
	if flings and type(data.x) == "number" and type(data.y) == "number" and type(data.radius) == "number" then
		SceneryAnimals.Blast(data.x, data.y, data.radius)
	end
	SceneryAnimals.Settle()
end

local function onTurn(data: any)
	if type(data) ~= "table" or type(data.wind) ~= "number" then
		return
	end
	if data.wind ~= 0 then
		driftDirection = if data.wind > 0 then 1 else -1
	end
	driftBoost = 1 + SCENERY.Clouds.WindInfluence * math.min(1, math.abs(data.wind) / ArenaConfig.WindMax)
end

function ArenaSceneryController:Init() end

function ArenaSceneryController:Start()
	ArenaState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		-- A new arena's sky and lighting would show in the lobby, so they wait for the transition doors.
		if built or not isParticipant(data.tanks) then
			build(data)
			return
		end
		Loader.TransitionController:Cover(function()
			build(data)
		end)
	end)
	BlastResolved.OnClientEvent:Connect(onBlast)
	TurnState.OnClientEvent:Connect(onTurn)
	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		local wasActive = active
		active = data.phase == "Active"
		matchLabel = if type(data.mode) == "string" then RoundView.ModeLabel(data, Players.LocalPlayer.UserId) else nil
		-- The first match skips the title: its lesson waited behind it, and a new player has enough to take in.
		if data.practice == "First" then
			pendingTitle = nil
		end
		if active and not wasActive and pendingTitle then
			showTitle()
		end
		if data.phase == "Lobby" and built then
			clear()
		end
	end)
end

return ArenaSceneryController
