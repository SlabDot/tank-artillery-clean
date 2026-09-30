--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PlayerProfile = require(ServerScriptService.Modules.PlayerProfile)
local CrateRoller = require(ServerScriptService.Modules.Economy.CrateRoller)
local CrateConfig = require(ReplicatedStorage.Shared.Config.CrateConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)

local OpenCrate = Packet("OpenCrate")
local CrateResult = Packet("CrateResult")

local OPEN_GAP = 0.3
local GRANTABLE: { [string]: boolean } = { Skin = true, Explosion = true, Coins = true, Medals = true, Keys = true }

type Reward = { kind: string, id: string, amount: number, duplicate: boolean? }

local CrateService = {}

local log = Log.new("CrateService")
local lastOpen: { [Player]: number } = {}

local function addReward(rewards: { Reward }, kind: string, id: string, amount: number, duplicate: boolean?)
	for _, reward in rewards do
		if reward.kind == kind and reward.id == id and reward.duplicate == duplicate then
			reward.amount += amount
			return
		end
	end
	table.insert(rewards, { kind = kind, id = id, amount = amount, duplicate = duplicate })
end

local function dropWeight(drop: CrateConfig.Drop): number
	return drop.weight
end

local function coinWeight(roll: RewardsConfig.CoinRoll): number
	return roll.weight
end

local function applyDrop(player: Player, drop: CrateConfig.Drop, rewards: { Reward }, source: string): boolean
	local Inventory = Loader.InventoryService
	if drop.kind == "Skin" or drop.kind == "Explosion" then
		if Inventory:GrantCosmetic(player, drop.kind, drop.id) then
			addReward(rewards, drop.kind, drop.id, 1)
			return true
		end
		local medals = drop.duplicateMedals or 0
		if medals > 0 and Inventory:AddMedals(player, medals) then
			addReward(rewards, "Medals", drop.id, medals, true)
		end
		return true
	end
	local amount = drop.amount or 1
	local kind = drop.kind :: string
	if not Inventory:GrantOne(player, { kind = kind :: any, amount = amount }, source) then
		return false
	end
	addReward(rewards, kind, drop.id, amount)
	return true
end

local function contentsDefined(drops: { CrateConfig.Drop }?): boolean
	if not drops or #drops == 0 or CrateConfig.TotalWeight(drops) <= 0 then
		return false
	end
	for _, drop in drops do
		if not GRANTABLE[drop.kind] then
			return false
		end
	end
	return true
end

local function rollDrops(player: Player, drops: { CrateConfig.Drop }, count: number, source: string): { Reward }
	local rewards: { Reward } = {}
	for _ = 1, count do
		local drop = CrateRoller.Pick(drops, dropWeight)
		if drop then
			applyDrop(player, drop, rewards, source)
		end
	end
	return rewards
end

local function unownedPaidSkins(player: Player): { CrateConfig.Drop }
	local crate = CrateConfig.Crates[CrateConfig.SkinTicketCrate]
	local pool = {}
	for _, drop in (if crate then crate.drops else {}) do
		if drop.kind == "Skin" and not Loader.InventoryService:Owns(player, "Skin", drop.id) then
			table.insert(pool, drop)
		end
	end
	return pool
end

local function openSkinTickets(player: Player, count: number): { Reward }
	local rewards: { Reward } = {}
	for _ = 1, count do
		local drop = CrateRoller.Pick(unownedPaidSkins(player), dropWeight)
		if drop then
			applyDrop(player, drop, rewards, "SkinTicket")
		elseif Loader.InventoryService:AddMedals(player, CrateConfig.SkinTicketFallbackMedals) then
			addReward(rewards, "Medals", "SkinTicket", CrateConfig.SkinTicketFallbackMedals, true)
		end
	end
	return rewards
end

local function rollCoins(rolls: { RewardsConfig.CoinRoll }): number
	local roll = CrateRoller.Pick(rolls, coinWeight)
	return if roll then roll.amount else 0
end

local function openCoinRolls(player: Player, itemId: string, count: number): ({ Reward }, { number }?)
	local rewards: { Reward } = {}
	local unpicked: { number }? = nil
	for _ = 1, count do
		local amount: number
		if itemId == "PickCard" then
			amount = rollCoins(RewardsConfig.PickCard.Amounts)
			local others = {}
			for _ = 2, RewardsConfig.PickCard.Cards do
				table.insert(others, rollCoins(RewardsConfig.PickCard.Amounts))
			end
			unpicked = others
		else
			amount = rollCoins(RewardsConfig.CoinGacha)
		end
		if amount > 0 and Loader.CurrencyService:Grant(player, "Currency", amount, itemId) then
			addReward(rewards, "Coins", "Coins", amount)
		end
	end
	return rewards, unpicked
end

function CrateService:CanSell(crateId: string): boolean
	local crate = CrateConfig.Crates[crateId]
	return crate ~= nil and crate.enabled and contentsDefined(crate.drops)
end

function CrateService:CanOpenItem(itemId: string): boolean
	local item = CrateConfig.Items[itemId]
	if not item or not item.opener then
		return false
	end
	return item.opener ~= "Drops" or contentsDefined(item.drops)
end

-- Opens purchased crates at once. Never yields: MonetizationService calls it inside a receipt.
function CrateService:OpenPaid(player: Player, crateId: string, count: number): { Reward }?
	local crate = CrateConfig.Crates[crateId]
	if not crate or not contentsDefined(crate.drops) or not PlayerProfile.IsLoaded(player) then
		return nil
	end
	local rewards = rollDrops(player, crate.drops, count, `Crate:{crateId}`)
	log:Info("%s opened %d %s crate(s)", player.Name, count, crateId)
	return rewards
end

function CrateService:SendResult(player: Player, crateId: string, rewards: { Reward }, extra: { [string]: any }?)
	local payload: { [string]: any } = { ok = true, crateId = crateId, rewards = rewards }
	for key, value in extra or {} do
		payload[key] = value
	end
	CrateResult:FireClient(player, payload)
end

function CrateService:OpenItem(player: Player, itemId: string, count: number): (boolean, string?)
	local item = CrateConfig.Items[itemId]
	if not item then
		return false, "UnknownItem"
	end
	if not self:CanOpenItem(itemId) then
		return false, "ComingSoon"
	end
	if item.opener == "PickCard" then
		count = 1
	end
	local Inventory = Loader.InventoryService
	if Inventory:ItemCount(player, itemId) < count then
		return false, "NotOwned"
	end
	local keyCost = (item.keyCost or 0) * count
	if Inventory:Keys(player) < keyCost then
		return false, "NeedKeys"
	end
	if not Inventory:TakeItem(player, itemId, count) then
		return false, "NotOwned"
	end
	if not Inventory:TakeKeys(player, keyCost) then
		Inventory:AddItem(player, itemId, count)
		return false, "NeedKeys"
	end

	local rewards: { Reward }
	local unpicked: { number }? = nil
	if item.opener == "SkinTicket" then
		rewards = openSkinTickets(player, count)
	elseif item.opener == "Drops" then
		rewards = rollDrops(player, item.drops :: { CrateConfig.Drop }, count, `Item:{itemId}`)
	else
		rewards, unpicked = openCoinRolls(player, itemId, count)
	end
	self:SendResult(player, itemId, rewards, { unpicked = unpicked })
	return true, nil
end

function CrateService:Init() end

function CrateService:Start()
	OpenCrate.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.crateId) ~= "string" or not PlayerProfile.IsLoaded(player) then
			return
		end
		local now = os.clock()
		if now - (lastOpen[player] or 0) < OPEN_GAP then
			CrateResult:FireClient(player, { ok = false, crateId = data.crateId, rewards = {}, reason = "TooFast" })
			return
		end
		lastOpen[player] = now
		local requested = if type(data.count) == "number" and data.count == data.count then math.floor(data.count) else 1
		local count = math.clamp(requested, 1, CrateConfig.MaxOpenPerRequest)
		local ok, reason = self:OpenItem(player, data.crateId, count)
		if not ok then
			CrateResult:FireClient(player, { ok = false, crateId = data.crateId, rewards = {}, reason = reason })
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastOpen[player] = nil
	end)
end

return CrateService
