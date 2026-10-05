--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local LeaderboardSnapshot = Packet("LeaderboardSnapshot")
local RequestLeaderboard = Packet("RequestLeaderboard")

local Colors = UiTheme.Colors

local CATEGORIES = {
	{ id = "Wins", label = "Wins" },
	{ id = "Kills", label = "Kills" },
	{ id = "MatchesPlayed", label = "Matches" },
	{ id = "CurrencyEarned", label = "Earned" },
}
local MAX_ROWS = 25
local PODIUM = { Colors.Accent, Color3.fromRGB(200, 206, 218), Color3.fromRGB(205, 140, 90) }

local LeaderboardPanelController = {}

local janitor = Janitor.new()
local list: ScrollingFrame? = nil
local statusLabel: TextLabel? = nil
local selected = CATEGORIES[1].id
local cache: { [string]: { any } } = {}

local function render()
	local scroller, status = list, statusLabel
	if not scroller or not status then
		return
	end
	UiTheme.ClearChildren(scroller)
	local rows = cache[selected]
	status.Visible = rows == nil or #rows == 0
	status.Text = if rows == nil then "Loading..." else "No scores yet"
	if not rows then
		return
	end
	for index, row in rows do
		if index > MAX_ROWS then
			break
		end
		if type(row) == "table" and type(row.value) == "number" then
			local rank = if type(row.rank) == "number" then row.rank else index
			UiTheme.Row(scroller, {
				title = `#{rank}  {tostring(row.name or "Player")}`,
				detail = "",
				badge = Format.Comma(row.value),
				badgeColor = Colors.PanelLight,
				accent = PODIUM[rank] or Colors.Neutral,
				layoutOrder = index,
			})
		end
	end
end

local function request()
	RequestLeaderboard:Fire({ category = selected })
end

local function build(body: Frame)
	local tabs = UiTheme.Tabs(body, function(id)
		selected = id
		render()
		request()
	end)
	tabs.Set(CATEGORIES, selected)
	list = UiTheme.List(body, 6, UDim2.fromOffset(0, 46), UDim2.new(1, 0, 1, -46))
	statusLabel = UiTheme.Label(body, {
		name = "Status",
		size = UDim2.new(1, 0, 0, 40),
		position = UDim2.fromOffset(0, 60),
		textSize = 16,
		color = Colors.Muted,
	})
	render()
end

function LeaderboardPanelController:Init() end

function LeaderboardPanelController:Start()
	janitor:Add(LeaderboardSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.category) ~= "string" or type(data.rows) ~= "table" then
			return
		end
		cache[data.category] = data.rows
		if data.category == selected then
			render()
		end
	end), "Disconnect")

	Loader.LobbyController:RegisterPanel({
		id = "Leaderboards",
		title = "Ranks",
		icon = "🏆",
		order = 3,
		build = build,
		onOpen = request,
	})
end

return LeaderboardPanelController
