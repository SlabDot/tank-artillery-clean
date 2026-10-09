--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local RoundConfig = require(ReplicatedStorage.Shared.Config.RoundConfig)
local GameModes = require(ReplicatedStorage.Shared.Util.GameModes)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local LeaveQueue = Packet("LeaveQueue")
local RoundState = Packet("RoundState")

local MODES_GUI = "QueueGameModes"
local SEARCH_GUI = "QueueSearching"
local PANEL_NAME = "GameModes"
-- Modes the designed screen has a card for, by card name.
local CARD_MODES: { [string]: RoundConfig.ModeId } = {
	Mode_FFA = "FFA",
	Mode_Duel = "Duel",
	Mode_Beginner = "Beginner",
	Mode_Teams = "Teams",
	Mode_Teams3 = "Teams3",
	Mode_Teams4 = "Teams4",
	Mode_Teams5 = "Teams5",
}
local LOCKED_TRANSPARENCY = 0.55
local POP_SECONDS = 0.25
local REPAINT_SECONDS = 0.25
local DOTS_PER_SECOND = 2
local SELECTED_SCALE = 1.05
local HOVER_SCALE = 1.03
local SELECTED_STROKE = 4

type Card = {
	root: ImageLabel,
	mode: RoundConfig.ModeId,
	check: GuiObject?,
	pop: UIScale,
	stroke: UIStroke?,
	info: TextLabel?,
	lock: GuiObject?,
}

local QueueController = {}

local janitor = Janitor.new()
local modesRoot: GuiObject? = nil
local modesPop: UIScale? = nil
local selectedLabel: TextLabel? = nil
local cards: { [RoundConfig.ModeId]: Card } = {}
local searchRoot: GuiObject? = nil
local searchClosing = false
local shownFound = false
local shownSize = 0
local searchMode: TextLabel? = nil
local searchTime: TextLabel? = nil
local searchTitle: TextLabel? = nil
local selected: RoundConfig.ModeId = RoundConfig.DefaultMode :: RoundConfig.ModeId
local queue = { inQueue = false, mode = RoundConfig.DefaultMode, size = 0, max = 0, startsIn = nil :: number?, since = 0 }
local allowed: { [string]: boolean } = {}
local queued: { [string]: number } = {}
local hovered: RoundConfig.ModeId? = nil
local inMatch = false

local function child(parent: Instance?, name: string): any
	return parent and parent:FindFirstChild(name)
end

local function describe(mode: RoundConfig.ModeId): string
	local config = RoundConfig.Modes[mode]
	if config.maxLevel then
		return `LV {config.maxLevel} AND UNDER`
	elseif config.teamSize > 1 then
		return `TEAMS OF {config.teamSize}`
	elseif config.teamSize == 0 and config.maxPlayers == 2 then
		return "1 VS 1"
	end
	return `{config.minPlayers}-{config.maxPlayers} PLAYERS`
end

local function paintCards()
	for mode, card in cards do
		local open = allowed[mode] ~= false
		local chosen = mode == selected
		card.root.ImageTransparency = if open then 0 else LOCKED_TRANSPARENCY
		if card.lock then
			card.lock.Visible = not open
		end
		if card.check then
			card.check.Visible = chosen
		end
		if card.stroke then
			UiTheme.Tween(card.stroke, POP_SECONDS, { Thickness = if chosen then SELECTED_STROKE else 0 })
		end
		if card.info then
			local waiting = queued[mode] or 0
			local text = describe(card.mode)
			card.info.Text = if waiting > 0 then `{text}  ·  {waiting} IN QUEUE` else text
		end
		local scale = if chosen then SELECTED_SCALE elseif hovered == mode and open then HOVER_SCALE else 1
		UiTheme.Tween(card.pop, POP_SECONDS, { Scale = scale }, Enum.EasingStyle.Back)
	end
	if selectedLabel then
		selectedLabel.Text = `SELECTED: {string.upper(GameModes.Name(selected))}`
	end
end

local function formatClock(seconds: number): string
	local whole = math.max(0, math.floor(seconds))
	return string.format("%02d:%02d", whole // 60, whole % 60)
end

local function paintSearch()
	local root = searchRoot
	if not root then
		return
	end
	local want = queue.inQueue and not inMatch
	if want and (not root.Visible or searchClosing) then
		searchClosing = false
		shownFound, shownSize = false, queue.size
		UiMotion.Open(root)
	elseif not want and root.Visible and not searchClosing then
		searchClosing = true
		UiMotion.Close(root, function()
			searchClosing = false
			root.Visible = false
		end)
	end
	if not want then
		return
	end
	if searchMode then
		searchMode.Text = `{string.upper(GameModes.Name(queue.mode))}  ·  {queue.size}/{queue.max}`
		if queue.size > shownSize then
			UiMotion.Pop(searchMode)
		end
		shownSize = queue.size
	end
	local startsIn = queue.startsIn
	if searchTitle then
		local dots = string.rep(".", math.floor(os.clock() * DOTS_PER_SECOND) % 4)
		searchTitle.Text = if startsIn then "MATCH FOUND" else `SEARCHING FOR PLAYERS{dots}`
		if startsIn and not shownFound then
			UiMotion.Pop(searchTitle, 1.35)
			Sfx.Play("UI_Pop")
		end
		shownFound = startsIn ~= nil
	end
	if searchTime then
		searchTime.Text = if startsIn then formatClock(startsIn - (os.clock() - queue.since)) else formatClock(os.clock() - queue.since)
	end
end

function QueueController:GetMode(): string
	return selected
end

function QueueController:OpenModes()
	local lobby = Loader.LobbyController
	if lobby then
		lobby:OpenDesigned(PANEL_NAME)
	else
		LobbyPanels.Open(PANEL_NAME)
	end
end

local function openModes()
	local root = modesRoot
	if not root or inMatch then
		return
	end
	paintCards()
	root.Visible = true
	if modesPop then
		modesPop.Scale = 0.85
		UiTheme.Tween(modesPop, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	RequestQueue:Fire({})
end

local function closeModes()
	if modesRoot then
		modesRoot.Visible = false
	end
end

local function play()
	if allowed[selected] == false then
		return
	end
	Sfx.Play("UI_Pop")
	if queue.inQueue then
		LeaveQueue:Fire({})
	end
	JoinQueue:Fire({ mode = selected })
	LobbyPanels.Close(PANEL_NAME)
end

local function bindCard(card: Instance, mode: RoundConfig.ModeId, checkTemplate: GuiObject?)
	if not card:IsA("ImageLabel") then
		return
	end
	local check = card:FindFirstChild("check_icon") :: GuiObject?
	if not check and checkTemplate then
		check = checkTemplate:Clone()
		check.Parent = card
	end
	local hit: TextButton = UiTheme.New("TextButton", {
		Name = "Pick",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = card.ZIndex + 5,
	}, card)
	janitor:Add(hit.MouseEnter:Connect(function()
		if allowed[mode] ~= false and mode ~= selected then
			Sfx.Play("UI_Hover")
		end
		hovered = mode
		paintCards()
	end), "Disconnect")
	janitor:Add(hit.MouseLeave:Connect(function()
		if hovered == mode then
			hovered = nil
			paintCards()
		end
	end), "Disconnect")
	janitor:Add(hit.Activated:Connect(function()
		if allowed[mode] == false then
			UiMotion.Shake(card)
			Sfx.Play("ErrorSound")
			return
		end
		if selected ~= mode then
			Sfx.Play("UI_Pop")
		end
		selected = mode
		paintCards()
	end), "Disconnect")
	local stroke = card:FindFirstChild("select_stroke")
	local info = card:FindFirstChild("info_text")
	cards[mode] = {
		root = card,
		mode = mode,
		check = check,
		pop = UiTheme.New("UIScale", { Name = "Selected" }, card),
		stroke = if stroke and stroke:IsA("UIStroke") then stroke else nil,
		info = if info and info:IsA("TextLabel") then info else nil,
		lock = card:FindFirstChild("lock_icon") :: GuiObject?,
	}
end

local function bindModes()
	local gui = ClientReady.WaitForGui(MODES_GUI)
	local root = child(gui, "Game_Modes")
	local background = child(root, "background")
	if not root or not background then
		warn(`[QueueController] {MODES_GUI}/Game_Modes/background is missing`)
		return
	end
	root.Visible = false
	modesRoot = root
	modesPop = UiTheme.New("UIScale", { Name = "Pop" }, root)
	selectedLabel = child(background, "selected_text")
	local duel = child(child(background, "first_row"), "Mode_Duel")
	local checkTemplate = child(duel, "check_icon")
	for _, container in { child(background, "first_row"), child(background, "second_row"), background } do
		for name, mode in CARD_MODES do
			local card = child(container, name)
			if card and not cards[mode] then
				bindCard(card, mode, checkTemplate)
			end
		end
	end
	local close = child(background, "close")
	if close then
		janitor:Add(close.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	local playButton = child(child(background, "button_background"), "play_button")
	if playButton then
		janitor:Add(playButton.Activated:Connect(play), "Disconnect")
	end
	LobbyPanels.Register(PANEL_NAME, {
		open = openModes,
		close = closeModes,
		root = function()
			return modesRoot
		end,
	})
end

local function bindSearch()
	local gui = ClientReady.WaitForGui(SEARCH_GUI)
	local root = child(gui, "Searching_For_Players")
	local background = child(root, "Background")
	if not root or not background then
		warn(`[QueueController] {SEARCH_GUI}/Searching_For_Players/Background is missing`)
		return
	end
	root.Visible = false
	searchRoot = root
	searchMode = child(background, "duel_label")
	searchTime = child(background, "Time")
	searchTitle = child(background, "Title")
	local close = child(background, "Close_button")
	if close then
		janitor:Add(close.Activated:Connect(function()
			LeaveQueue:Fire({})
		end), "Disconnect")
	end
end

local function applyQueue(data: any)
	if type(data) ~= "table" then
		return
	end
	local wasQueued = queue.inQueue
	queue.inQueue = data.inQueue == true
	queue.mode = GameModes.Parse(data.mode) or RoundConfig.DefaultMode
	queue.size = if type(data.size) == "number" then data.size else 0
	queue.max = if type(data.max) == "number" then data.max else 0
	queue.startsIn = if type(data.startsIn) == "number" then data.startsIn else nil
	if queue.inQueue and (not wasQueued or queue.startsIn) then
		queue.since = os.clock()
	end
	if type(data.allowed) == "table" then
		for mode, ok in data.allowed do
			allowed[mode] = ok == true
		end
	end
	if type(data.sizes) == "table" then
		for mode, size in data.sizes do
			queued[mode] = if type(size) == "number" then size else 0
		end
	end
	if queue.inQueue and CARD_MODES[`Mode_{queue.mode}`] ~= nil then
		selected = queue.mode
	end
	paintCards()
	paintSearch()
end

function QueueController:Init() end

function QueueController:Start()
	bindModes()
	bindSearch()

	janitor:Add(QueueState.OnClientEvent:Connect(applyQueue), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		inMatch = data.phase ~= "Lobby" and RoundView.InMatch(data, Players.LocalPlayer.UserId)
		if inMatch then
			LobbyPanels.Close(PANEL_NAME)
		end
		paintSearch()
	end), "Disconnect")

	local nextPaint = 0
	janitor:Add(RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if not queue.inQueue or now < nextPaint then
			return
		end
		nextPaint = now + REPAINT_SECONDS
		paintSearch()
	end), "Disconnect")

	RequestQueue:Fire({})
end

return QueueController
