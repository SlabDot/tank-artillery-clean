--!strict
-- Whether a player may buy paid random items (crates). Anything but a clear "not restricted" from
-- PolicyService counts as restricted, so a failed lookup can never sell a crate where it is illegal.
-- An admin can force either answer per player (SetOverride) to test both versions of the game.
-- The answer is mirrored to the player's `PaidRandomAllowed` attribute, so the client can show the right shop.

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")

local Signal = require("@game/ReplicatedStorage/Packages/Signal")

local ATTRIBUTE = "PaidRandomAllowed"

local RandomItemPolicy = {}

-- Fires (player, allowed) whenever a player's answer changes.
RandomItemPolicy.Changed = Signal.new()

local looked: { [Player]: boolean } = {}
local overrides: { [Player]: boolean? } = {}

local function publish(player: Player, allowed: boolean)
	if player.Parent and player:GetAttribute(ATTRIBUTE) ~= allowed then
		player:SetAttribute(ATTRIBUTE, allowed)
		RandomItemPolicy.Changed:Fire(player, allowed)
	end
end

local function lookup(player: Player): boolean
	local cached = looked[player]
	if cached ~= nil then
		return cached
	end
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	local result = ok and type(info) == "table" and info.ArePaidRandomItemsRestricted == false
	if ok and player.Parent then
		looked[player] = result
	end
	return result
end

function RandomItemPolicy.IsAllowed(player: Player): boolean
	local forced = overrides[player]
	local allowed = if forced ~= nil then forced else lookup(player)
	publish(player, allowed)
	return allowed
end

-- The answer without asking PolicyService again, for code that must not yield (a receipt's grant): an account not
-- looked up yet, or whose lookup failed, counts as restricted.
function RandomItemPolicy.Cached(player: Player): boolean
	local forced = overrides[player]
	if forced ~= nil then
		return forced
	end
	return looked[player] == true
end

-- `allowed` forces the answer; nil goes back to PolicyService's.
function RandomItemPolicy.SetOverride(player: Player, allowed: boolean?)
	overrides[player] = allowed
	RandomItemPolicy.IsAllowed(player)
end

function RandomItemPolicy.GetOverride(player: Player): boolean?
	return overrides[player]
end

Players.PlayerRemoving:Connect(function(player)
	looked[player] = nil
	overrides[player] = nil
end)

return RandomItemPolicy
