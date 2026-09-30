--!strict
-- The only module that knows literal Workspace paths. Everything else asks Maps.
-- Paths and names come from docs/WORLD.md §2; changing one there changes it here and nowhere else.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Log = require(ReplicatedStorage.Shared.Util.Log)

export type OriginName = "Lobby" | "House" | "PowerPlant"

-- Every folder a builder must author. MatchProps is deliberately absent: code creates it.
-- Property and PowerPlant are not required until Joe's car trip is built.
local REQUIRED_PATHS = {
	"Lobby",
	"Lobby/Spawns",
	"House",
	"House/Doors",
	"House/Windows",
	"Interior",
	"Rooms",
}
local REQUIRED_ORIGINS: { OriginName } = { "Lobby", "House" }

local MATCH_PROPS = "MatchProps"
local MATCH_PROPS_CHILDREN = { "Materials", "Crafted" }

local Maps = {}

local log = Log.new("Maps")

local function resolve(path: string): Instance?
	local current: Instance = Workspace
	for segment in string.gmatch(path, "[^/]+") do
		local child = current:FindFirstChild(segment)
		if not child then
			return nil
		end
		current = child
	end
	return current
end

-- Non-yielding by design: under StreamingEnabled a client may legitimately not have a region
-- resident, and a caller that yields on a folder it will never receive hangs forever.
function Maps.Get(path: string): Instance?
	return resolve(path)
end

function Maps.Lobby(): Instance?
	return resolve("Lobby")
end

function Maps.House(): Instance?
	return resolve("House")
end

function Maps.Property(): Instance?
	return resolve("Property")
end

function Maps.PowerPlant(): Instance?
	return resolve("PowerPlant")
end

-- The dressed interior the house props live in.
function Maps.Interior(): Instance?
	return resolve("Interior")
end

function Maps.Doors(): Instance?
	return resolve("House/Doors")
end

function Maps.Windows(): Instance?
	return resolve("House/Windows")
end

function Maps.Car(): Model?
	local car = resolve("Property/Driveway/Car")
	return if car and car:IsA("Model") then car else nil
end

function Maps.CarPath(): Instance?
	return resolve("Property/Driveway/CarPath")
end

function Maps.LobbySpawns(): { SpawnLocation }
	local folder = resolve("Lobby/Spawns")
	local spawns: { SpawnLocation } = {}
	if not folder then
		return spawns
	end
	for _, child in folder:GetChildren() do
		if child:IsA("SpawnLocation") then
			table.insert(spawns, child)
		end
	end
	return spawns
end

-- The JoeRoom bounds, grouped as Rooms/<floor>/<room>.
function Maps.RoomsFolder(): Instance?
	return resolve("Rooms")
end

-- The runtime folder HouseService fills and empties. This is the one place code builds world
-- structure, so it is also the one resolver that creates rather than warns.
function Maps.MatchProps(): Folder
	local existing = Workspace:FindFirstChild(MATCH_PROPS)
	if existing and existing:IsA("Folder") then
		return existing
	end

	local folder = Instance.new("Folder")
	folder.Name = MATCH_PROPS
	for _, name in MATCH_PROPS_CHILDREN do
		local child = Instance.new("Folder")
		child.Name = name
		child.Parent = folder
	end
	folder.Parent = Workspace
	return folder
end

function Maps.Materials(): Folder
	local props = Maps.MatchProps()
	local folder = props:FindFirstChild("Materials")
	if folder and folder:IsA("Folder") then
		return folder
	end
	local created = Instance.new("Folder")
	created.Name = "Materials"
	created.Parent = props
	return created
end

function Maps.Crafted(): Folder
	local props = Maps.MatchProps()
	local folder = props:FindFirstChild("Crafted")
	if folder and folder:IsA("Folder") then
		return folder
	end
	local created = Instance.new("Folder")
	created.Name = "Crafted"
	created.Parent = props
	return created
end

function Maps.ClearMatchProps()
	local props = Workspace:FindFirstChild(MATCH_PROPS)
	if not props then
		return
	end
	props:Destroy()
end

function Maps.Origin(name: OriginName): Vector3?
	local value = Workspace:GetAttribute(`{name}Origin`)
	return if typeof(value) == "Vector3" then value else nil
end

-- Tagged instances that are actually in the world. CollectionService also returns instances
-- sitting in ReplicatedStorage templates, which are not part of the live map.
function Maps.Tagged(tag: string): { Instance }
	local found: { Instance } = {}
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsDescendantOf(Workspace) then
			table.insert(found, instance)
		end
	end
	return found
end

function Maps.TaggedParts(tag: string): { BasePart }
	local parts: { BasePart } = {}
	for _, instance in Maps.Tagged(tag) do
		if instance:IsA("BasePart") then
			table.insert(parts, instance)
		end
	end
	return parts
end

-- Every authored folder that is missing, as WORLD.md §10 phrases it. An empty list means the
-- map satisfies the folder contract; it says nothing about the contents of those folders,
-- which HouseService validates at round start.
function Maps.Validate(): { string }
	local problems: { string } = {}
	for _, path in REQUIRED_PATHS do
		if not resolve(path) then
			table.insert(problems, `missing required folder Workspace.{string.gsub(path, "/", ".")}`)
		end
	end
	for _, name in REQUIRED_ORIGINS do
		if not Maps.Origin(name :: OriginName) then
			table.insert(problems, `Workspace is missing the {name}Origin Vector3 attribute`)
		end
	end
	return problems
end

function Maps.IsReady(): boolean
	return #Maps.Validate() == 0
end

-- Logs every problem and answers the question RoundService actually asks: may a round start?
function Maps.Report(): boolean
	local problems = Maps.Validate()
	for _, problem in problems do
		log:Warn("%s", problem)
	end
	return #problems == 0
end

return Maps
