--!strict
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")

-- Reward labels and art for a list of grants, as the mastery and collection cards show them.
local GrantCard = {}

local function one(grant: RewardsConfig.Grant): string
	local amount = grant.amount
	if grant.kind == "Medals" then
		return `{Format.Comma(amount)} MEDALS`
	elseif grant.kind == "Keys" then
		return if amount == 1 then "1 KEY" else `{amount} KEYS`
	elseif grant.kind == "CoinBoost" then
		return `{RewardsConfig.CoinBoost.Multiplier}X MEDALS {math.floor(amount / 60)}M`
	elseif grant.kind == "XpBoost" then
		return `{RewardsConfig.XpBoost.Multiplier}X XP {math.floor(amount / 60)}M`
	end
	local item = if grant.id then CrateConfig.Items[grant.id] else nil
	local name = string.upper(if item then item.name else tostring(grant.id))
	return if amount > 1 then `{amount} {name}` else name
end

function GrantCard.Label(grants: { RewardsConfig.Grant }): string
	local parts = {}
	for _, grant in grants do
		table.insert(parts, one(grant))
	end
	return table.concat(parts, " + ")
end

-- One grant's art, from the `Icon_<key>` attributes authored on `holder`.
function GrantCard.IconOf(holder: Instance, grant: RewardsConfig.Grant?): string
	local key = if not grant then "Default" elseif grant.kind == "Item" and grant.id then grant.id else grant.kind
	local own = ImagesConfig.Reward(key)
	if own ~= "" then
		return own
	end
	local art = holder:GetAttribute(`Icon_{key}`) or holder:GetAttribute("Icon_Default")
	return if type(art) == "string" then art else ""
end

-- The first grant's art.
function GrantCard.Icon(holder: Instance, grants: { RewardsConfig.Grant }): string
	return GrantCard.IconOf(holder, grants[1])
end

-- The amount a reward chip shows under its art: 25 Medals, 15M of a boost, x1 of anything else.
function GrantCard.Short(grant: RewardsConfig.Grant): string
	if grant.kind == "Medals" then
		return Format.Short(grant.amount)
	elseif grant.kind == "CoinBoost" or grant.kind == "XpBoost" then
		return `{math.floor(grant.amount / 60)}M`
	end
	return `x{grant.amount}`
end

return GrantCard
