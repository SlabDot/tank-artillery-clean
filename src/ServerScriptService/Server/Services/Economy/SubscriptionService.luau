--!strict
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local SubscriptionConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local PromptSubscription = Packet("PromptSubscription")

-- Tank Club membership, asked of Roblox on join and again whenever Roblox says it changed, and mirrored to the
-- `ClubMember` attribute for the client. A lookup that fails every retry counts as not a member until the next
-- change.
local ATTRIBUTE = "ClubMember"
local PROMPT_GAP = 2
local DAY_SECONDS = 86400
local LOOKUP_ATTEMPTS = 3
local LOOKUP_RETRY_SECONDS = 5

local log = Log.new("SubscriptionService")

local SubscriptionService = {}

local members: { [Player]: boolean } = {}
local lastPrompt: { [Player]: number } = {}
local lookups: { [Player]: number } = {}

local function lookUp(player: Player, id: string): boolean
	for attempt = 1, LOOKUP_ATTEMPTS do
		local ok, status = pcall(function()
			return MarketplaceService:GetUserSubscriptionStatusAsync(player, id)
		end)
		if ok and type(status) == "table" then
			return status.IsSubscribed == true
		end
		log:Info(
			"GetUserSubscriptionStatusAsync failed (attempt %d of %d): %s",
			attempt,
			LOOKUP_ATTEMPTS,
			tostring(status)
		)
		if attempt == LOOKUP_ATTEMPTS then
			log:Warn("GetUserSubscriptionStatusAsync failed %d times; treating the player as not subscribed", attempt)
			break
		end
		task.wait(LOOKUP_RETRY_SECONDS)
		if not player.Parent then
			break
		end
	end
	return false
end

local function refresh(player: Player)
	if not player.Parent then
		return
	end
	local id = SubscriptionConfig.Id
	local lookup = (lookups[player] or 0) + 1
	lookups[player] = lookup
	local member = id ~= "" and lookUp(player, id)
	-- A slow retry must not overwrite the answer of a lookup that began after it.
	if player.Parent and lookups[player] == lookup then
		members[player] = member
		player:SetAttribute(ATTRIBUTE, member)
	end
end

function SubscriptionService:IsMember(player: Player): boolean
	return members[player] == true
end

-- Free draft rerolls a member has left today (0 for anyone else).
function SubscriptionService:FreeRerollsLeft(player: Player): number
	if not self:IsMember(player) then
		return 0
	end
	local data = Loader.DataManager
	local used = if tonumber(data:GetValue(player, "ClubRerollsDay")) == os.time() // DAY_SECONDS
		then tonumber(data:GetValue(player, "ClubRerollsUsed")) or 0
		else 0
	return math.max(0, SubscriptionConfig.DailyRerolls - used)
end

-- Spends one of today's free rerolls; false when there is none left.
function SubscriptionService:TakeFreeReroll(player: Player): boolean
	local left = self:FreeRerollsLeft(player)
	if left <= 0 then
		return false
	end
	local data = Loader.DataManager
	data:SetValue(player, "ClubRerollsDay", os.time() // DAY_SECONDS)
	data:SetValue(player, "ClubRerollsUsed", SubscriptionConfig.DailyRerolls - left + 1)
	return true
end

function SubscriptionService:Init() end

function SubscriptionService:Start()
	Players.PlayerAdded:Connect(function(player)
		task.spawn(refresh, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(refresh, player)
	end
	Players.UserSubscriptionStatusChanged:Connect(function(player: Player, subscriptionId: string)
		if subscriptionId == SubscriptionConfig.Id then
			task.spawn(refresh, player)
		end
	end)
	PromptSubscription.OnServerEvent:Connect(function(player: Player)
		local id = SubscriptionConfig.Id
		local now = os.clock()
		if id == "" or members[player] or now - (lastPrompt[player] or 0) < PROMPT_GAP then
			return
		end
		lastPrompt[player] = now
		local ok, err = pcall(function()
			MarketplaceService:PromptSubscriptionPurchase(player, id)
		end)
		if not ok then
			log:Warn("PromptSubscriptionPurchase failed: %s; no prompt shown", tostring(err))
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		members[player] = nil
		lastPrompt[player] = nil
		lookups[player] = nil
	end)
end

return SubscriptionService
