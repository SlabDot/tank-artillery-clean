--!strict
-- The only module that knows literal Workspace paths. Everything else asks Maps.
-- Names come from docs/WORLD.md; changing one there changes it here and nowhere else.
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

export type OriginName = "Lobby" | "Arena"

local REQUIRED_PATHS = { "Lobby", "Lobby/CameraView" }
local REQUIRED_ORIGINS: { OriginName } = { "Lobby" }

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

function Maps.LobbyCameraView(): BasePart?
	local view = resolve("Lobby/CameraView")
	return if view and view:IsA("BasePart") then view else nil
end

function Maps.LobbyPlayerTank(): BasePart?
	local spot = resolve("Lobby/PlayerTank")
	return if spot and spot:IsA("BasePart") then spot else nil
end

function Maps.LobbyPlayerAvatar(): BasePart?
	local spot = resolve("Lobby/PlayerAvatar")
	return if spot and spot:IsA("BasePart") then spot else nil
end

-- Where your party members stand beside your tank, in fill order (`Slot1`, `Slot2`, ...); empty when not authored.
function Maps.LobbyPartySlots(): { BasePart }
	local folder = resolve("Lobby/PartySlots")
	local slots: { BasePart } = {}
	while folder do
		local slot = folder:FindFirstChild(`Slot{#slots + 1}`)
		if not slot or not slot:IsA("BasePart") then
			break
		end
		table.insert(slots, slot)
	end
	return slots
end

-- The lobby's weapon firing range (docs/WORLD.md): `Stage` marks the strip, `CameraView` the default shot.
function Maps.LobbyWeaponRange(): (BasePart?, BasePart?)
	local range = resolve("Lobby/WeaponRange")
	local stage = range and range:FindFirstChild("Stage")
	local view = range and range:FindFirstChild("CameraView")
	if stage and stage:IsA("BasePart") and view and view:IsA("BasePart") then
		return stage, view
	end
	return nil, nil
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

-- Every authored folder that is missing. An empty list means the lobby satisfies the contract.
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

function Maps.Report(): boolean
	local problems = Maps.Validate()
	for _, problem in problems do
		log:Warn("%s", problem)
	end
	return #problems == 0
end

return Maps
