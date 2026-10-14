--!strict
-- Game-agnostic multi-currency wallet over pluggable balance adapters, with all-or-nothing multi-currency spends.
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

export type Adapter = {
	-- nil while the player's balance isn't available (data not loaded).
	get: (player: Player) -> number?,
	add: (player: Player, amount: number, source: string) -> boolean,
	remove: (player: Player, amount: number, reason: string) -> boolean,
}

export type Cost = { [string]: number }

export type Options = {
	name: string,
	currencies: { [string]: Adapter },
	onChanged: ((player: Player, currency: string, delta: number, reason: string) -> ())?,
}

type WalletData = {
	name: string,
	_options: Options,
}

local WalletClass = {}
WalletClass.__index = WalletClass

export type Wallet = typeof(setmetatable({} :: WalletData, WalletClass))

local WalletKit = {}

local log = Log.new("WalletKit")

local function isAmount(value: any): boolean
	return type(value) == "number" and value == value and value >= 0 and value < math.huge
end

function WalletKit.new(options: Options): Wallet
	return setmetatable({ name = options.name, _options = options } :: WalletData, WalletClass)
end

function WalletClass._notify(self: Wallet, player: Player, currency: string, delta: number, reason: string)
	local onChanged = self._options.onChanged
	if onChanged then
		task.spawn(onChanged, player, currency, delta, reason)
	end
end

function WalletClass.Has(self: Wallet, currency: string): boolean
	return self._options.currencies[currency] ~= nil
end

function WalletClass.Get(self: Wallet, player: Player, currency: string): number
	local adapter = self._options.currencies[currency]
	return if adapter then adapter.get(player) or 0 else 0
end

function WalletClass.CanAfford(self: Wallet, player: Player, cost: Cost): boolean
	for currency, amount in pairs(cost) do
		local adapter = self._options.currencies[currency]
		if not adapter or not isAmount(amount) then
			return false
		end
		local balance = adapter.get(player)
		if balance == nil or balance < math.ceil(amount) then
			return false
		end
	end
	return true
end

function WalletClass.Grant(self: Wallet, player: Player, currency: string, amount: number, source: string): boolean
	local adapter = self._options.currencies[currency]
	if not adapter or not isAmount(amount) then
		return false
	end
	local whole = math.floor(amount)
	if whole <= 0 or adapter.get(player) == nil then
		return false
	end
	if not adapter.add(player, whole, source) then
		return false
	end
	self:_notify(player, currency, whole, source)
	return true
end

function WalletClass.Spend(self: Wallet, player: Player, cost: Cost, reason: string): (boolean, string?)
	local charges: { [string]: number } = {}
	for currency, amount in pairs(cost) do
		if not self._options.currencies[currency] then
			return false, "UnknownCurrency"
		end
		if not isAmount(amount) then
			return false, "InvalidAmount"
		end
		local whole = math.ceil(amount)
		if whole > 0 then
			charges[currency] = whole
		end
	end
	for currency, amount in pairs(charges) do
		local balance = self._options.currencies[currency].get(player)
		if balance == nil then
			return false, "NotLoaded"
		elseif balance < amount then
			return false, "CantAfford"
		end
	end

	local charged: { [string]: number } = {}
	for currency, amount in pairs(charges) do
		if not self._options.currencies[currency].remove(player, amount, reason) then
			for refundCurrency, refund in pairs(charged) do
				if self._options.currencies[refundCurrency].add(player, refund, "Refund") then
					self:_notify(player, refundCurrency, refund, "Refund")
				else
					log:Error(
						"%s refund of %d %s for %s (%d) failed after %s could not be charged: the player lost it",
						self.name,
						refund,
						refundCurrency,
						player.Name,
						player.UserId,
						currency
					)
				end
			end
			log:Warn("%s charge of %d %s for %s failed (%s)", self.name, amount, currency, player.Name, reason)
			return false, "CantAfford"
		end
		charged[currency] = amount
		self:_notify(player, currency, -amount, reason)
	end
	return true
end

return WalletKit
