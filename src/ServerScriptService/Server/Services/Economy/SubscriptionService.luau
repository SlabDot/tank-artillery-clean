--!strict
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local SubscriptionConfig = require(ReplicatedStorage.Shared.Config.Economy.SubscriptionConfig)

local PromptSubscription = Packet("PromptSubscription")

-- Tank Club membership, asked of Roblox on join and again whenever Roblox says it changed, and mirrored to the
-- `ClubMember` attribute for the client. A failed lookup counts as not a member until the next change.
local ATTRIBUTE = "ClubMember"
local PROMPT_GAP = 2
local DAY_SECONDS = 86400

local SubscriptionService = {}

local members: { [Player]: boolean } = {}
local lastPrompt: { [Player]: number } = {}

local function refresh(player: Player)
	local id = SubscriptionConfig.Id
	local member = false
	if id ~= "" then
		local ok, status = pcall(function()
			return MarketplaceService:GetUserSubscriptionStatusAsync(player, id)
		end)
		member = ok and type(status) == "table" and status.IsSubscribed == true
	end
	if player.Parent then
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
			warn(`[SubscriptionService] prompt failed: {err}`)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		members[player] = nil
		lastPrompt[player] = nil
	end)
end

return SubscriptionService
