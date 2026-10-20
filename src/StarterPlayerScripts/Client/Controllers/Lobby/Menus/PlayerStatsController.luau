--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")
local Badge = require("../../Core/Ui/Badge")

local PlayerStats = Packet("PlayerStats")
local RequestPlayerStats = Packet("RequestPlayerStats")

local PANEL_NAME = "Stats"
local GUI_NAME = "LobbyStats"
local ROOT_NAME = "Stats_2"
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local XP_TEXT = "%s / %s XP"
local USES_TEXT = "%s SHOTS"
local PODIUM = 3
-- The bars' masks (UIGradient transparency) turn clear here, so Offset = fill - MASK_EDGE.
local MASK_EDGE = 0.496
-- On open the numbers count up and the bars fill, after the tiles have started popping in.
local COUNT_DELAY = 0.15
local COUNT_SECONDS = 0.8
local FILL_SECONDS = 0.8

type Format = (number) -> string
type StatSpec = { title: string, key: string, format: Format }
type StatCell = { title: TextLabel?, number: TextLabel?, root: GuiObject, spec: StatSpec }
type WeaponSlot = {
	root: GuiObject,
	icon: ImageLabel?,
	text: TextLabel?,
	uses: TextLabel?,
	badge: ImageLabel?,
	rank: TextLabel?,
	usage: UIGradient?,
}

local function whole(value: number): string
	return Format.Comma(math.floor(value + 0.5))
end

local function percent(value: number): string
	return `{math.floor(value + 0.5)}%`
end

local function ratio(value: number): string
	return string.format("%.1f", value)
end

local function short(value: number): string
	return Format.Short(math.floor(value + 0.5))
end

-- Each row's cells are matched left to right; the titles are rewritten from here so they always agree.
local ROWS: { [string]: { StatSpec } } = {
	first_row = {
		{ title = "WINS", key = "wins", format = whole },
		{ title = "WIN RATE", key = "winRate", format = percent },
		{ title = "BEST STREAK", key = "bestWinStreak", format = whole },
		{ title = "MATCHES", key = "matches", format = whole },
	},
	second_row = {
		{ title = "KILLS", key = "kills", format = whole },
		{ title = "K/D", key = "kd", format = ratio },
		{ title = "ACCURACY", key = "accuracy", format = percent },
		{ title = "DAMAGE", key = "damage", format = short },
	},
}

local PlayerStatsController = {}

local log = Log.new("PlayerStatsController")

local janitor = Janitor.new()
local root: GuiObject? = nil
local playerIcon: ImageLabel? = nil
local playerText: TextLabel? = nil
local levelText: TextLabel? = nil
local xpMask: UIGradient? = nil
local xpText: TextLabel? = nil
local timeNumber: TextLabel? = nil
local collectionButton: GuiButton? = nil
local statCells: { StatCell } = {}
local weaponSlots: { WeaponSlot } = {}
local latest: { [string]: any }? = nil
local animateNext = false
local openToken = 0

local function label(parent: Instance?, name: string): TextLabel?
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function setText(target: TextLabel?, text: string)
	if target then
		target.Text = text
	end
end

-- The row's cells share one name, so their on-screen order is the only way to tell them apart.
local function childrenLeftToRight(parent: Instance?, name: string): { GuiObject }
	local found: { GuiObject } = {}
	if not parent then
		return found
	end
	for _, child in parent:GetChildren() do
		if child.Name == name and child:IsA("GuiObject") then
			table.insert(found, child)
		end
	end
	table.sort(found, function(a, b)
		if a.LayoutOrder ~= b.LayoutOrder then
			return a.LayoutOrder < b.LayoutOrder
		end
		return a.AbsolutePosition.X < b.AbsolutePosition.X
	end)
	return found
end

local function maskOf(parent: Instance?): UIGradient?
	local fill = parent and parent:FindFirstChild("BarMoving", true)
	local mask = fill and fill:FindFirstChildOfClass("UIGradient")
	return if mask then mask else nil
end

local function formatPlaytime(seconds: number): string
	local hours = math.floor(seconds / 3600)
	if hours >= 1 then
		return `{hours}{if hours == 1 then "HR" else "HRS"}`
	end
	local minutes = math.floor(seconds / 60)
	return `{minutes}{if minutes == 1 then "MIN" else "MINS"}`
end

local function number(value: any): number
	return math.max(0, tonumber(value) or 0)
end

local function myXp(): number?
	local data = Players.LocalPlayer:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	return if xp and xp:IsA("NumberValue") then xp.Value else nil
end

local function countUp(target: TextLabel?, value: number, format: Format, token: number)
	if not target then
		return
	end
	target.Text = format(0)
	task.delay(COUNT_DELAY, function()
		local started = os.clock()
		while openToken == token do
			local t = math.min(1, (os.clock() - started) / COUNT_SECONDS)
			target.Text = format(value * (1 - (1 - t) ^ 3))
			if t >= 1 then
				return
			end
			RunService.RenderStepped:Wait()
		end
		target.Text = format(value)
	end)
end

local function fillTo(mask: UIGradient?, fraction: number, animate: boolean)
	if not mask then
		return
	end
	local offset = Vector2.new(math.clamp(fraction, 0, 1) - MASK_EDGE, 0)
	if not animate then
		mask.Offset = offset
		return
	end
	mask.Offset = Vector2.new(-MASK_EDGE, 0)
	task.delay(COUNT_DELAY, function()
		local info = TweenInfo.new(FILL_SECONDS, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		TweenService:Create(mask, info, { Offset = offset }):Play()
	end)
end

local function paintCard(data: { [string]: any }, animate: boolean)
	if playerIcon and type(data.userId) == "number" then
		playerIcon.Image = string.format(HEADSHOT, math.max(1, data.userId))
	end
	setText(playerText, string.upper(tostring(data.name or Players.LocalPlayer.DisplayName)))
	local xp = myXp()
	local level, inLevel, need = PlayerLevel.FromXp(xp or 0)
	setText(levelText, `LEVEL {if xp then level else math.max(1, math.floor(number(data.level)))}`)
	setText(xpText, string.format(XP_TEXT, Format.Comma(inLevel), Format.Comma(need)))
	fillTo(xpMask, inLevel / math.max(1, need), animate)
end

local function paintWeapons(data: { [string]: any }, animate: boolean)
	local weapons = if type(data.topWeapons) == "table" then data.topWeapons else {}
	local most = 1
	for _, weapon in weapons do
		if type(weapon) == "table" then
			most = math.max(most, number(weapon.uses))
		end
	end
	for index, slot in weaponSlots do
		local weapon = weapons[index]
		local shown = type(weapon) == "table" and type(weapon.name) == "string"
		slot.root.Visible = shown
		if not shown then
			continue
		end
		local uses = number(weapon.uses)
		local icon = slot.icon
		if icon then
			local art = if type(weapon.id) == "string" then ImagesConfig.Weapon(weapon.id) else ""
			icon.Visible = art ~= ""
			IconArt.Apply(icon, art)
		end
		setText(slot.text, string.upper(weapon.name))
		setText(slot.uses, string.format(USES_TEXT, Format.Comma(math.floor(uses))))
		setText(slot.rank, tostring(index))
		local badge = slot.badge
		local art = badge and badge:GetAttribute(`Rank{index}`)
		if badge then
			badge.Visible = index <= PODIUM and type(art) == "string"
			if type(art) == "string" then
				badge.Image = art
			end
		end
		fillTo(slot.usage, uses / most, animate)
	end
end

local function paintCollection()
	local button = collectionButton
	local collection = Loader.CollectionController
	if not button or not collection then
		return
	end
	setText(label(button:FindFirstChild("level_pill"), "level_text"), `LV {collection:Level()}`)
	local badge = button:FindFirstChild("badge")
	Badge.Set(if badge and badge:IsA("GuiObject") then badge else nil, collection:Claimable())
end

local function paint()
	paintCollection()
	local data = latest
	if not data then
		return
	end
	local animate = animateNext
	animateNext = false
	local token = openToken
	local stats = if type(data.stats) == "table" then data.stats else {}
	paintCard(data, animate)
	setText(timeNumber, formatPlaytime(number(data.playtime)))
	for _, cell in statCells do
		local value = number(stats[cell.spec.key])
		if animate then
			countUp(cell.number, value, cell.spec.format, token)
		else
			setText(cell.number, cell.spec.format(value))
		end
	end
	paintWeapons(data, animate)
	if animate then
		local tiles: { GuiObject } = {}
		for _, cell in statCells do
			table.insert(tiles, cell.root)
		end
		for _, slot in weaponSlots do
			if slot.root.Visible then
				table.insert(tiles, slot.root)
			end
		end
		UiMotion.Stagger(tiles)
	end
end

function PlayerStatsController:IsOpen(): boolean
	return root ~= nil and root.Visible
end

function PlayerStatsController:Open()
	local frame = root
	if not frame then
		return
	end
	RequestPlayerStats:Fire({})
	if frame.Visible then
		return
	end
	openToken += 1
	animateNext = true
	frame.Visible = true
	paint()
end

function PlayerStatsController:Close()
	openToken += 1
	if root then
		root.Visible = false
	end
end

local function bindRows(background: Instance)
	for rowName, specs in ROWS do
		for index, cell in childrenLeftToRight(background:FindFirstChild(rowName), "stat_image") do
			local spec = specs[index]
			if not spec then
				break
			end
			local title = label(cell, "stat_title")
			setText(title, spec.title)
			table.insert(statCells, { title = title, number = label(cell, "stat_number"), root = cell, spec = spec })
		end
	end
end

local function bindWeapons(background: Instance)
	for _, slot in childrenLeftToRight(background:FindFirstChild("weapons_row"), "weapon_image") do
		slot.Visible = false
		local badge = slot:FindFirstChild("rank_icon")
		local icon = slot:FindFirstChild("weapon_icon")
		table.insert(weaponSlots, {
			root = slot,
			icon = if icon and icon:IsA("ImageLabel") then icon else nil,
			text = label(slot, "weapon_text"),
			uses = label(slot, "uses_text"),
			badge = if badge and badge:IsA("ImageLabel") then badge else nil,
			rank = label(slot, "rank_number"),
			usage = maskOf(slot:FindFirstChild("usage_bar")),
		})
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	if not frame or not frame:IsA("GuiObject") or not background then
		log:WarnOnce(ROOT_NAME, "%s/%s/background is missing; the stats panel is not bound", GUI_NAME, ROOT_NAME)
		return false
	end
	frame.Visible = false
	root = frame

	local header = background:FindFirstChild("player_background")
	local icon = header and header:FindFirstChild("player_icon")
	playerIcon = if icon and icon:IsA("ImageLabel") then icon else nil
	playerText = label(header, "player_text")
	levelText = label(header and header:FindFirstChild("level_label"), "level_text")
	local xpBar = header and header:FindFirstChild("ProgressBar/barbkg")
	xpMask = maskOf(xpBar)
	xpText = label(xpBar and xpBar:FindFirstChild("BarMoving"), "xp_text")
	timeNumber = label(background:FindFirstChild("time_background", true), "time_number")

	bindRows(background)
	bindWeapons(background)

	local collection = header and header:FindFirstChild("collection_button")
	if collection and collection:IsA("GuiButton") then
		collectionButton = collection
		janitor:Add(collection.Activated:Connect(function()
			Loader.CollectionController:Open()
		end), "Disconnect")
	end

	local close = background:FindFirstChild("close")
	if close and close:IsA("GuiButton") then
		janitor:Add(close.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function PlayerStatsController:Init() end

function PlayerStatsController:Start()
	if not bind() then
		return
	end
	LobbyPanels.Register(PANEL_NAME, {
		root = function()
			return root
		end,
		open = function()
			self:Open()
		end,
		close = function()
			self:Close()
		end,
	})
	janitor:Add(PlayerStats.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		latest = data
		if self:IsOpen() then
			paint()
		end
	end), "Disconnect")
	janitor:Add(Loader.CollectionController.Changed:Connect(paintCollection) :: any, "Disconnect")
	paintCollection()
end

return PlayerStatsController
