--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))

local PlayerStats = Packet("PlayerStats")
local RequestPlayerStats = Packet("RequestPlayerStats")

local PANEL_NAME = "Stats"
local GUI_NAME = "LobbyStats"
local ROOT_NAME = "Stats_2"
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local POP_SECONDS = 0.25
local FIRST_ROW_TITLES = { "WINS", "LOSSES", "WIN RATE" }
local SECOND_ROW_TITLES = { "MATCHES PLAYED", "TOTAL DAMAGE", "WIN STREAK" }

type StatCell = { title: TextLabel?, number: TextLabel? }
type WeaponSlot = { root: GuiObject, text: TextLabel? }

local PlayerStatsController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local pop: UIScale? = nil
local playerIcon: ImageLabel? = nil
local playerText: TextLabel? = nil
local levelText: TextLabel? = nil
local timeNumber: TextLabel? = nil
local statCells: { StatCell } = {}
local weaponSlots: { WeaponSlot } = {}
local latest: { [string]: any }? = nil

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
		if a.Position.X.Scale ~= b.Position.X.Scale then
			return a.Position.X.Scale < b.Position.X.Scale
		end
		if a.Position.X.Offset ~= b.Position.X.Offset then
			return a.Position.X.Offset < b.Position.X.Offset
		end
		return a.AbsolutePosition.X < b.AbsolutePosition.X
	end)
	return found
end

local function bindRow(row: Instance?, titles: { string })
	for index, cell in childrenLeftToRight(row, "stat_image") do
		local expected = titles[index]
		if not expected then
			break
		end
		local title = label(cell, "stat_title")
		if title and string.upper(title.Text) ~= expected then
			title.Text = expected
		end
		table.insert(statCells, { title = title, number = label(cell, "stat_number") })
	end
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
	return math.max(0, math.floor(tonumber(value) or 0))
end

local function paint()
	local data = latest
	if not data then
		return
	end
	local stats = if type(data.stats) == "table" then data.stats else {}
	if playerIcon and type(data.userId) == "number" then
		playerIcon.Image = string.format(HEADSHOT, math.max(1, data.userId))
	end
	setText(playerText, tostring(data.name or Players.LocalPlayer.DisplayName))
	setText(levelText, `LEVEL {math.max(1, number(data.level))}`)
	setText(timeNumber, formatPlaytime(number(data.playtime)))

	local values = {
		Format.Comma(number(stats.wins)),
		Format.Comma(number(stats.losses)),
		`{math.clamp(number(stats.winRate), 0, 100)}%`,
		Format.Comma(number(stats.matches)),
		Format.Comma(number(stats.damage)),
		tostring(number(stats.winStreak)),
	}
	for index, cell in statCells do
		setText(cell.number, values[index] or "0")
	end

	local weapons = if type(data.topWeapons) == "table" then data.topWeapons else {}
	for index, slot in weaponSlots do
		local weapon = weapons[index]
		local shown = type(weapon) == "table" and type(weapon.name) == "string"
		slot.root.Visible = shown
		if shown then
			setText(slot.text, string.upper(weapon.name))
		end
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
	paint()
	frame.Visible = true
	if pop then
		pop.Scale = 0.85
		UiTheme.Tween(pop, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
end

function PlayerStatsController:Close()
	if root then
		root.Visible = false
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	if not frame or not frame:IsA("GuiObject") or not background then
		warn(`[PlayerStatsController] {GUI_NAME}/{ROOT_NAME}/background is missing`)
		return false
	end
	frame.Visible = false
	root = frame
	pop = UiTheme.New("UIScale", { Name = "Pop" }, frame)

	local header = background:FindFirstChild("player_background")
	local icon = header and header:FindFirstChild("player_icon")
	playerIcon = if icon and icon:IsA("ImageLabel") then icon else nil
	playerText = label(header, "player_text")
	levelText = label(header and header:FindFirstChild("level_label"), "level_text")
	timeNumber = label(background:FindFirstChild("time_background"), "time_number")

	bindRow(background:FindFirstChild("first_row"), FIRST_ROW_TITLES)
	bindRow(background:FindFirstChild("second_row"), SECOND_ROW_TITLES)
	for _, slot in childrenLeftToRight(background:FindFirstChild("weapons_row"), "weapon_image") do
		slot.Visible = false
		table.insert(weaponSlots, { root = slot, text = label(slot, "weapon_text") })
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
end

return PlayerStatsController
