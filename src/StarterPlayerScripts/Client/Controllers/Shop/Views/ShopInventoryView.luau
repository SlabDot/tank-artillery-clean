--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CrateConfig = require(ReplicatedStorage.Shared.Config.Economy.CrateConfig)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.Progression.RewardsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Ui.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.Ui.UiTheme)

local Colors = UiTheme.Colors

local ShopInventoryView = {}

local function summary(inventory: { [string]: any }, boostLeft: number): string
	local parts = {
		`Keys: {Format.Comma(tonumber(inventory.keys) or 0)}`,
		`Medals: {Format.Comma(tonumber(inventory.medals) or 0)}`,
	}
	if boostLeft > 0 then
		table.insert(parts, `{RewardsConfig.CoinBoost.Multiplier}x Medals: {Format.Clock(boostLeft)} left`)
	end
	return table.concat(parts, "   ·   ")
end

local function sortedItemIds(items: { [string]: any }): { string }
	local ids = {}
	for itemId, count in items do
		if CrateConfig.Items[itemId] and type(count) == "number" and count > 0 then
			table.insert(ids, itemId)
		end
	end
	table.sort(ids, function(a, b)
		return CrateConfig.Items[a].order < CrateConfig.Items[b].order
	end)
	return ids
end

-- `boostLeft` is counted down by the caller from the snapshot's coinBoostLeft.
function ShopInventoryView.Render(
	list: ScrollingFrame,
	inventory: { [string]: any }?,
	boostLeft: number,
	onOpen: (itemId: string) -> ()
)
	if not inventory then
		UiTheme.Row(list, { title = "Loading inventory...", layoutOrder = 0 })
		return
	end
	UiTheme.Row(list, {
		title = "Inventory",
		detail = summary(inventory, boostLeft),
		accent = Colors.Accent,
		layoutOrder = 0,
	})
	local items = if type(inventory.items) == "table" then inventory.items else {}
	local ids = sortedItemIds(items)
	if #ids == 0 then
		UiTheme.Row(list, {
			title = "No items yet",
			detail = "Claim daily rewards below and playtime gifts to fill this up.",
			layoutOrder = 1,
		})
		return
	end
	for index, itemId in ids do
		local item = CrateConfig.Items[itemId]
		local openable = item.opener ~= nil and (item.opener ~= "Drops" or item.drops ~= nil)
		local keyText = if item.keyCost and item.keyCost > 0 then ` · costs {item.keyCost} key(s)` else ""
		UiTheme.Row(list, {
			title = `{item.name} x{items[itemId]}`,
			detail = if openable then `{item.blurb or "Ready to open"}{keyText}` else "Contents coming soon",
			accent = if openable then Colors.Good else Colors.Neutral,
			layoutOrder = index,
			action = {
				text = if openable then "Open" else "Soon",
				color = Colors.Good,
				enabled = openable,
				onClick = function()
					onOpen(itemId)
				end,
			},
		})
	end
end

return ShopInventoryView
