--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local DraftConfig = require("@game/ReplicatedStorage/Shared/Config/Match/DraftConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

local DraftOffer = Packet("DraftOffer")
local DraftPick = Packet("DraftPick")
local DraftReroll = Packet("DraftReroll")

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
-- Rerolls each tank has bought this round, which sets the price of the next one.
local rerolls: { [Tank]: number } = {}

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

-- Never in a new player's first match, which sells nothing.
local function allOpen(tank: Tank, hand: Hand): boolean
	return not hand.allUsed
		and finishedTurns(tank) >= DraftConfig.AllAfterTurns
		and Loader.RoundService:PracticeKind(tank.matchId) ~= "First"
end

local function rerollPrice(tank: Tank): number
	return DraftConfig.RerollCost + DraftConfig.RerollCostStep * (rerolls[tank] or 0)
end

-- Tank Club members' free rerolls left today; a free one costs nothing and is used before Medals.
local function freeRerolls(player: Player?): number
	local Club = Loader.SubscriptionService
	return if player and Club then Club:FreeRerollsLeft(player) else 0
end

-- A new player's first match teaches the draft without selling rerolls.
local function isIntro(tank: Tank): boolean
	return Loader.RoundService:PracticeKind(tank.matchId) == "First"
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
	local free = freeRerolls(player)
	local intro = isIntro(tank)
	DraftOffer:FireClient(player, {
		choices = if open then hand.cards else {},
		rerollCost = if free > 0 then 0 else rerollPrice(tank),
		freeRerolls = free,
		canReroll = not intro and open and untouched(tank, hand) and (free > 0 or RandomItemPolicy.IsAllowed(player)),
		intro = intro,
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

local function closeLater(tank: Tank, hand: Hand)
	local endsAt = hand.endsAt
	task.delay(endsAt - workspace:GetServerTimeNow() + DraftConfig.GraceSeconds, function()
		if hands[tank] == hand and not hand.closed and hand.endsAt == endsAt then
			hand.closed = true
			send(tank, hand)
		end
	end)
end

-- A Robux purchase can outlast the hand's few seconds, so a paid action reopens the hand with a fresh clock rather
-- than being refused after the player has paid.
local function reopen(tank: Tank, hand: Hand)
	hand.closed = false
	hand.endsAt = workspace:GetServerTimeNow() + DraftConfig.Seconds
	closeLater(tank, hand)
end

-- `paid` rerolls raise the next Medal price; a free Club one does not.
local function rerollHand(player: Player, tank: Tank, hand: Hand, paid: boolean)
	if paid then
		rerolls[tank] = (rerolls[tank] or 0) + 1
	end
	take(tank, hand.granted)
	hand.cards = draw(tank, hand.cards)
	hand.granted = table.clone(hand.cards)
	give(tank, hand.cards)
	Loader.ArenaService:SendTank(tank)
	Loader.InventoryService:SendInventory(player)
	send(tank, hand)
end

local function takeAllHand(player: Player, tank: Tank, hand: Hand)
	take(tank, hand.granted)
	hand.granted = pool(tank)
	give(tank, hand.granted, DraftConfig.UsesPerCard)
	hand.allUsed = true
	hand.closed = true
	hand.picked = TAKE_ALL
	Loader.ArenaService:SendTank(tank)
	Loader.InventoryService:SendInventory(player)
	send(tank, hand)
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
	closeLater(tank, hand)
end

function DraftService:Hand(tank: Tank): { string }
	local hand = hands[tank]
	return if hand then table.clone(hand.cards) else {}
end

-- The weapons the tank's current hand put on it, which the next deal takes back.
function DraftService:Granted(tank: Tank): { string }
	local hand = hands[tank]
	return if hand then table.clone(hand.granted) else {}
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
	if isIntro(tank) or not isOpen(hand) or not untouched(tank, hand) then
		send(tank, hand)
		return false
	end
	-- Only spent once the reroll is certain to happen.
	local Club = Loader.SubscriptionService
	if Club and Club:TakeFreeReroll(player) then
		rerollHand(player, tank, hand, false)
		return true
	end
	-- A paid reroll deals a random hand: a paid random item, barred where those are.
	local allowed = RandomItemPolicy.IsAllowed(player)
	if not allowed or not Loader.InventoryService:TakeMedals(player, rerollPrice(tank), "DraftReroll") then
		send(tank, hand)
		return false
	end
	rerollHand(player, tank, hand, true)
	return true
end

-- Whether a Robux "reroll" or "all" can still be delivered, checked before the purchase is prompted.
function DraftService:CanBuy(player: Player, action: string): boolean
	local tank, hand = handOf(player)
	if not tank or not hand then
		return false
	end
	if action == "reroll" then
		return not isIntro(tank) and untouched(tank, hand) and RandomItemPolicy.IsAllowed(player)
	end
	return allOpen(tank, hand)
end

-- Delivers a Robux reroll; false when it no longer can (a card was fired, the hand moved on).
function DraftService:PaidReroll(player: Player): boolean
	local tank, hand = handOf(player)
	if not tank or not hand or not untouched(tank, hand) or not RandomItemPolicy.Cached(player) then
		return false
	end
	reopen(tank, hand)
	rerollHand(player, tank, hand, true)
	return true
end

-- Delivers a Robux All Weapons (it has no Medal price); false when it no longer can.
function DraftService:PaidTakeAll(player: Player): boolean
	local tank, hand = handOf(player)
	if not tank or not hand or not allOpen(tank, hand) then
		return false
	end
	takeAllHand(player, tank, hand)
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
		for tank in table.clone(rerolls) do
			if tank.matchId == matchId then
				rerolls[tank] = nil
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

	Players.PlayerRemoving:Connect(function(player)
		local tank = Loader.ArenaService:TankOf(player)
		if tank then
			hands[tank] = nil
			rerolls[tank] = nil
		end
	end)
end

return DraftService
