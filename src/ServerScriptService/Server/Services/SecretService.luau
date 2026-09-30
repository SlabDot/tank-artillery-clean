--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)

local Notify = Packet("Notify")

local TRIGGER_TAG = "JoeSecret"
local PROP_TAG = "JoeSecretProp"
local ID_ATTRIBUTE = "SecretId"
local NAME_ATTRIBUTE = "SecretName"
local TICK_SECONDS = 0.4

type SavedLook = {
	transparency: number,
	canCollide: boolean,
}

local SecretService = {}

local log = Log.new("SecretService")
local foundBy: { [Player]: { [string]: boolean } } = {}
local revealed: { [string]: boolean } = {}
local savedLooks: { [BasePart]: SavedLook } = {}
local triggers: { BasePart } = {}

local function inside(part: BasePart, position: Vector3): boolean
	local localPos = part.CFrame:PointToObjectSpace(position)
	local half = part.Size / 2
	return math.abs(localPos.X) <= half.X and math.abs(localPos.Y) <= half.Y and math.abs(localPos.Z) <= half.Z
end

-- The first discovery in a round opens whatever the secret was hiding for the whole team.
local function reveal(secretId: string)
	if revealed[secretId] then
		return
	end
	revealed[secretId] = true
	for _, prop in Maps.Tagged(PROP_TAG) do
		if prop:GetAttribute(ID_ATTRIBUTE) ~= secretId then
			continue
		end
		local parts: { BasePart } = {}
		if prop:IsA("BasePart") then
			table.insert(parts, prop)
		end
		for _, descendant in prop:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(parts, descendant)
			end
		end
		for _, part in parts do
			savedLooks[part] = savedLooks[part] or { transparency = part.Transparency, canCollide = part.CanCollide }
			part.Transparency = 1
			part.CanCollide = false
		end
	end
end

local function restore()
	for part, saved in savedLooks do
		if part.Parent then
			part.Transparency = saved.transparency
			part.CanCollide = saved.canCollide
		end
	end
	table.clear(savedLooks)
	table.clear(revealed)
	table.clear(foundBy)
end

function SecretService:_find(player: Player, trigger: BasePart)
	local secretId = trigger:GetAttribute(ID_ATTRIBUTE)
	if type(secretId) ~= "string" then
		return
	end
	local found = foundBy[player]
	if not found then
		found = {}
		foundBy[player] = found
	end
	if found[secretId] then
		return
	end
	found[secretId] = true

	reveal(secretId)
	local name = trigger:GetAttribute(NAME_ATTRIBUTE)
	Notify:FireClient(player, { text = `Secret found: {if type(name) == "string" then name else secretId}!`, kind = "success" })
	GameEvents.SecretFound:Fire(player, secretId)
	log:Info("%s found secret '%s'", player.Name, secretId)
end

function SecretService:_tick()
	local RoundService = Loader.RoundService
	if RoundService:GetPhase() ~= "Active" or #triggers == 0 then
		return
	end
	for _, player in RoundService:GetPlayers() do
		if not RoundService:IsInRound(player) then
			continue
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			continue
		end
		for _, trigger in triggers do
			if inside(trigger, root.Position) then
				self:_find(player, trigger)
			end
		end
	end
end

function SecretService:Init() end

function SecretService:Start()
	GameEvents.RoundStarted:Connect(function()
		restore()
		triggers = Maps.TaggedParts(TRIGGER_TAG)
	end)
	GameEvents.RoundEnded:Connect(function()
		restore()
		table.clear(triggers)
	end)
	Players.PlayerRemoving:Connect(function(player)
		foundBy[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			local ok, err = pcall(function()
				self:_tick()
			end)
			if not ok then
				log:Error("tick failed: %s", tostring(err))
			end
		end
	end)
end

return SecretService
