--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local RewardsConfig = require(ReplicatedStorage.Shared.Config.RewardsConfig)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local ShopText = require(script.Parent.Parent:WaitForChild("Shop"):WaitForChild("ShopText"))

local OpenCrate = Packet("OpenCrate")
local CrateResult = Packet("CrateResult")

local Colors = UiTheme.Colors

local DISPLAY_ORDER = 60
local WINDOW_SIZE = UDim2.fromOffset(480, 320)
local MAX_LINES = 8
local PICK_CARD_ID = "PickCard"

local RewardRevealController = {}

local janitor = Janitor.new()
local ui: { [string]: any }? = nil
local cardButtons: { TextButton } = {}
local pickedIndex: number? = nil

local function close()
	if ui then
		ui.backdrop.Visible = false
	end
	pickedIndex = nil
end

local function ensureUi(): { [string]: any }
	if ui then
		return ui
	end
	local gui = janitor:Add(UiTheme.Screen("RewardReveal", DISPLAY_ORDER, true), "Destroy") :: ScreenGui
	local backdrop = UiTheme.Frame(gui, UDim2.fromScale(1, 1), nil, Color3.new(0, 0, 0), "Backdrop")
	backdrop.BackgroundTransparency = 0.4
	backdrop.Active = true
	backdrop.Visible = false
	local window = UiTheme.Card(backdrop, WINDOW_SIZE, UDim2.fromScale(0.5, 0.5), "Window")
	window.AnchorPoint = Vector2.new(0.5, 0.5)
	UiTheme.BindScale(window)
	local title = UiTheme.Label(window, {
		size = UDim2.new(1, -24, 0, 40),
		position = UDim2.fromOffset(12, 8),
		textSize = 24,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
	})
	local body = UiTheme.Label(window, {
		size = UDim2.new(1, -24, 1, -120),
		position = UDim2.fromOffset(12, 52),
		textSize = 17,
		font = UiTheme.BodyFont,
		valign = Enum.TextYAlignment.Top,
		wrap = true,
	})
	local cards = UiTheme.Frame(window, UDim2.new(1, -24, 1, -120), UDim2.fromOffset(12, 52), nil, "Cards")
	cards.BackgroundTransparency = 1
	UiTheme.New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 12),
	}, cards)
	local ok = UiTheme.Button(window, {
		text = "Nice!",
		color = Colors.Good,
		size = UDim2.fromOffset(160, 44),
		position = UDim2.new(0.5, 0, 1, -12),
		anchor = Vector2.new(0.5, 1),
		onClick = close,
	})
	ui = { backdrop = backdrop, title = title, body = body, cards = cards, ok = ok }
	return ui :: { [string]: any }
end

local function showList(title: string, lines: { string })
	local view = ensureUi()
	view.cards.Visible = false
	view.body.Visible = true
	view.ok.Visible = true
	view.title.Text = title
	if #lines > MAX_LINES then
		local more = #lines - MAX_LINES + 1
		lines = table.move(lines, 1, MAX_LINES - 1, 1, {})
		table.insert(lines, `...and {more} more`)
	end
	view.body.Text = table.concat(lines, "\n")
	view.backdrop.Visible = true
	Sfx.Play("Success")
end

local function onCardPicked(index: number)
	if pickedIndex then
		return
	end
	pickedIndex = index
	for _, button in cardButtons do
		UiTheme.SetButton(button, button.Text, Colors.Neutral, false)
	end
	OpenCrate:Fire({ crateId = PICK_CARD_ID, count = 1 })
end

-- Face-down cards. The server rolls every card; the pick only chooses which one is turned first.
function RewardRevealController:PickCard()
	local view = ensureUi()
	UiTheme.ClearChildren(view.cards)
	table.clear(cardButtons)
	pickedIndex = nil
	for index = 1, RewardsConfig.PickCard.Cards do
		cardButtons[index] = UiTheme.Button(view.cards, {
			text = "?",
			color = Colors.Blue,
			size = UDim2.fromOffset(120, 150),
			textSize = 44,
			layoutOrder = index,
			onClick = function()
				onCardPicked(index)
			end,
		})
	end
	view.title.Text = "Pick any card!"
	view.cards.Visible = true
	view.body.Visible = false
	view.ok.Visible = false
	view.backdrop.Visible = true
end

local function revealCards(data: { [string]: any })
	local view = ensureUi()
	local picked = pickedIndex or 1
	local reward = if type(data.rewards) == "table" then data.rewards[1] else nil
	local amount = if type(reward) == "table" then tonumber(reward.amount) or 0 else 0
	local others = if type(data.unpicked) == "table" then data.unpicked else {}
	local otherIndex = 1
	for index, button in cardButtons do
		if index == picked then
			UiTheme.SetButton(button, Format.Comma(amount), Colors.Accent, true)
		else
			UiTheme.SetButton(button, Format.Comma(tonumber(others[otherIndex]) or 0), Colors.Neutral, false)
			otherIndex += 1
		end
		button.TextSize = 26
	end
	view.title.Text = `You won {Format.Comma(amount)} Medals!`
	view.ok.Visible = true
	Sfx.Play("Success")
end

local function onResult(data: any)
	if type(data) ~= "table" then
		return
	end
	if data.ok ~= true then
		if data.crateId == PICK_CARD_ID then
			close()
		end
		Loader.NotificationController:Show(ShopText.Reason(data.reason), "error")
		return
	end
	if data.crateId == PICK_CARD_ID and pickedIndex then
		revealCards(data)
		return
	end
	local lines = {}
	for _, reward in (if type(data.rewards) == "table" then data.rewards else {}) do
		if type(reward) == "table" then
			table.insert(lines, ShopText.Reward(reward))
		end
	end
	local count = tonumber(data.count) or 1
	local name = ShopText.SourceName(tostring(data.crateId))
	showList(if count > 1 then `{count} x {name}` else name, lines)
end

function RewardRevealController:Init() end

function RewardRevealController:Start()
	janitor:Add(CrateResult.OnClientEvent:Connect(onResult), "Disconnect")
end

return RewardRevealController
