--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CrateConfig = require(ReplicatedStorage.Shared.Config.Economy.CrateConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.Progression.RewardsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Ui.Format)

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

-- The first grant's art, from the `Icon_<key>` attributes authored on `holder`.
function GrantCard.Icon(holder: Instance, grants: { RewardsConfig.Grant }): string
	local grant = grants[1]
	local key = if not grant then "Default" elseif grant.kind == "Item" and grant.id then grant.id else grant.kind
	local art = holder:GetAttribute(`Icon_{key}`) or holder:GetAttribute("Icon_Default")
	return if type(art) == "string" then art else ""
end

return GrantCard
