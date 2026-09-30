--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)

local HideEnter = Packet("HideEnter")
local HideExit = Packet("HideExit")
local HidePeek = Packet("HidePeek")
local HideState = Packet("HideState")
local RequestHideState = Packet("RequestHideState")

local SPOT_TAG = "JoeHidingSpot"
-- Matches CraftedItemService: the client fires on its own frame, so the server's copy of the
-- character is a little behind where the player saw themselves.
local REACH_SLACK = 4

type Spot = {
	id: string,
	model: Model,
	enter: BasePart,
	exit: BasePart,
	capacity: number,
	peekAllowed: boolean,
}

type Occupancy = {
	spot: Spot,
	seen: boolean,
	peeking: boolean,
	janitor: any,
}

local HidingService = {}

local log = Log.new("HidingService")
local spots: { [string]: Spot } = {}
local occupants: { [string]: { Player } } = {}
local hiding: { [Player]: Occupancy } = {}
local lastLeft: { [Player]: number } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function pushState(player: Player)
	local entry = hiding[player]
	if not player.Parent then
		return
	end
	HideState:FireClient(player, {
		uid = if entry then entry.spot.id else nil,
		seen = entry ~= nil and entry.seen,
		peeking = entry ~= nil and entry.peeking,
		peekAllowed = entry ~= nil and entry.spot.peekAllowed,
	})
end

local function readSpot(model: Instance): Spot?
	if not model:IsA("Model") then
		return nil
	end
	local id = model:GetAttribute("SpotId")
	local enter = model:FindFirstChild("EnterPoint")
	local exit = model:FindFirstChild("ExitPoint")
	if type(id) ~= "string" or id == "" then
		log:Warn("%s has no SpotId; ignored", model:GetFullName())
		return nil
	end
	if not (enter and enter:IsA("BasePart") and exit and exit:IsA("BasePart")) then
		log:Warn("hiding spot '%s' needs EnterPoint and ExitPoint parts; ignored", id)
		return nil
	end

	local capacity = model:GetAttribute("Capacity")
	return {
		id = id,
		model = model,
		enter = enter,
		exit = exit,
		capacity = if type(capacity) == "number" then math.max(1, capacity) else 1,
		peekAllowed = model:GetAttribute("PeekAllowed") == true,
	}
end

-- The house is rebuilt per round, so the spot table is too.
local function indexSpots()
	table.clear(spots)
	table.clear(occupants)
	for _, model in Maps.Tagged(SPOT_TAG) do
		local spot = readSpot(model)
		if spot then
			if spots[spot.id] then
				log:Warn("duplicate SpotId '%s'; the later one is ignored", spot.id)
			else
				spots[spot.id] = spot
				occupants[spot.id] = {}
			end
		end
	end
	log:Info("indexed %d hiding spots", #Maps.Tagged(SPOT_TAG))
end

-- Watching a player climb into a wardrobe and then losing them is the one thing that would make
-- Joe look stupid, so an entry he had eyes on stays targetable: he walks over and opens it.
local function joeSawEntry(spot: Spot, character: Model): boolean
	local JoeService = Loader.JoeService
	local joe = JoeService and JoeService:Model()
	if not joe or not JoeService:IsHunting() then
		return false
	end

	local joeRoot = joe:FindFirstChild("HumanoidRootPart")
	if not (joeRoot and joeRoot:IsA("BasePart")) then
		return false
	end

	local delta = spot.enter.Position - joeRoot.Position
	if delta.Magnitude > JoeConfig.Hiding.SeenRadius then
		return false
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { joe, character, spot.model }
	return Workspace:Raycast(joeRoot.Position, delta, params) == nil
end

local function seat(player: Player, part: BasePart, anchored: boolean)
	local character = player.Character
	local root = rootOf(player)
	if not character or not root then
		return
	end
	character:PivotTo(part.CFrame)
	root.Anchored = anchored
end

function HidingService:IsHidden(player: Player): boolean
	return hiding[player] ~= nil
end

-- What perception asks: hidden, not watched in, and not leaning out.
function HidingService:IsConcealed(player: Player): boolean
	local entry = hiding[player]
	if not entry then
		return false
	end
	if entry.seen then
		return false
	end
	return not (entry.peeking and JoeConfig.Hiding.PeekExposes)
end

function HidingService:SpotOf(player: Player): string?
	local entry = hiding[player]
	return if entry then entry.spot.id else nil
end

function HidingService:Occupants(spotId: string): { Player }
	return occupants[spotId] or {}
end

-- Joe's search asks for the spots worth opening around a point.
function HidingService:SpotsNear(position: Vector3, radius: number): { string }
	local near: { string } = {}
	for id, spot in spots do
		if (spot.enter.Position - position).Magnitude <= radius then
			table.insert(near, id)
		end
	end
	return near
end

function HidingService:NearestSpot(position: Vector3, maxDistance: number): string?
	local bestId: string? = nil
	local best = maxDistance
	for id, spot in spots do
		local distance = (spot.enter.Position - position).Magnitude
		if distance <= best then
			best, bestId = distance, id
		end
	end
	return bestId
end

function HidingService:Leave(player: Player, reason: string?): boolean
	local entry = hiding[player]
	if not entry then
		return false
	end

	hiding[player] = nil
	entry.janitor:Destroy()
	lastLeft[player] = os.clock()

	local list = occupants[entry.spot.id]
	if list then
		local index = table.find(list, player)
		if index then
			table.remove(list, index)
		end
	end

	seat(player, entry.spot.exit, false)
	pushState(player)
	GameEvents.PlayerHidden:Fire(player, entry.spot.id, false)
	log:Debug("%s left %s (%s)", player.Name, entry.spot.id, reason or "self")
	return true
end

function HidingService:Enter(player: Player, spotId: string, force: boolean?): boolean
	local RoundService = Loader.RoundService
	if not force and not (RoundService and RoundService:IsInRound(player)) then
		return false
	end
	if hiding[player] then
		return false
	end

	local left = lastLeft[player]
	if left and os.clock() - left < JoeConfig.Hiding.ReEnterCooldown then
		return false
	end

	local spot = spots[spotId]
	if not spot then
		return false
	end

	local list = occupants[spotId]
	if not list or #list >= spot.capacity then
		return false
	end

	local character = player.Character
	local root = rootOf(player)
	if not character or not root then
		return false
	end
	if (root.Position - spot.enter.Position).Magnitude > GameConfig.Interaction.Reach + REACH_SLACK then
		return false
	end

	local janitor = Janitor.new()
	janitor:Add(player.CharacterRemoving:Connect(function()
		self:Leave(player, "Respawned")
	end), "Disconnect")

	local entry: Occupancy = {
		spot = spot,
		seen = joeSawEntry(spot, character),
		peeking = false,
		janitor = janitor,
	}
	hiding[player] = entry
	table.insert(list, player)

	seat(player, spot.enter, true)
	pushState(player)
	GameEvents.PlayerHidden:Fire(player, spot.id, true)
	log:Debug("%s entered %s (seen=%s)", player.Name, spot.id, tostring(entry.seen))
	return true
end

-- Joe opened the spot: everyone inside is out, and out in the open.
function HidingService:Reveal(spotId: string, reason: string?): { Player }
	local list = occupants[spotId]
	if not list then
		return {}
	end

	local revealed: { Player } = {}
	for _, player in table.clone(list) do
		table.insert(revealed, player)
		local entry = hiding[player]
		if entry then
			entry.seen = true
		end
		self:Leave(player, reason or "Revealed")
	end
	return revealed
end

function HidingService:SetPeeking(player: Player, peeking: boolean)
	local entry = hiding[player]
	if not entry or entry.peeking == peeking then
		return
	end
	if peeking and not entry.spot.peekAllowed then
		return
	end
	entry.peeking = peeking
	pushState(player)
end

function HidingService:Init() end

function HidingService:Start()
	indexSpots()
	GameEvents.RoundStarted:Connect(indexSpots)
	GameEvents.RoundEnded:Connect(function()
		for player in hiding do
			self:Leave(player, "RoundEnded")
		end
		table.clear(spots)
		table.clear(occupants)
		table.clear(lastLeft)
	end)

	GameEvents.PlayerCaught:Connect(function(player)
		self:Leave(player, "Caught")
	end)

	GameEvents.PlayerGrabbed:Connect(function(player)
		self:Leave(player, "Caught")
	end)

	HideEnter.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.uid) ~= "string" then
			return
		end
		self:Enter(player, data.uid)
	end)

	HideExit.OnServerEvent:Connect(function(player: Player)
		self:Leave(player)
	end)

	HidePeek.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" then
			return
		end
		self:SetPeeking(player, data.peeking == true)
	end)

	PacketGuard.connect(RequestHideState, "RequestHideState", 1, function(player)
		pushState(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		local entry = hiding[player]
		if entry then
			entry.janitor:Destroy()
			local list = occupants[entry.spot.id]
			local index = list and table.find(list, player)
			if list and index then
				table.remove(list, index)
			end
		end
		hiding[player] = nil
		lastLeft[player] = nil
	end)
end

return HidingService
