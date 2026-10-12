--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PlayerProfile = require(ServerScriptService.Modules.Core.PlayerProfile)
local WalletKit = require(ServerScriptService.Modules.Economy.WalletKit)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)

local CurrencyUpdate = Packet("CurrencyUpdate", Packet.Any)

local PROFILE_KEY = "Medals"
local PUSH_DELAY = 0.1

export type Currency = "Medals"

local CurrencyService = {}

local wallet: WalletKit.Wallet
local pushScheduled: { [Player]: boolean } = {}

local function balance(player: Player): number?
	local data = PlayerProfile.Get(player)
	return if data then tonumber(data[PROFILE_KEY]) or 0 else nil
end

function CurrencyService:GetWallet(): WalletKit.Wallet
	return wallet
end

function CurrencyService:Get(player: Player, currency: Currency): number
	return wallet:Get(player, currency)
end

function CurrencyService:CanAfford(player: Player, currency: Currency, amount: number): boolean
	return wallet:CanAfford(player, { [currency] = amount })
end

function CurrencyService:Grant(player: Player, currency: Currency, amount: number, source: string): boolean
	return wallet:Grant(player, currency, amount, source)
end

function CurrencyService:Spend(player: Player, currency: Currency, amount: number, reason: string): boolean
	return (wallet:Spend(player, { [currency] = amount }, reason))
end

function CurrencyService:SpendCost(player: Player, cost: WalletKit.Cost, reason: string): (boolean, string?)
	return wallet:Spend(player, cost, reason)
end

function CurrencyService:PushUpdate(player: Player)
	if pushScheduled[player] then
		return
	end
	pushScheduled[player] = true
	task.delay(PUSH_DELAY, function()
		pushScheduled[player] = nil
		if PlayerProfile.IsLoaded(player) then
			CurrencyUpdate:FireClient(player, { currency = self:Get(player, PROFILE_KEY) })
		end
	end)
end

function CurrencyService:Init()
	wallet = WalletKit.new({
		name = "Medals",
		onChanged = function(player: Player, currency: string, delta: number, reason: string)
			local Analytics = Loader.AnalyticsService
			if delta > 0 then
				Analytics:LogCurrencySource(player, delta, reason, currency)
			else
				Analytics:LogCurrencySink(player, -delta, reason, currency)
			end
		end,
		currencies = {
			Medals = {
				get = balance,
				add = function(player, amount, source)
					if balance(player) == nil then
						return false
					end
					Loader.DataManager:AdjustValue(player, PROFILE_KEY, amount)
					GameEvents.CurrencyEarned:Fire(player, amount, source)
					return true
				end,
				remove = function(player, amount)
					local current = balance(player)
					if current == nil or current < amount then
						return false
					end
					Loader.DataManager:AdjustValue(player, PROFILE_KEY, -amount)
					return true
				end,
			},
		},
	})
end

function CurrencyService:Start()
	Loader.DataManager.Changed:Connect(function(player: Player, path: string)
		if path == PROFILE_KEY then
			self:PushUpdate(player)
		end
	end)
	PlayerProfile.OnLoaded(function(player)
		self:PushUpdate(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		pushScheduled[player] = nil
	end)
end

return CurrencyService
