--!strict
-- The full odds of every random reward, worked out the way CrateService rolls it, for the odds panel: a crate's drops,
-- or an item's (a crate's drops, a Skin Ticket over the skins not owned yet, a Medal Ball, a Pick Any Card).
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local VipTrackConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/VipTrackConfig")

export type Row = { name: string, percent: number, note: string?, kind: string, id: string }
export type Owns = (kind: string, id: string) -> boolean

local RandomOdds = {}

local function noneOwned(_kind: string, _id: string): boolean
	return false
end

-- An owned drop still rolls at its odds; it pays this instead (Medals or weapon XP).
local function duplicateNote(drop: CrateConfig.Drop): string
	if drop.duplicateMedals then
		return `+{drop.duplicateMedals} Medals`
	elseif drop.duplicateXp then
		return `+{drop.duplicateXp} XP`
	end
	return ""
end

local function dropRows(drops: { CrateConfig.Drop }, owns: Owns): { Row }
	local odds = CrateConfig.Odds(drops)
	local rows: { Row } = {}
	for index, drop in drops do
		local owned = owns(drop.kind, drop.id)
		table.insert(rows, {
			name = drop.name,
			percent = odds[index],
			note = if owned then duplicateNote(drop) else nil,
			kind = drop.kind :: string,
			id = drop.id,
		})
	end
	return rows
end

local function medalRows(chances: { [number]: number }): { Row }
	local amounts = {}
	for amount in chances do
		table.insert(amounts, amount)
	end
	table.sort(amounts)
	local rows: { Row } = {}
	for _, amount in amounts do
		table.insert(rows, { name = `{amount} Medals`, percent = chances[amount], kind = "Medals", id = tostring(amount) })
	end
	return rows
end

local function shares(rolls: { RewardsConfig.CoinRoll }): { [number]: number }
	local total = 0
	for _, roll in rolls do
		total += math.max(0, roll.weight)
	end
	local chances = {}
	for _, roll in rolls do
		chances[roll.amount] = (chances[roll.amount] or 0) + (if total > 0 then math.max(0, roll.weight) / total else 0)
	end
	return chances
end

-- The picked card is any of the hand with equal chance (it is shuffled), and BigCards of the hand roll from the upper
-- half of the amounts, so a pick's odds mix the two tables (CrateService rollHand).
local function pickRows(card: { Cards: number, BigCards: number?, Amounts: { RewardsConfig.CoinRoll } }): { Row }
	local sorted = table.clone(card.Amounts)
	table.sort(sorted, function(a, b)
		return a.amount < b.amount
	end)
	local upper = table.move(sorted, math.floor(#sorted / 2) + 1, #sorted, 1, {})
	local big = math.clamp(card.BigCards or 0, 0, card.Cards)
	local all, high = shares(card.Amounts), shares(upper)
	local chances = {}
	for amount, share in all do
		chances[amount] = ((card.Cards - big) * share + big * (high[amount] or 0)) / card.Cards * 100
	end
	return medalRows(chances)
end

-- The odds of opening one of crate `crateId`, and its name.
function RandomOdds.Crate(crateId: string, owns: Owns?): (string?, { Row })
	local crate = CrateConfig.Crates[crateId]
	if not crate then
		return nil, {}
	end
	return crate.name, dropRows(crate.drops, owns or noneOwned)
end

-- The odds of opening one item `itemId`, and its name; no rows when it has no random contents.
function RandomOdds.Item(itemId: string, owns: Owns?): (string?, { Row })
	local item = CrateConfig.Items[itemId]
	if not item then
		return nil, {}
	end
	local has = owns or noneOwned
	if item.opener == "Drops" and item.drops then
		return item.name, dropRows(item.drops, has)
	elseif item.opener == "SkinTicket" then
		local crate = CrateConfig.Crates[CrateConfig.SkinTicketCrate]
		local skins: { CrateConfig.Drop } = if crate then crate.drops else {}
		local pool = {}
		for _, drop in skins do
			if drop.kind == "Skin" and not has("Skin", drop.id) then
				table.insert(pool, drop)
			end
		end
		local fallback = CrateConfig.SkinTicketFallbackMedals
		local lucky: { Row } = if #pool > 0
			then dropRows(pool, has)
			else { { name = `{fallback} Medals`, percent = 100, kind = "Medals", id = tostring(fallback) } }
		local consolation = CrateConfig.Crates[CrateConfig.SkinTicketConsolationCrate]
		if not consolation then
			return item.name, lucky
		end
		local chance = CrateConfig.SkinTicketChance
		local rows: { Row } = {}
		for _, row in lucky do
			row.percent *= chance
			table.insert(rows, row)
		end
		for _, row in dropRows(consolation.drops, has) do
			row.percent *= 1 - chance
			table.insert(rows, row)
		end
		return item.name, rows
	elseif item.opener == "CoinGacha" then
		local chances = shares(RewardsConfig.CoinGacha)
		for amount, share in chances do
			chances[amount] = share * 100
		end
		return item.name, medalRows(chances)
	elseif item.opener == "PickCard" then
		local card = RewardsConfig.PickCards[itemId]
		return item.name, if card then pickRows(card) else {}
	end
	return item.name, {}
end

local function addItem(list: { string }, id: string?)
	if id and CrateConfig.Items[id] and not table.find(list, id) then
		table.insert(list, id)
	end
end

local function byOrder(list: { string }): { string }
	table.sort(list, function(a, b)
		return (CrateConfig.Items[a].order or 0) < (CrateConfig.Items[b].order or 0)
	end)
	return list
end

-- Every item the VIP road gives, in shop order.
function RandomOdds.VipRoadItems(): { string }
	local list: { string } = {}
	for _, id in VipTrackConfig.ItemCycle do
		addItem(list, id)
	end
	for _, reward in VipTrackConfig.Milestones do
		if reward.kind == "Item" then
			addItem(list, reward.id)
		end
	end
	return byOrder(list)
end

-- Every item the free level road gives, in shop order.
function RandomOdds.LevelRoadItems(): { string }
	local list: { string } = {}
	for _, reward in RewardsConfig.LevelRewards do
		local grants = reward.grants
		if not grants then
			continue
		end
		for _, grant in grants do
			if grant.kind == "Item" then
				addItem(list, grant.id)
			end
		end
	end
	return byOrder(list)
end

-- A chance as shown: whole numbers plain, small ones with enough decimals that none reads 0%.
function RandomOdds.Text(percent: number): string
	local decimals = if percent >= 10 or percent == math.floor(percent) then 0 elseif percent >= 1 then 1 else 2
	local text = string.format(`%.{decimals}f`, percent)
	if string.find(text, ".", 1, true) then
		text = string.gsub(string.gsub(text, "0+$", ""), "%.$", "")
	end
	return `{text}%`
end

return RandomOdds
