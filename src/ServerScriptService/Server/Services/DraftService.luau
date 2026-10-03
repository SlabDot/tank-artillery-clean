--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local DraftConfig = require(ReplicatedStorage.Shared.Config.DraftConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)

local DraftOffer = Packet("DraftOffer")
local DraftPick = Packet("DraftPick")
local DraftReroll = Packet("DraftReroll")
local DraftTakeAll = Packet("DraftTakeAll")

local TAKE_ALL = "All"

type Entry = { id: string, weight: number }

type Offer = {
	choices: { string },
	rerolls: number,
	endsAt: number,
	closed: boolean,
	picked: string?,
}

local DraftService = {}

local log = Log.new("DraftService")
local rng = Random.new()
local pool: { Entry } = {}
local offers: { [Player]: Offer } = {}
local draftMatch = 0

local function buildPool()
	table.clear(pool)
	for _, id in WeaponConfig.Order do
		local weapon = WeaponConfig.Weapons[id]
		local weight = if weapon then DraftConfig.RarityWeights[weapon.rarity] else nil
		if weapon and weapon.ammo ~= nil and weight and weight > 0 then
			table.insert(pool, { id = id, weight = weight })
		end
	end
end

local function draw(avoid: { string }): { string }
	local candidates: { Entry } = {}
	for _, entry in pool do
		if not table.find(avoid, entry.id) then
			table.insert(candidates, entry)
		end
	end
	if #candidates < DraftConfig.Choices then
		candidates = table.clone(pool)
	end
	local total = 0
	for _, entry in candidates do
		total += entry.weight
	end

	local choices: { string } = {}
	while #choices < DraftConfig.Choices and #candidates > 0 do
		local roll = rng:NextNumber() * total
		for index, entry in candidates do
			roll -= entry.weight
			if roll <= 0 or index == #candidates then
				table.insert(choices, entry.id)
				total -= entry.weight
				table.remove(candidates, index)
				break
			end
		end
	end
	return choices
end

local function send(player: Player, offer: Offer)
	DraftOffer:FireClient(player, {
		choices = if offer.closed then {} else offer.choices,
		rerollCost = DraftConfig.RerollCost,
		rerollsLeft = DraftConfig.MaxRerolls - offer.rerolls,
		allCost = DraftConfig.AllCost,
		endsAt = offer.endsAt,
		picked = offer.picked,
	})
end

local function close(player: Player, offer: Offer, picked: string?)
	offer.closed = true
	offer.picked = picked
	send(player, offer)
end

local function openOffer(player: Player): Offer?
	local offer = offers[player]
	if not offer or offer.closed or not Loader.RoundService:IsInRound(player) then
		return nil
	end
	if workspace:GetServerTimeNow() > offer.endsAt + DraftConfig.GraceSeconds then
		return nil
	end
	return offer
end

local function grantAll(player: Player, ids: { string }): boolean
	for index, id in ids do
		if not Loader.ArenaService:GrantAmmo(player, id, DraftConfig.Ammo) and index == 1 then
			return false
		end
	end
	return true
end

function DraftService:Pick(player: Player, weaponId: string): boolean
	local offer = openOffer(player)
	if not offer then
		return false
	end
	if not table.find(offer.choices, weaponId) then
		send(player, offer)
		return false
	end
	local granted = Loader.ArenaService:GrantAmmo(player, weaponId, DraftConfig.Ammo)
	close(player, offer, if granted then weaponId else nil)
	return granted
end

function DraftService:Reroll(player: Player): boolean
	local offer = openOffer(player)
	if not offer then
		return false
	end
	local inventory = Loader.InventoryService
	if offer.rerolls >= DraftConfig.MaxRerolls or not inventory:TakeMedals(player, DraftConfig.RerollCost) then
		send(player, offer)
		return false
	end
	offer.rerolls += 1
	offer.choices = draw(offer.choices)
	inventory:SendInventory(player)
	send(player, offer)
	return true
end

function DraftService:TakeAll(player: Player): boolean
	local offer = openOffer(player)
	if not offer then
		return false
	end
	local inventory = Loader.InventoryService
	if not inventory:TakeMedals(player, DraftConfig.AllCost) then
		send(player, offer)
		return false
	end
	local granted = grantAll(player, offer.choices)
	if not granted then
		inventory:AddMedals(player, DraftConfig.AllCost)
	end
	inventory:SendInventory(player)
	close(player, offer, if granted then TAKE_ALL else nil)
	return granted
end

function DraftService:_open(matchId: number, players: { Player })
	draftMatch = matchId
	table.clear(offers)
	local endsAt = workspace:GetServerTimeNow() + DraftConfig.Seconds
	for _, player in players do
		if Loader.RoundService:IsInRound(player) then
			local offer = { choices = draw({}), rerolls = 0, endsAt = endsAt, closed = false, picked = nil }
			offers[player] = offer
			send(player, offer)
		end
	end
	log:Info("draft opened for match %d", matchId)

	task.delay(DraftConfig.Seconds + DraftConfig.GraceSeconds, function()
		if draftMatch ~= matchId then
			return
		end
		for player, offer in offers do
			if offer.closed then
				continue
			end
			local first = offer.choices[1]
			local granted = first ~= nil
				and Loader.RoundService:IsInRound(player)
				and Loader.ArenaService:GrantAmmo(player, first, DraftConfig.Ammo)
			close(player, offer, if granted then first else nil)
		end
	end)
end

function DraftService:Init()
	buildPool()
end

function DraftService:Start()
	GameEvents.RoundStarted:Connect(function(matchId: number, players: { Player })
		self:_open(matchId, players)
	end)

	GameEvents.RoundEnded:Connect(function()
		draftMatch = 0
		table.clear(offers)
	end)

	DraftPick.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.weaponId) ~= "string" then
			return
		end
		self:Pick(player, data.weaponId)
	end)

	DraftReroll.OnServerEvent:Connect(function(player: Player)
		self:Reroll(player)
	end)

	DraftTakeAll.OnServerEvent:Connect(function(player: Player)
		self:TakeAll(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		offers[player] = nil
	end)
end

return DraftService
