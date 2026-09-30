--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local Wallet = require(ReplicatedStorage.Shared.Util.Wallet)

local ClassSnapshot = Packet("ClassSnapshot")
local EquipClass = Packet("EquipClass")
local UnlockClass = Packet("UnlockClass")
local ClassResult = Packet("ClassResult")
local RankSnapshot = Packet("RankSnapshot")
local RequestProgressionData = Packet("RequestProgressionData")

local Colors = UiTheme.Colors

local TanksPanelController = {}

local janitor = Janitor.new()
local list: ScrollingFrame? = nil
local rankLabel: TextLabel? = nil
local classData: { [string]: any }? = nil

local function levelText(class: { [string]: any }): string
	local text = `Level {class.level or 1}`
	if type(class.nextXp) == "number" then
		text ..= ` ({class.levelXp or 0}/{class.nextXp} xp)`
	end
	return text
end

local function render()
	local scroller, data = list, classData
	if not scroller or not data or type(data.classes) ~= "table" then
		return
	end
	UiTheme.ClearChildren(scroller)
	local balance = Wallet.Get()
	for index, class in data.classes do
		if type(class) ~= "table" or type(class.id) ~= "string" then
			continue
		end
		local classId = class.id
		local price = if type(class.price) == "number" then class.price else 0
		local title = tostring(class.name or classId)
		local blurb = tostring(class.blurb or "")
		local options: UiTheme.RowOptions = {
			title = title,
			detail = `{levelText(class)} · {blurb}`,
			layoutOrder = index,
			accent = if classId == data.equipped then Colors.Good elseif class.owned then Colors.Blue else Colors.Neutral,
		}
		if classId == data.equipped then
			options.detail = `{levelText(class)} · Equipped`
			options.action = { text = "Equipped", color = Colors.Good, enabled = false }
		elseif class.owned then
			options.action = {
				text = "Equip",
				color = Colors.Blue,
				onClick = function()
					EquipClass:Fire({ classId = classId })
				end,
			}
		elseif class.locked then
			options.detail = tostring(class.requirement or "Locked")
			options.action = { text = "Locked", color = Colors.Neutral, enabled = false }
		else
			options.detail = `{tostring(class.requirement or "")} · {blurb}`
			options.action = {
				text = `Buy {Format.Comma(price)}`,
				color = if balance >= price then Colors.Accent else Colors.Neutral,
				onClick = function()
					UnlockClass:Fire({ classId = classId })
				end,
			}
		end
		UiTheme.Row(scroller, options)
	end
end

local function build(body: Frame)
	rankLabel = UiTheme.Label(body, {
		name = "Rank",
		size = UDim2.new(1, 0, 0, 24),
		textSize = 15,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	list = UiTheme.List(body, 8, UDim2.fromOffset(0, 30), UDim2.new(1, 0, 1, -30))
	render()
end

function TanksPanelController:Init() end

function TanksPanelController:Start()
	janitor:Add(ClassSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			classData = data
			render()
		end
	end))
	janitor:Add(RankSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.rank) ~= "number" or not rankLabel then
			return
		end
		rankLabel.Text = if type(data.nextPoints) == "number"
			then `Rank {data.rank} · {Format.Comma(data.points or 0)}/{Format.Comma(data.nextPoints)} points`
			else `Rank {data.rank} (max)`
	end))
	janitor:Add(ClassResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.ok == true then
			return
		end
		Loader.NotificationController:Show(tostring(data.reason or "That didn't work"), "error")
	end))
	Wallet.OnChanged(function()
		render()
	end)

	Loader.LobbyController:RegisterPanel({
		id = "Tanks",
		title = "Tanks",
		icon = "🛡",
		order = 1,
		build = build,
		onOpen = function()
			RequestProgressionData:Fire({})
		end,
	})
	RequestProgressionData:Fire({})
end

return TanksPanelController
