--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local Wallet = require(ReplicatedStorage.Shared.Util.Wallet)
local LockerGrid = require(script.Parent:WaitForChild("LockerGrid"))

local ClassSnapshot = Packet("ClassSnapshot")
local EquipClass = Packet("EquipClass")
local UnlockClass = Packet("UnlockClass")
local ClassResult = Packet("ClassResult")
local RankSnapshot = Packet("RankSnapshot")
local RequestProgressionData = Packet("RequestProgressionData")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")
local RequestCosmetics = Packet("RequestCosmetics")
local EquipLoadout = Packet("EquipLoadout")

local PANEL_SIZE = Vector2.new(600, 470)
local CONTENT_TOP = 46
local TABS = {
	{ id = "Classes", label = "Tanks" },
	{ id = "Skins", label = "Skins" },
	{ id = "Explosions", label = "Blasts" },
}

local Colors = UiTheme.Colors

local TanksPanelController = {}

local janitor = Janitor.new()
local list: ScrollingFrame? = nil
local rankLabel: TextLabel? = nil
local classData: { [string]: any }? = nil
local views: { [string]: GuiObject } = {}
local cosmetics: { [string]: any } = {}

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

local function ownedRows(rows: any): { [string]: { owned: boolean, equipped: boolean } }
	local byId = {}
	if type(rows) ~= "table" then
		return byId
	end
	for _, row in rows do
		if type(row) == "table" and type(row.id) == "string" then
			byId[row.id] = { owned = row.owned == true, equipped = row.equipped == true }
		end
	end
	return byId
end

local function stateOf(rows: { [string]: any }, id: string, free: boolean, default: string)
	local row = rows[id]
	if row then
		return row.owned, row.equipped
	end
	return free, id == default
end

local function skinEntries(): { LockerGrid.Entry }
	local rows = ownedRows(cosmetics.skins)
	local entries = {}
	for _, skin in SkinConfig.Skins do
		local owned, equipped = stateOf(rows, skin.id, skin.free, SkinConfig.Default)
		table.insert(entries, {
			id = skin.id,
			name = skin.name,
			description = skin.description,
			tier = skin.tier,
			tierColor = SkinConfig.TierColors[skin.tier],
			free = skin.free,
			owned = owned,
			equipped = equipped,
			preview = LockerGrid.SkinPreview(skin.scheme),
		})
	end
	return entries
end

local function explosionEntries(): { LockerGrid.Entry }
	local rows = ownedRows(cosmetics.explosions)
	local entries = {}
	for _, explosion in ExplosionConfig.Explosions do
		local owned, equipped = stateOf(rows, explosion.id, explosion.free, ExplosionConfig.Default)
		table.insert(entries, {
			id = explosion.id,
			name = explosion.name,
			description = explosion.description,
			tier = explosion.tier,
			tierColor = SkinConfig.TierColors[explosion.tier],
			free = explosion.free,
			owned = owned,
			equipped = equipped,
			preview = LockerGrid.BlastPreview(explosion),
		})
	end
	return entries
end

local function lockerActions(kind: string): LockerGrid.Actions
	return {
		equip = function(id: string)
			EquipLoadout:Fire({ kind = kind, id = id })
		end,
		shop = function()
			Loader.LobbyController:OpenPanel("Shop")
		end,
	}
end

local function renderLocker()
	local skins, explosions = views.Skins, views.Explosions
	if skins and skins:IsA("ScrollingFrame") then
		LockerGrid.Render(skins, skinEntries(), lockerActions("Skin"))
	end
	if explosions and explosions:IsA("ScrollingFrame") then
		LockerGrid.Render(explosions, explosionEntries(), lockerActions("Explosion"))
	end
end

local function showView(id: string)
	for viewId, view in views do
		view.Visible = viewId == id
	end
end

local function build(body: Frame)
	local tabs = UiTheme.Tabs(body, showView)
	local classes = UiTheme.Frame(body, UDim2.new(1, 0, 1, -CONTENT_TOP), UDim2.fromOffset(0, CONTENT_TOP), nil, "Classes")
	classes.BackgroundTransparency = 1
	rankLabel = UiTheme.Label(classes, {
		name = "Rank",
		size = UDim2.new(1, 0, 0, 24),
		textSize = 15,
		font = UiTheme.BodyFont,
		color = Colors.Muted,
		align = Enum.TextXAlignment.Left,
	})
	list = UiTheme.List(classes, 8, UDim2.fromOffset(0, 30), UDim2.new(1, 0, 1, -30))
	views.Classes = classes
	local lockerSize = UDim2.new(1, 0, 1, -CONTENT_TOP)
	views.Skins = LockerGrid.Build(body, UDim2.fromOffset(0, CONTENT_TOP), lockerSize)
	views.Explosions = LockerGrid.Build(body, UDim2.fromOffset(0, CONTENT_TOP), lockerSize)
	tabs.Set(TABS, "Classes")
	showView("Classes")
	render()
	renderLocker()
end

function TanksPanelController:Init() end

function TanksPanelController:Start()
	janitor:Add(ClassSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			classData = data
			render()
		end
	end), "Disconnect")
	janitor:Add(RankSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.rank) ~= "number" or not rankLabel then
			return
		end
		rankLabel.Text = if type(data.nextPoints) == "number"
			then `Rank {data.rank} · {Format.Comma(data.points or 0)}/{Format.Comma(data.nextPoints)} points`
			else `Rank {data.rank} (max)`
	end), "Disconnect")
	janitor:Add(ClassResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.ok == true then
			return
		end
		Loader.NotificationController:Show(tostring(data.reason or "That didn't work"), "error")
	end), "Disconnect")
	janitor:Add(CosmeticsSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			cosmetics = data
			renderLocker()
		end
	end), "Disconnect")
	Wallet.OnChanged(function()
		render()
	end)

	Loader.LobbyController:RegisterPanel({
		id = "Tanks",
		title = "Tanks",
		icon = "🛡",
		order = 1,
		size = PANEL_SIZE,
		build = build,
		onOpen = function()
			RequestProgressionData:Fire({})
			RequestCosmetics:Fire({})
		end,
	})
	RequestProgressionData:Fire({})
	RequestCosmetics:Fire({})
end

return TanksPanelController
