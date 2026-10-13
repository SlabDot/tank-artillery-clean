--!strict
-- The VIP track: a gold reward on every level of the level road, claimable by VIP owners (the gamepass, or Tank Club,
-- which includes VIP) up to the
-- level they have reached, Pass Royale style. Every level pays Medals; every ItemEvery-th level an item from
-- CrateConfig.Items instead, cycling through ItemCycle; Milestones override single levels, and can be a skin, a
-- weapon or an explosion (paid as DuplicateMedals when already owned). VIP is bought with Robux, so the items (all
-- random) count as paid random items: an account that may not buy those gets NoRandomMedals instead.

local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local LevelConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/LevelConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")

export type Reward = {
	-- "Medals", "Item" (CrateConfig.Items id in `id`), "Skin" (SkinConfig id), "Weapon" (WeaponConfig id) or
	-- "Explosion" (ExplosionConfig id).
	kind: string,
	id: string?,
	amount: number,
	text: string,
}

local VipTrackConfig = {}

-- Medals on an ordinary level: Base, plus PerStep for every StepLevels levels reached.
VipTrackConfig.Medals = { Base = 20, PerStep = 10, StepLevels = 5 }

VipTrackConfig.ItemEvery = 3
VipTrackConfig.ItemCycle = { "RareCrate", "PickCard", "EpicCrate", "WheelSpin", "SkinTicket" }

-- Skins (still in the Skin Crate too, Balloon and Pixel also sold for Robux), effects and two War weapons.
-- Rewards placed here are taken off the free row. The first ten levels are packed, so buying VIP pays off at once.
VipTrackConfig.Milestones = {
	[1] = { kind = "Skin", id = "Wooden", amount = 1 },
	[2] = { kind = "Medals", amount = 100 },
	[4] = { kind = "Explosion", id = "PetalPop", amount = 1 },
	[5] = { kind = "Item", id = "EpicCrate", amount = 1 },
	[7] = { kind = "Medals", amount = 200 },
	[8] = { kind = "Skin", id = "Pencil", amount = 1 },
	[10] = { kind = "Item", id = "LegendaryCrate", amount = 1 },
	[18] = { kind = "Item", id = "EpicCrate", amount = 1 },
	[22] = { kind = "Item", id = "EpicCrate", amount = 1 },
	[25] = { kind = "Medals", amount = 500 },
	[26] = { kind = "Skin", id = "Garden", amount = 1 },
	[33] = { kind = "Item", id = "SkinTicket", amount = 1 },
	[38] = { kind = "Skin", id = "Snow", amount = 1 },
	[40] = { kind = "Item", id = "LegendaryCrate", amount = 1 },
	[45] = { kind = "Skin", id = "Balloon", amount = 1 },
	[46] = { kind = "Explosion", id = "PartyPoof", amount = 1 },
	[50] = { kind = "Item", id = "SkinTicket", amount = 3 },
	[52] = { kind = "Skin", id = "Burger", amount = 1 },
	[58] = { kind = "Explosion", id = "GalaxyGulp", amount = 1 },
	[60] = { kind = "Weapon", id = "WarthogRun", amount = 1 },
	[65] = { kind = "Item", id = "LegendaryCrate", amount = 1 },
	[70] = { kind = "Skin", id = "Roadwork", amount = 1 },
	[75] = { kind = "Medals", amount = 1500 },
	[77] = { kind = "Item", id = "SkinTicket", amount = 1 },
	[80] = { kind = "Item", id = "LegendaryCrate", amount = 1 },
	[85] = { kind = "Weapon", id = "SteelStampede", amount = 1 },
	[88] = { kind = "Explosion", id = "JackpotJamboree", amount = 1 },
	[90] = { kind = "Skin", id = "Bumper", amount = 1 },
	[95] = { kind = "Skin", id = "Pixel", amount = 1 },
	[99] = { kind = "Item", id = "LegendaryCrate", amount = 2 },
	[100] = { kind = "Medals", amount = 5000 },
} :: { [number]: { kind: string, id: string?, amount: number } }

-- Medals paid instead of a skin or weapon reward the player already owns.
VipTrackConfig.DuplicateMedals = { Skin = 150, PaidSkin = 600, Weapon = 600, Explosion = 150, PaidExplosion = 600 }

-- Medals paid instead of each random item, for accounts that may not buy paid random items.
VipTrackConfig.NoRandomMedals = {
	PickCard = 25,
	WheelSpin = 40,
	CoinGacha = 20,
	SkinTicket = 600,
	UniversalCrate = 25,
	RareCrate = 60,
	EpicCrate = 120,
	LegendaryCrate = 250,
} :: { [string]: number }

local function medalsAt(level: number): number
	local rule = VipTrackConfig.Medals
	return rule.Base + (level // rule.StepLevels) * rule.PerStep
end

local function describe(kind: string, id: string?, amount: number): Reward
	if kind == "Item" and id then
		local item = CrateConfig.Items[id]
		local name = if item then item.name else id
		return { kind = kind, id = id, amount = amount, text = if amount > 1 then `{amount}x {name}` else name }
	elseif kind == "Skin" and id then
		local skin = SkinConfig.Get(id)
		return { kind = kind, id = id, amount = 1, text = `{if skin then skin.name else id} skin` }
	elseif kind == "Weapon" and id then
		local weapon = WeaponConfig.Weapons[id]
		return { kind = kind, id = id, amount = 1, text = if weapon then weapon.name else id }
	elseif kind == "Explosion" and id then
		local explosion = ExplosionConfig.Get(id)
		return { kind = kind, id = id, amount = 1, text = `{if explosion then explosion.name else id} effect` }
	end
	return { kind = "Medals", amount = amount, text = `{amount} Medals` }
end

-- The VIP reward at `level`, or nil past the last level. `randomAllowed` false swaps an item for its Medals.
function VipTrackConfig.RewardAt(level: number, randomAllowed: boolean): Reward?
	if level < 1 or level > LevelConfig.MaxLevel or level ~= math.floor(level) then
		return nil
	end
	local milestone = VipTrackConfig.Milestones[level]
	local kind, id, amount = "Medals", nil, medalsAt(level)
	if milestone then
		kind, id, amount = milestone.kind, milestone.id, milestone.amount
	elseif level % VipTrackConfig.ItemEvery == 0 then
		local cycle = VipTrackConfig.ItemCycle
		kind, id, amount = "Item", cycle[(level // VipTrackConfig.ItemEvery - 1) % #cycle + 1], 1
	end
	if kind == "Item" and id and not randomAllowed then
		return describe("Medals", nil, (VipTrackConfig.NoRandomMedals[id] or 0) * amount)
	end
	return describe(kind, id, amount)
end

-- The reward as InventoryService grants (Medals and items; VipTrackService grants skins, weapons and effects itself).
function VipTrackConfig.Grants(reward: Reward): { RewardsConfig.Grant }
	local grant: RewardsConfig.Grant = if reward.kind == "Item"
		then { kind = "Item", id = reward.id, amount = reward.amount }
		else { kind = "Medals", amount = reward.amount }
	return { grant }
end

return VipTrackConfig
