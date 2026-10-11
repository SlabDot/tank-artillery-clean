--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local DraftConfig = require(ReplicatedStorage.Shared.Config.DraftConfig)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)

local DraftOffer = Packet("DraftOffer")
local DraftPick = Packet("DraftPick")
local DraftReroll = Packet("DraftReroll")
local DraftTakeAll = Packet("DraftTakeAll")

local TAKE_ALL = "All"

-- ArenaService.Tank; a bot's tank has no player.
type Tank = any

type Hand = {
	cards: { string },
	-- Weapons this hand put on the tank, so the next deal can take back whatever is left.
	granted: { string },
	allUsed: boolean,
	endsAt: number,
	closed: boolean,
	picked: string?,
}

local DraftService = {}

local rng = Random.new()
local hands: { [Tank]: Hand } = {}
local allUses: { [Tank]: number } = {}

local function usesFor(tank: Tank, id: string): number
	local base = WeaponConfig.Weapons[id].ammo or 0
	local bonus = if base >= WeaponConfig.PerkAmmoMinBase then math.max(0, math.floor(tank.ammoAdd or 0)) else 0
	return base + bonus
end

local function pool(tank: Tank): { string }
	local list = {}
	for _, id in tank.arsenal do
		local weapon = WeaponConfig.Weapons[id]
		if weapon and weapon.ammo ~= nil then
			table.insert(list, id)
		end
	end
	return list
end

-- A first-match rematch always deals the weapon its hints teach.
local function featured(tank: Tank, candidates: { string }): string?
	local player: Player? = tank.player
	local id = if player then Loader.FirstMatchService:FeaturedWeapon(player) else nil
	local index = if id then table.find(candidates, id) else nil
	return if index then table.remove(candidates, index) else nil
end

local function draw(tank: Tank, avoid: { string }): { string }
	local candidates = {}
	for _, id in pool(tank) do
		if not table.find(avoid, id) then
			table.insert(candidates, id)
		end
	end
	if #candidates < DraftConfig.Choices then
		candidates = pool(tank)
	end
	local cards = {}
	local first = featured(tank, candidates)
	if first then
		table.insert(cards, first)
	end
	while #cards < DraftConfig.Choices and #candidates > 0 do
		table.insert(cards, table.remove(candidates, rng:NextInteger(1, #candidates)) :: string)
	end
	return cards
end

local function untouched(tank: Tank, hand: Hand): boolean
	for _, id in hand.granted do
		if (tank.ammo[id] or 0) < usesFor(tank, id) then
			return false
		end
	end
	return true
end

local function finishedTurns(tank: Tank): number
	local taken = Loader.TurnService:TurnsTaken(tank)
	return if Loader.TurnService:CurrentTank(tank.matchId) == tank then taken - 1 else taken
end

local function allOpen(tank: Tank, hand: Hand): boolean
	return not hand.allUsed and finishedTurns(tank) >= DraftConfig.AllAfterTurns
end

local function allPrice(tank: Tank): number
	return if (allUses[tank] or 0) < DraftConfig.AllFreeUses then 0 else DraftConfig.AllCost
end

local function isOpen(hand: Hand): boolean
	return not hand.closed and workspace:GetServerTimeNow() <= hand.endsAt + DraftConfig.GraceSeconds
end

local function send(tank: Tank, hand: Hand)
	local player: Player? = tank.player
	if not player then
		return
	end
	local open = isOpen(hand)
	DraftOffer:FireClient(player, {
		choices = if open then hand.cards else {},
		rerollCost = DraftConfig.RerollCost,
		canReroll = open and untouched(tank, hand),
		allCost = allPrice(tank),
		allOpen = open and allOpen(tank, hand),
		endsAt = hand.endsAt,
		picked = hand.picked,
	})
end

local function take(tank: Tank, ids: { string })
	for _, id in ids do
		tank.ammo[id] = nil
		if WeaponConfig.Weapons[id].ammo ~= nil then
			tank.unlocked[id] = nil
		end
	end
end

local function give(tank: Tank, ids: { string }, uses: number?)
	for _, id in ids do
		tank.unlocked[id] = true
		tank.ammo[id] = uses or usesFor(tank, id)
	end
end

local function handOf(player: Player): (Tank?, Hand?)
	local tank = Loader.ArenaService:TankOf(player)
	local hand = tank and hands[tank]
	if not tank or not hand or not tank.alive or not Loader.RoundService:IsInRound(player) then
		return nil, nil
	end
	return tank, hand
end

-- Replaces the tank's hand with a fresh one. Called by TurnService at round start and every TurnsPerHand turns.
function DraftService:Deal(tank: Tank)
	local previous = hands[tank]
	if previous then
		take(tank, previous.granted)
	end
	local cards = draw(tank, {})
	give(tank, cards)
	local hand: Hand = {
		cards = cards,
		granted = table.clone(cards),
		allUsed = false,
		endsAt = workspace:GetServerTimeNow() + DraftConfig.Seconds,
		closed = false,
		picked = nil,
	}
	hands[tank] = hand
	Loader.ArenaService:SendTank(tank)
	send(tank, hand)

	task.delay(DraftConfig.Seconds + DraftConfig.GraceSeconds, function()
		if hands[tank] == hand and not hand.closed then
			hand.closed = true
			send(tank, hand)
		end
	end)
end

function DraftService:Hand(tank: Tank): { string }
	local hand = hands[tank]
	return if hand then table.clone(hand.cards) else {}
end

-- Only closes the window: every card of the hand is already usable.
function DraftService:Pick(player: Player, weaponId: string): boolean
	local tank, hand = handOf(player)
	if not tank or not hand or not isOpen(hand) or not table.find(hand.cards, weaponId) then
		return false
	end
	hand.closed = true
	hand.picked = weaponId
	send(tank, hand)
	return true
end

function DraftService:Reroll(player: Player): boolean
	local tank, hand = handOf(player)
	if not tank or not hand then
		return false
	end
	local inventory = Loader.InventoryService
	if not isOpen(hand) or not untouched(tank, hand) or not inventory:TakeMedals(player, DraftConfig.RerollCost, "DraftReroll") then
		send(tank, hand)
		return false
	end
	take(tank, hand.granted)
	hand.cards = draw(tank, hand.cards)
	hand.granted = table.clone(hand.cards)
	give(tank, hand.cards)
	Loader.ArenaService:SendTank(tank)
	inventory:SendInventory(player)
	send(tank, hand)
	return true
end

function DraftService:TakeAll(player: Player): boolean
	local tank, hand = handOf(player)
	if not tank or not hand then
		return false
	end
	local inventory = Loader.InventoryService
	local price = allPrice(tank)
	if not isOpen(hand) or not allOpen(tank, hand) or (price > 0 and not inventory:TakeMedals(player, price, "DraftAllWeapons")) then
		send(tank, hand)
		return false
	end
	take(tank, hand.granted)
	hand.granted = pool(tank)
	give(tank, hand.granted, DraftConfig.UsesPerCard)
	hand.allUsed = true
	allUses[tank] = (allUses[tank] or 0) + 1
	hand.closed = true
	hand.picked = TAKE_ALL
	Loader.ArenaService:SendTank(tank)
	inventory:SendInventory(player)
	send(tank, hand)
	return true
end

function DraftService:Init() end

function DraftService:Start()
	-- Only the ended match's hands go; every other match in the server plays on.
	GameEvents.RoundEnded:Connect(function(matchId: number)
		for tank in table.clone(hands) do
			if tank.matchId == matchId then
				hands[tank] = nil
			end
		end
		for tank in table.clone(allUses) do
			if tank.matchId == matchId then
				allUses[tank] = nil
			end
		end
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
		local tank = Loader.ArenaService:TankOf(player)
		if tank then
			hands[tank] = nil
			allUses[tank] = nil
		end
	end)
end

return DraftService
