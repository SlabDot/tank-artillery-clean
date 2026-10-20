--!strict
local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local RewardsConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/RewardsConfig")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local UiFocus = require("../../Core/Ui/UiFocus")
local Badge = require("../../Core/Ui/Badge")
local UiMotion = require("../../Core/Ui/UiMotion")
local RewardFly = require("../../Core/Ui/RewardFly")
local HudMenuMotion = require("./HudMenuMotion")
local LobbyPace = require("../LobbyPace")

local RoundState = Packet("RoundState")
local ClaimQuest = Packet("ClaimQuest")
local StartPractice = Packet("StartPractice")

local GUI_NAME = "LobbyHud"
local ROOT_NAME = "HUD_3"
local TASK_ROWS = { "second_task", "third_task", "fourth_task" }
-- The authored task bar has its frame baked in, so the unfilled part is dimmed rather than hidden.
local TASK_BAR_MASK = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0),
	NumberSequenceKeypoint.new(0.494, 0),
	NumberSequenceKeypoint.new(0.498, 0.7),
	NumberSequenceKeypoint.new(1, 0.7),
})
local MASK_EDGE = 0.496
local LOCKED_TEXT = 0.5
local COUNTER_ROLL_SECONDS = 0.6
-- Back from a match: wait for the HUD to slide in, then roll the Medals gained up over this long.
local GAIN_DELAY_SECONDS = 0.8
local GAIN_ROLL_SECONDS = 1.2
local GAIN_MAX = 1000000
local BADGE_NAME = "badge"
local SHOP_GUI = "LobbyShop"
local SHOP_DAILY_TAB = "tab_daily"
local BADGE_CHECK_SECONDS = 1
local BADGE_QUIET_SECONDS = 10
local WIGGLE_BUTTONS: { [string]: boolean } = { rewards_button = true, tasks_button = true }
local PLAY_HOVER = 1.03
local MAX_TEXT_SIZE = 100
local PLAY_PRESS = 0.92
local PLAY_FEEDBACK_SECONDS = 0.12
-- The bottom row's buttons are wide and sit close to PLAY, so a full-size hover pushes into it.
local WIDE_HOVER = 1.03
local WIDE_BUTTONS = { "shop_button", "customize_button", "inventory_button" }
-- An account that can't buy crates (PolicyService, mirrored to this attribute) gets no CRATES button.
local POLICY_ATTRIBUTE = "PaidRandomAllowed"
local CRATES_BUTTON = "crates_button"
-- Where each HUD container slides to while a panel has focus, and slides in from on entrance.
local HUD_PARTS: { [string]: UDim2 } = {
	Container_Up = UDim2.fromScale(0, -0.5),
	Container_Bottom = UDim2.fromScale(0, 0.5),
	Button_Container = UDim2.fromScale(0, 0.5),
	Container_Left = UDim2.fromScale(-0.5, 0),
	Container_Right = UDim2.fromScale(0.5, 0),
	Container_Center = UDim2.fromScale(0, -0.5),
	Container_Boosts = UDim2.fromScale(-0.5, 0),
}

type TaskRow = {
	root: GuiObject,
	info: TextLabel?,
	bar: UIGradient?,
	check: GuiObject?,
	go: GuiButton?,
	quest: { [string]: any }?,
	board: string?,
}

local LobbyHudController = {}

local log = Log.new("LobbyHudController")

local janitor = Janitor.new()
local root: GuiObject? = nil
-- `held`: Medals already in the balance that the counter hasn't shown yet, saved for the fly-in.
local medalsView: {
	shown: NumberValue?,
	counter: GuiObject?,
	medals: NumberValue?,
	celebrating: boolean,
	held: number,
} = { celebrating = false, held = 0 }
local taskHeader: TextLabel? = nil
local taskRows: { TaskRow } = {}

local function child(parent: Instance?, name: string): any
	return parent and parent:FindFirstChild(name)
end

local function lobby(): any
	return Loader.LobbyController
end

local function openDesigned(name: string)
	local controller = lobby()
	if controller then
		controller:OpenDesigned(name)
	end
end

local function connect(button: Instance?, callback: () -> ())
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(function()
			if not UiFocus.HudBusy() then
				callback()
			end
		end), "Disconnect")
	end
end

local function showCrates()
	local shop = Loader.LobbyShopController
	if shop then
		shop:ShowCrates()
	end
end

-- PLAY breathes while idle; hovering stops the breath and grows it, pressing squashes it.
local function bindPlay(button: GuiButton)
	button:SetAttribute("UiMotion", true)
	button.AutoButtonColor = false
	local breathing = UiMotion.Breathe(button)
	local scale = button:FindFirstChildOfClass("UIScale") :: UIScale
	local hovered, pressed = false, false
	local function settle()
		if not hovered and not pressed then
			local back = TweenService:Create(scale, TweenInfo.new(PLAY_FEEDBACK_SECONDS), { Scale = 1 })
			back.Completed:Once(function(state)
				if state == Enum.PlaybackState.Completed and not hovered then
					breathing = UiMotion.Breathe(button)
				end
			end)
			back:Play()
			return
		end
		breathing:Cancel()
		local target = if pressed then PLAY_PRESS else PLAY_HOVER
		local style = if pressed then Enum.EasingStyle.Quad else Enum.EasingStyle.Back
		TweenService:Create(scale, TweenInfo.new(PLAY_FEEDBACK_SECONDS, style), { Scale = target }):Play()
	end
	janitor:Add(button.MouseEnter:Connect(function()
		hovered = true
		Sfx.Play("UI_Hover")
		settle()
	end), "Disconnect")
	janitor:Add(button.MouseLeave:Connect(function()
		hovered, pressed = false, false
		settle()
	end), "Disconnect")
	janitor:Add(button.MouseButton1Down:Connect(function()
		pressed = true
		settle()
	end), "Disconnect")
	janitor:Add(button.MouseButton1Up:Connect(function()
		pressed = false
		settle()
	end), "Disconnect")
	-- Scaled text stops at 100 px and re-fits after a UIScale, so PLAY's text takes a fixed size from the button's
	-- resting height, which HudMenuMotion's rest scale then enlarges past its box.
	local text = button:FindFirstChild("play_text")
	local holder = button.Parent
	if text and text:IsA("TextLabel") and holder and holder:IsA("GuiObject") then
		local share = text.Size.Y.Scale
		local function fitText()
			local height = button.AbsoluteSize.Y / math.max(scale.Scale, 0.01)
			if height > 0 then
				text.TextScaled = false
				text.TextSize = math.clamp(math.floor(height * share), 1, MAX_TEXT_SIZE)
			end
		end
		janitor:Add(holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitText), "Disconnect")
		task.defer(fitText)
	end
end

-- Buttons are found by name anywhere under the HUD, so the designer can move them between containers.
local function bindMenu(hud: Instance)
	local actions: { [string]: () -> () } = {
		shop_button = function()
			openDesigned("Shop")
		end,
		inventory_button = function()
			openDesigned("Inventory")
		end,
		customize_button = function()
			Loader.WeaponsPanelController:Show("Tanks")
		end,
		crates_button = function()
			showCrates()
		end,
		weapons_button = function()
			openDesigned("Weapons")
		end,
		leaderboards_button = function()
			openDesigned("Leaderboards")
		end,
		career_button = function()
			openDesigned("Stats")
		end,
		tasks_button = function()
			openDesigned("Quests")
		end,
		rewards_button = function()
			openDesigned("TimeRewards")
		end,
		training_button = function()
			local party, notifications = Loader.PartyController, Loader.NotificationController
			if party and party:InParty() then
				if notifications then
					notifications:Show("Training Camp is solo - leave your party to play", "warn")
				end
				return
			end
			StartPractice:Fire({ kind = "Bot" })
		end,
	}
	for name, action in actions do
		connect(hud:FindFirstChild(name, true), action)
	end
end

-- Medals the match server says this player gained there, carried home in the teleport. Display only.
local function gainedAway(): number
	local ok, data = pcall(function()
		return TeleportService:GetLocalPlayerTeleportData()
	end)
	local gained = if ok and type(data) == "table" then (data :: any).medalsGained else nil
	local amount = if type(gained) == "table" then gained[tostring(Players.LocalPlayer.UserId)] else nil
	log:Debug(
		"teleport data: ok=%s table=%s medalsGained=%s",
		tostring(ok),
		tostring(type(data) == "table"),
		tostring(amount)
	)
	return if type(amount) == "number" and amount == amount then math.clamp(math.floor(amount), 0, GAIN_MAX) else 0
end

-- Medals earned in a match land while the HUD is hidden, so the counter holds them back until the HUD is in view,
-- then coins fly in from the middle of the screen, the counter rolls up and a "+N" pops under it.
local function celebrateMedals()
	local view = medalsView
	local shown, counter, medals = view.shown, view.counter, view.medals
	local amount = view.held
	if amount <= 0 then
		if shown and medals and not view.celebrating then
			shown.Value = medals.Value
		end
		return
	end
	if not shown or not counter or not medals or view.celebrating or not root or not root.Visible then
		log:Info("medal fly-in waits: +%d held, hud visible=%s", amount, tostring(root and root.Visible))
		return
	end
	view.held = 0
	view.celebrating = true
	log:Debug("medal fly-in: +%d", amount)
	local camera = Workspace.CurrentCamera
	local middle = if camera then camera.ViewportSize / 2 else Vector2.new(400, 300)
	RewardFly.Medals(middle, amount, function()
		view.celebrating = false
		UiTheme.Tween(shown, GAIN_ROLL_SECONDS, { Value = medals.Value - view.held })
		RewardFly.Gain(counter, amount)
		task.delay(GAIN_ROLL_SECONDS, celebrateMedals)
	end)
end

local function bindMedals(container: Instance?, data: Instance)
	local counter = container and container:FindFirstChild("number_background", true)
	local label = child(counter, "number_text")
	local medals = data:WaitForChild("Medals", 10)
	if label and medals and medals:IsA("NumberValue") and counter and counter:IsA("GuiObject") then
		local shown = janitor:Add(Instance.new("NumberValue"), "Destroy") :: NumberValue
		janitor:Add(shown.Changed:Connect(function(value: number)
			label.Text = Format.Comma(math.floor(value + 0.5))
		end), "Disconnect")
		medalsView.held = math.min(gainedAway(), medals.Value)
		shown.Value = medals.Value - medalsView.held
		label.Text = Format.Comma(shown.Value)
		medalsView.shown, medalsView.counter, medalsView.medals = shown, counter, medals
		local last = medals.Value
		janitor:Add(medals.Changed:Connect(function(value: number)
			local change = value - last
			last = value
			-- A spend never eats into what is held back; a gain while the HUD is away (or flying) waits for the fly-in.
			local hidden = not root or not root.Visible or medalsView.celebrating
			if change > 0 and hidden then
				medalsView.held += change
				log:Info("holding +%d medals for the fly-in (%d held)", change, medalsView.held)
			end
			medalsView.held = math.clamp(medalsView.held, 0, value)
			if hidden then
				return
			end
			UiTheme.Tween(shown, COUNTER_ROLL_SECONDS, { Value = value - medalsView.held })
			if change > 0 then
				UiMotion.Pop(counter)
				Sfx.Play("UI_Pop")
			end
		end), "Disconnect")
		task.spawn(function()
			local player = Players.LocalPlayer
			if player:GetAttribute("LoadingScreenDone") ~= true then
				player:GetAttributeChangedSignal("LoadingScreenDone"):Wait()
			end
			task.wait(GAIN_DELAY_SECONDS)
			celebrateMedals()
		end)
	end
	connect(child(counter and counter.Parent, "add_button"), function()
		openDesigned("Shop")
	end)
end

local function nextRewardLevel(level: number): number?
	local best: number? = nil
	for rewardLevel in RewardsConfig.LevelRewards do
		if rewardLevel > level and (best == nil or rewardLevel < best) then
			best = rewardLevel
		end
	end
	return best
end

local function bindLevel(container: Instance?, data: Instance)
	local label = child(child(container, "level_background"), "level_text")
	local xp = data:WaitForChild("Xp", 10)
	if not label or not xp or not xp:IsA("NumberValue") then
		return
	end
	local function paint()
		local level = PlayerLevel.FromXp(xp.Value)
		local rewardAt = nextRewardLevel(level)
		label.Text = if rewardAt then `Lvl {rewardAt} Reward` else `Level {level}`
	end
	janitor:Add(xp.Changed:Connect(paint), "Disconnect")
	paint()
end

local function bindRow(row: Instance?): TaskRow?
	if not row or not row:IsA("GuiObject") then
		return nil
	end
	local barImage = child(row, "task_bar")
	local bar: UIGradient? = nil
	if barImage then
		bar = barImage:FindFirstChildOfClass("UIGradient")
		if not bar then
			bar = UiTheme.New("UIGradient", { Transparency = TASK_BAR_MASK }, barImage)
		end
	end
	local entry: TaskRow = {
		root = row,
		info = child(row, "task_info"),
		bar = bar,
		check = child(row, "check_icon"),
		go = child(row, "go_button"),
		quest = nil,
		board = nil,
	}
	local hit: TextButton = UiTheme.New("TextButton", {
		Name = "OpenTasks",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = row.ZIndex + 1,
	}, row)
	connect(hit, function()
		openDesigned("Quests")
	end)
	if entry.go then
		entry.go.ZIndex = row.ZIndex + 2
		connect(entry.go, function()
			local quest = entry.quest
			if quest and quest.complete and not quest.claimed then
				ClaimQuest:Fire({ board = entry.board, questId = quest.id })
			end
		end)
	end
	return entry
end

local function pickBoard(state: any): (string?, any)
	local boards = if type(state) == "table" then state.boards else nil
	if type(boards) ~= "table" then
		return nil, nil
	end
	local beginner = boards.Beginner
	if type(beginner) == "table" and type(beginner.quests) == "table" then
		for _, quest in beginner.quests do
			if not quest.claimed then
				return "Beginner", beginner
			end
		end
	end
	return if type(boards.Daily) == "table" then "Daily" else nil, boards.Daily
end

local function paintTasks(state: any)
	local boardName, board = pickBoard(state)
	local quests = if board and type(board.quests) == "table" then board.quests else {}
	local open, claimed = {}, 0
	for _, quest in quests do
		if quest.claimed then
			claimed += 1
		else
			table.insert(open, quest)
		end
	end
	if taskHeader then
		taskHeader.Text = if boardName then `{string.upper(boardName)} TASK [{claimed}/{#quests}]` else "TASKS"
	end
	for index, row in taskRows do
		local quest = open[index]
		row.quest, row.board = quest, boardName
		row.root.Visible = quest ~= nil
		if not quest then
			continue
		end
		local target = math.max(1, tonumber(quest.target) or 1)
		local progress = math.clamp(tonumber(quest.progress) or 0, 0, target)
		if row.info then
			row.info.Text = string.upper(tostring(quest.text))
			row.info.TextTransparency = if quest.locked then LOCKED_TEXT else 0
		end
		if row.bar then
			row.bar.Offset = Vector2.new(progress / target - MASK_EDGE, 0)
		end
		if row.check then
			row.check.Visible = quest.complete == true
		end
		if row.go then
			row.go.Visible = quest.complete == true and not quest.claimed
		end
	end
end

local function bindTasks(container: Instance?)
	local frame = child(container, "tasks_frame")
	if not frame then
		return
	end
	taskHeader = child(child(frame, "first_task"), "task_info")
	for _, name in TASK_ROWS do
		local row = bindRow(child(frame, name))
		if row then
			table.insert(taskRows, row)
		end
	end
	local quests = Loader.QuestController
	if quests then
		janitor:Add(quests.Changed:Connect(paintTasks), "Disconnect")
		paintTasks(quests:GetState())
	end
end

local function shopDailyCount(): number
	local shop = Loader.LobbyShopController
	return if shop and shop:DailyReady() then 1 else 0
end

local function findBadge(button: Instance?): GuiObject?
	local badge = if button then button:FindFirstChild(BADGE_NAME, true) else nil
	if not badge or not badge:IsA("GuiObject") then
		return nil
	end
	badge.Visible = false
	return badge
end

-- Shows on a button's authored `badge` how many things wait behind it (Core/Badge), and says so in a toast the moment
-- something new is ready while the player is in the lobby (never for what was already waiting on join).
local function bindBadges(hud: Instance)
	local checks: {
		{
			badge: GuiObject,
			count: () -> number,
			toast: string?,
			toastCount: (() -> number)?,
			was: number?,
			wiggle: GuiObject?,
		}
	} =
		{}
	local function add(buttonName: string, toast: string?, count: () -> number, toastCount: (() -> number)?)
		local button = hud:FindFirstChild(buttonName, true)
		local badge = findBadge(button)
		if badge then
			-- Buttons with something to claim behind them wiggle now and then until it is claimed.
			local wiggle = if WIGGLE_BUTTONS[buttonName] and button and button:IsA("GuiObject") then button else nil
			table.insert(checks, { badge = badge, count = count, toast = toast, toastCount = toastCount, wiggle = wiggle })
		else
			log:WarnOnce(buttonName, "LobbyHud has no %s with a `badge` inside: its count never shows", buttonName)
		end
	end
	-- Gifts, quests, weapon upgrades and stars already get a named toast of their own (server Notify, ProgressHint).
	add("rewards_button", nil, function()
		local gifts = Loader.GiftsController
		return if gifts then gifts:ReadyCount() else 0
	end)
	add("shop_button", "Your daily reward is ready in the SHOP!", shopDailyCount)
	add("play_button", nil, function()
		local campaign = Loader.CampaignController
		return if campaign then campaign:DailyLeft() else 0
	end)
	-- The Shop's own Daily tab lights up with the HUD's SHOP button.
	task.spawn(function()
		local shop = ClientReady.WaitForGui(SHOP_GUI)
		local tab = shop and shop:FindFirstChild(SHOP_DAILY_TAB, true)
		local badge = findBadge(tab)
		if badge then
			table.insert(checks, { badge = badge, count = shopDailyCount })
		end
	end)
	add("career_button", nil, function()
		local collection = Loader.CollectionController
		return if collection then collection:Claimable() else 0
	end)
	add("tasks_button", nil, function()
		local quests = Loader.QuestController
		return if quests and quests.ClaimableCount then quests:ClaimableCount() else 0
	end)
	add("weapons_button", "Something new in WEAPONS!", function()
		local weapons, seen = Loader.WeaponLevelsController, Loader.SeenController
		local mastery = Loader.MasteryController
		local ready = if weapons then weapons:ReadyCount() else 0
		ready += if mastery then mastery:ClaimableCount() else 0
		return ready + (if seen then seen:Count("Weapon") + seen:Count("Explosion") else 0)
	end, function()
		local seen = Loader.SeenController
		return if seen then seen:Count("Weapon") + seen:Count("Explosion") else 0
	end)
	add("customize_button", "A new skin is waiting in TANKS!", function()
		local seen = Loader.SeenController
		return if seen then seen:Count("Skin") else 0
	end)
	if #checks == 0 then
		return
	end
	-- What arrives with the player's data in the first moments was waiting all along: no toast for it.
	local quietUntil = os.clock() + BADGE_QUIET_SECONDS
	local running = true
	janitor:Add(function()
		running = false
	end, true)
	task.spawn(function()
		while running do
			local inLobby = Players.LocalPlayer:GetAttribute("InMatch") ~= true
			for _, check in checks do
				local count = check.count()
				if check.wiggle then
					UiMotion.Wiggle(check.wiggle, count > 0 and inLobby)
				end
				if Badge.Set(check.badge, count) and inLobby and os.clock() >= quietUntil then
					Sfx.Play("UI_Pop")
				end
				local notifications = Loader.NotificationController
				local toastCount = if check.toastCount then check.toastCount() else count
				local grew = check.was ~= nil and toastCount > check.was
				if check.toast and grew and inLobby and notifications and os.clock() >= quietUntil then
					notifications:Show(check.toast, "info")
				end
				check.was = toastCount
			end
			task.wait(BADGE_CHECK_SECONDS)
		end
	end)
end

function LobbyHudController:Init() end

function LobbyHudController:Start()
	local player = Players.LocalPlayer
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = child(gui, ROOT_NAME)
	if not frame then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing; the lobby HUD is not bound", GUI_NAME, ROOT_NAME)
		return
	end
	frame.Visible = true
	root = frame
	for name, away in HUD_PARTS do
		local part = child(frame, name)
		if part and part:IsA("GuiObject") then
			UiFocus.RegisterHud(part, away)
		end
	end

	bindMenu(frame)
	local cratesButton = frame:FindFirstChild(CRATES_BUTTON, true)
	if cratesButton and cratesButton:IsA("GuiObject") then
		local function showCratesButton()
			cratesButton.Visible = player:GetAttribute(POLICY_ATTRIBUTE) == true and LobbyPace.IsUnlocked("Crates")
		end
		janitor:Add(player:GetAttributeChangedSignal(POLICY_ATTRIBUTE):Connect(showCratesButton), "Disconnect")
		janitor:Add(LobbyPace.OnUnlocksChanged(showCratesButton), "Disconnect")
		showCratesButton()
	end
	local playButton = child(child(child(frame, "Button_Container"), "button_background"), "play_button")
	-- Breathe before Buttons: a button that already has a UIScale is skipped there, so the two never share one.
	if playButton and playButton:IsA("GuiButton") then
		bindPlay(playButton)
	end
	for _, name in WIDE_BUTTONS do
		local button = frame:FindFirstChild(name, true)
		if button and button:GetAttribute("HoverScale") == nil then
			button:SetAttribute("HoverScale", WIDE_HOVER)
		end
	end
	UiMotion.Buttons(frame)
	-- Bound after UiMotion.Buttons: the cascade's scale would otherwise make those buttons skip their hover.
	local cascadeMenu, stopMenu = HudMenuMotion.Bind(frame)
	janitor:Add(stopMenu, true)

	-- The loading screen hides the HUD on join, so the entrance waits for it to hand off.
	task.spawn(function()
		if player:GetAttribute("LoadingScreenDone") ~= true then
			player:GetAttributeChangedSignal("LoadingScreenDone"):Wait()
		end
		UiFocus.SlideIn()
		cascadeMenu()
	end)
	bindBadges(frame)
	connect(playButton, function()
		local queue = Loader.QueueController
		if queue then
			queue:OpenModes()
		end
	end)
	bindTasks(child(frame, "Container_Left"))

	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or not root then
			return
		end
		local inMatch = data.phase ~= "Lobby" and RoundView.InMatch(data, player.UserId)
		local showing = not inMatch
		local back = showing and not root.Visible
		if back then
			UiFocus.SlideIn()
			cascadeMenu()
		end
		root.Visible = showing
		if back then
			task.delay(GAIN_DELAY_SECONDS, celebrateMedals)
		end
	end), "Disconnect")

	ClientReady.BindPlayerData(function(data: Folder)
		bindMedals(child(frame, "Container_Up"), data)
		bindLevel(child(frame, "Container_Right"), data)
	end)
end

return LobbyHudController
