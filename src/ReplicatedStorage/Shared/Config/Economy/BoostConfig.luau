--!strict
-- Tiered permanent boost purchases. A profile stores the owned TIER INDEX
-- (ProfileTemplate.Boosts.CurrencyBoost / .XPBoost, 0 = not owned) and the multiplier is
-- read back from here, so tiers must stay in ascending Multiplier order and a live tier is
-- never reordered or removed. Price is display only: the real charge is the dev product's
-- dashboard price. DevProductId 0 = no product yet.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local P = require(ReplicatedStorage.Shared.Config.Economy.DevProducts).Pending

export type Tier = { DevProductId: number, Multiplier: number, Price: number }

local BoostConfig = {}

-- 8x is the cap so the economy can't break.
BoostConfig.CurrencyBoost = {
	{ DevProductId = P.CurrencyBoost2x, Multiplier = 2, Price = 9 },
	{ DevProductId = P.CurrencyBoost4x, Multiplier = 4, Price = 29 },
	{ DevProductId = P.CurrencyBoost6x, Multiplier = 6, Price = 69 },
	{ DevProductId = P.CurrencyBoost8x, Multiplier = 8, Price = 129 },
} :: { Tier }

BoostConfig.XPBoost = {
	{ DevProductId = P.XPBoost2x, Multiplier = 2, Price = 9 },
	{ DevProductId = P.XPBoost4x, Multiplier = 4, Price = 29 },
	{ DevProductId = P.XPBoost6x, Multiplier = 6, Price = 69 },
	{ DevProductId = P.XPBoost8x, Multiplier = 8, Price = 129 },
} :: { Tier }

local BOOST_NAMES = { "CurrencyBoost", "XPBoost" }

local function tiers(boostName: string): { Tier }?
	if boostName ~= "CurrencyBoost" and boostName ~= "XPBoost" then return nil end
	return (BoostConfig :: any)[boostName] :: { Tier }
end

function BoostConfig.Tiers(boostName: string): { Tier }
	return tiers(boostName) or {}
end

-- The multiplier an owned tier index grants. Tier 0 (or an unknown boost) is 1x, never 0x.
function BoostConfig.MultiplierFor(boostName: string, tierIndex: number?): number
	local list = tiers(boostName)
	local tier = list and list[tonumber(tierIndex) or 0]
	return (tier and tier.Multiplier) or 1
end

-- The next purchasable tier above `currentTier`, as (index, tier). nil when already maxed.
function BoostConfig.GetNextTier(boostName: string, currentTier: number?): (number?, Tier?)
	local list = tiers(boostName)
	if not list then return nil, nil end
	local nextIndex = (tonumber(currentTier) or 0) + 1
	local tier = list[nextIndex]
	if not tier then return nil, nil end
	return nextIndex, tier
end

-- Which boost and tier index a dev product id buys.
function BoostConfig.FindByProductId(productId: number): (string?, number?, Tier?)
	if productId <= 0 then return nil, nil, nil end
	for _, boostName in BOOST_NAMES do
		for index, tier in BoostConfig.Tiers(boostName) do
			if tier.DevProductId == productId then
				return boostName, index, tier
			end
		end
	end
	return nil, nil, nil
end

return BoostConfig
