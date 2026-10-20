--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local MatchmakingConfig = require("@game/ReplicatedStorage/Shared/Config/Match/MatchmakingConfig")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local JoinQueue = Packet("JoinQueue")
local StartPractice = Packet("StartPractice")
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
-- The queue toggle: the picked side at full colour, the other one dimmed.
local SCOPE_DIM = Color3.fromRGB(120, 120, 130)
local SCOPE_BUTTONS: { [string]: string } = { Local = "scope_local", Global = "scope_global" }
local POP_SECONDS = 0.25
local REPAINT_SECONDS = 0.25
local DOTS_PER_SECOND = 2
-- The art hops up inside a hovered card and the card grows only a little, so it never reaches the next row.
local ART_LIFT = 0.04
local ART_LIFT_SECONDS = 0.18
local HOVER_SCALE = 1.06
local PRESS_SCALE = 0.96
-- The authored gold `select_stroke` rings only the card being searched for: the card art has transparent padding,
-- so a ring on hover floats off the card. A hover sweeps the card's authored `shine` glint across it instead.
local RING_QUEUED = { Thickness = 5, Transparency = 0 }
local SHINE_SECONDS = 0.55
local RING_SECONDS = 0.12
-- UiMotion.Buttons skips buttons carrying this; a card's hit area moves with its card.
local MOTION_ATTRIBUTE = "UiMotion"
local PRESS_SECONDS = 0.08
local DOT_PULSE_SECONDS = 0.8
-- Cards show their `ColorImage` art; hovering one (or being queued in it) swaps in the lighter `HoverImage`.
local HUD_NAME = "LobbyHud"
-- Short names for the tight spots (the searching bar and the HUD chip).
local SHORT_NAMES: { [string]: string } = {
	FFA = "FFA",
	Duel = "1V1",
	Beginner = "BEGINNER",
	Teams = "2V2",
	Teams3 = "3V3",
	Teams4 = "4V4",
	Teams5 = "5V5",
}

-- In a party the Training Camp button starts VS BOTS instead: the party against as many bots, of the picked skill.
local BOT_SKILLS = { "Easy", "Normal", "Hard" }
local DEFAULT_BOT_SKILL = "Normal"
local PARTY_BOTS_TEXT = "VS BOTS %s"
local BOT_SKILL_TEXT = "BOTS: %s"
local LEADER_ONLY_TEXT = "Only your party leader can start a match"
local NO_PARTY_MODE_TEXT = "Your party is too big for VS BOTS"
-- New players are shown this mode on the home page until they pick another.
local BEGINNER_MODE: RoundConfig.ModeId = "Beginner"
-- The home page's arrows step through the modes in the grid's reading order.
local FEATURED_ORDER: { RoundConfig.ModeId } = { "FFA", "Duel", "Teams", "Teams3", "Teams4", "Teams5", "Beginner" }
local FEATURED_POP = 1.08
-- A sideways drag across this share of the featured card's width flips the mode.
local SWIPE_SHARE = 0.18
-- Parts of a card copy that only mean something in the grid.
local FEATURED_HIDDEN = { "lock_icon", "check_icon", "queue_badge", "select_stroke" }

type Card = {
	root: ImageLabel,
	mode: RoundConfig.ModeId,
	check: GuiObject?,
	pop: UIScale,
	art: GuiObject?,
	artHome: UDim2,
	stroke: UIStroke?,
	info: TextLabel?,
	lock: GuiObject?,
	badge: GuiObject?,
	badgeText: TextLabel?,
	colorImage: string?,
	hoverImage: string?,
	dot: GuiObject?,
}

local QueueController = {}

local log = Log.new("QueueController")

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
local searchSlots: Frame? = nil
local slotTemplate: GuiObject? = nil
local shownSlots = -1
local hudChip: TextLabel? = nil
local selected: RoundConfig.ModeId = RoundConfig.DefaultMode :: RoundConfig.ModeId
local queue = { inQueue = false, mode = RoundConfig.DefaultMode, size = 0, max = 0, startsIn = nil :: number?, since = 0 }
local allowed: { [string]: boolean } = {}
-- Whether my whole party fits each mode's seats; only the party leader queues it.
local fits: { [string]: boolean } = {}
local party = { size = 1, leader = true, bots = nil :: RoundConfig.ModeId? }
local botSkill = DEFAULT_BOT_SKILL
local trainingText: TextLabel? = nil
local trainingDefault = ""
local skillButton: GuiButton? = nil
local queued: { [string]: number } = {}
local localQueued: { [string]: number } = {}
local globalQueued: { [string]: number } = {}
-- "Local" plays the match in this server; "Global" matches across every lobby and teleports. Studio has only Local.
local scope = "Global"
local scopePicked = false
local canGlobal = false
local localBusy = false
local scopeToggle: GuiObject? = nil
local scopeButtons: { [string]: GuiButton } = {}
local hovered: RoundConfig.ModeId? = nil
local inMatch = false
-- Set once the player picks a mode in the grid; until then the home page features the mode a new player belongs in.
local picked = false
-- An untouched copy of each card, shown big on the home page, and where that copy sits.
local featuredArt: { [RoundConfig.ModeId]: ImageLabel } = {}
local featuredSlot: GuiObject? = nil
local featuredHome: { anchor: Vector2, position: UDim2, size: UDim2 }? = nil
local featuredShown: RoundConfig.ModeId? = nil

local function child(parent: Instance?, name: string): any
	return parent and parent:FindFirstChild(name)
end

local function playable(mode: string): boolean
	return allowed[mode] ~= false and fits[mode] ~= false
end

local function describe(mode: RoundConfig.ModeId): string
	local config = RoundConfig.Modes[mode]
	if config.comingSoon then
		return "COMING SOON"
	elseif fits[mode] == false then
		return "PARTY TOO BIG"
	elseif config.maxLevel then
		return `LV {config.maxLevel} AND UNDER`
	elseif config.teamSize > 1 then
		return `TEAMS OF {config.teamSize}`
	elseif config.teamSize == 0 and config.maxPlayers == 2 then
		return "1 VS 1"
	end
	return `{config.minPlayers}-{config.maxPlayers} PLAYERS`
end

-- The mode the home page's PLAY queues: the one picked, else BEGINNER while the player may still play it.
local function featuredMode(): RoundConfig.ModeId
	if not picked and allowed[BEGINNER_MODE] == true and fits[BEGINNER_MODE] ~= false then
		return BEGINNER_MODE
	end
	return selected
end

local function paintFeatured(mode: RoundConfig.ModeId)
	local slot, home = featuredSlot, featuredHome
	local art = featuredArt[mode]
	if not slot or not home or not art then
		return
	end
	if featuredShown ~= mode then
		local previous = if featuredShown then featuredArt[featuredShown] else nil
		if previous then
			previous.Parent = nil
		end
		art.AnchorPoint, art.Position, art.Size = home.anchor, home.position, home.size
		art.Parent = slot
		if featuredShown then
			UiMotion.Pop(art, FEATURED_POP)
		end
		featuredShown = mode
	end
	local info = art:FindFirstChild("info_text")
	if info and info:IsA("TextLabel") then
		info.Text = describe(mode)
	end
end

local function paintCards()
	paintFeatured(featuredMode())
	for mode, card in cards do
		local open = playable(mode)
		-- Tapping a card queues at once, so the only card that stays marked is the one being searched for.
		local chosen = queue.inQueue and mode == queue.mode
		card.root.ImageTransparency = if open then 0 else LOCKED_TRANSPARENCY
		local lit = chosen or (hovered == mode and open)
		local art = if lit then card.hoverImage or card.colorImage else card.colorImage
		if art and card.root.Image ~= art then
			card.root.Image = art
		end
		if card.lock then
			card.lock.Visible = not open
		end
		if card.check then
			card.check.Visible = chosen
		end
		if card.stroke then
			local ring = if chosen then RING_QUEUED else nil
			if ring then
				card.stroke.Thickness = ring.Thickness
			end
			UiTheme.Tween(card.stroke, RING_SECONDS, { Transparency = if ring then ring.Transparency else 1 })
		end
		if card.info then
			card.info.Text = describe(card.mode)
		end
		local waiting = (if scope == "Local" then localQueued[mode] else globalQueued[mode]) or queued[mode] or 0
		if card.badge then
			local was = card.badge.Visible
			card.badge.Visible = waiting > 0
			if card.badgeText then
				card.badgeText.Text = tostring(waiting)
			end
			if waiting > 0 and not was then
				UiMotion.Pop(card.badge, 1.25)
			end
		end
		if card.art then
			local lift = if hovered == mode and open then ART_LIFT else 0
			local home = card.artHome
			UiTheme.Tween(card.art, ART_LIFT_SECONDS, {
				Position = UDim2.new(home.X.Scale, home.X.Offset, home.Y.Scale - lift, home.Y.Offset),
			}, Enum.EasingStyle.Back)
		end
	end
	if selectedLabel then
		selectedLabel.Text = if queue.inQueue
			then `SEARCHING: {string.upper(GameModes.Name(queue.mode))}`
			elseif scope == "Local" and localBusy then "EVERY ARENA HERE IS BUSY - YOURS STARTS NEXT"
			elseif party.size > 1 and not party.leader then "YOUR PARTY LEADER PICKS THE MODE"
			elseif party.size > 1 then `PARTY OF {party.size} · YOU PICK THE MODE`
			else "PICK A MODE TO PLAY"
	end
	if scopeToggle then
		scopeToggle.Visible = canGlobal
	end
	for side, button in scopeButtons do
		local picked = side == scope
		if button:IsA("ImageButton") then
			button.ImageColor3 = if picked then Color3.new(1, 1, 1) else SCOPE_DIM
		end
		local label = button:FindFirstChild("button_text")
		if label and label:IsA("TextLabel") then
			label.TextTransparency = if picked then 0 else 0.35
		end
	end
	if hudChip then
		local shown = featuredMode()
		hudChip.Text = SHORT_NAMES[shown] or string.upper(GameModes.Name(shown))
	end
end

local function secondsLeft(): number?
	local startsIn = queue.startsIn
	return if startsIn then startsIn - (os.clock() - queue.since) else nil
end

-- Bots take the empty seats when the countdown ends; the bar shows them arriving one by one before that.
local function seatsShown(): number
	local left = secondsLeft()
	if not left or queue.size >= queue.max then
		return queue.size
	end
	local progress = math.clamp(1 - left / MatchmakingConfig.FakeFillSeconds, 0, 1)
	return queue.size + math.floor((queue.max - queue.size) * progress)
end

-- One dot per seat in the match; filled dots are the players already waiting.
local function paintSlots()
	local frame, template = searchSlots, slotTemplate
	if not frame or not template then
		return
	end
	local total = math.max(queue.max, queue.size)
	if total ~= shownSlots then
		shownSlots = total
		for _, child in frame:GetChildren() do
			if child.Name == "slot" and child ~= template then
				child:Destroy()
			end
		end
		-- The template's width is the biggest a seat gets; big matches shrink every seat so the row still fits.
		local layout = frame:FindFirstChildOfClass("UIListLayout")
		local gap = if layout then layout.Padding.Scale else 0
		local width = math.min(template.Size.X.Scale, (1 - gap * (total - 1)) / math.max(total, 1))
		for index = 1, total do
			local dot = template:Clone()
			dot.LayoutOrder = index
			dot.Size = UDim2.new(width, 0, template.Size.Y.Scale, template.Size.Y.Offset)
			dot.Visible = true
			dot.Parent = frame
		end
	end
	local filled = frame:GetAttribute("FilledColor")
	local empty = frame:GetAttribute("EmptyColor")
	local seats = seatsShown()
	for _, dot in frame:GetChildren() do
		if dot.Name == "slot" and dot ~= template and dot:IsA("ImageLabel") then
			local taken = dot.LayoutOrder <= seats
			local color = if taken then filled else empty
			if typeof(color) == "Color3" and dot.ImageColor3 ~= color then
				dot.ImageColor3 = color
				dot.ImageTransparency = if taken then 0 else 0.35
				if taken then
					UiMotion.Pop(dot, 1.4)
				end
			end
		end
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
		searchMode.Text = SHORT_NAMES[queue.mode] or string.upper(GameModes.Name(queue.mode))
		if queue.size > shownSize then
			UiMotion.Pop(searchMode)
		end
		shownSize = queue.size
	end
	paintSlots()
	-- `startsIn` counts down to the bot fill from the first queued player, so only a full lobby is a found match.
	local left = secondsLeft()
	local found = left ~= nil and queue.max > 0 and seatsShown() >= queue.max
	if searchTitle then
		-- The dots that are not lit yet are still drawn, invisible, so the title keeps one width and never jitters.
		local lit = math.floor(os.clock() * DOTS_PER_SECOND) % 4
		local dots = string.rep(".", lit) .. `<font transparency="1">{string.rep(".", 3 - lit)}</font>`
		local waitingHere = scope == "Local" and localBusy
		searchTitle.RichText = true
		searchTitle.Text = if found
			then "MATCH FOUND"
			elseif waitingHere then `WAITING FOR A FREE ARENA{dots}`
			elseif seatsShown() > queue.size then `PLAYERS JOINING{dots}`
			else `SEARCHING FOR PLAYERS{dots}`
		if found and not shownFound then
			UiMotion.Pop(searchTitle, 1.35)
			Sfx.Play("UI_Pop")
		end
		shownFound = found
	end
	if searchTime then
		searchTime.Text = formatClock(if left then left else os.clock() - queue.since)
	end
end

function QueueController:GetMode(): string
	return selected
end

-- True while the searching overlay is up (queued, not yet in a match).
function QueueController:IsSearching(): boolean
	return queue.inQueue and not inMatch
end

function QueueController:CancelSearch()
	LeaveQueue:Fire({})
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
	-- A hidden card never gets its MouseLeave.
	hovered = nil
	for _, card in cards do
		card.pop.Scale = 1
	end
	paintCards()
end

local function pickScope(side: string)
	if scope == side then
		return
	end
	scope = side
	scopePicked = true
	Sfx.Play("UI_Pop")
	paintCards()
end

local function play()
	if not playable(selected) then
		return
	end
	Sfx.Play("UI_Pop")
	if queue.inQueue then
		LeaveQueue:Fire({})
	end
	JoinQueue:Fire({ mode = selected, scope = scope })
	LobbyPanels.Close(PANEL_NAME)
end

local function sweep(card: Instance)
	local shine = card:FindFirstChild("shine")
	local gradient = shine and shine:FindFirstChildOfClass("UIGradient")
	if not gradient then
		return
	end
	gradient.Offset = Vector2.new(-1, 0)
	UiTheme.Tween(gradient, SHINE_SECONDS, { Offset = Vector2.new(1, 0) })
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
	hit:SetAttribute(MOTION_ATTRIBUTE, true)
	-- A gamepad's selection is its hover.
	local function enter()
		if hovered == mode then
			return
		end
		if playable(mode) then
			Sfx.Play("UI_Hover")
		end
		hovered = mode
		local entry = cards[mode]
		if entry and playable(mode) then
			UiTheme.Tween(entry.pop, POP_SECONDS, { Scale = HOVER_SCALE }, Enum.EasingStyle.Back)
			sweep(card)
		end
		paintCards()
	end
	local function leave()
		local entry = cards[mode]
		if entry and entry.pop.Scale ~= 1 then
			UiTheme.Tween(entry.pop, POP_SECONDS, { Scale = 1 })
		end
		if hovered == mode then
			hovered = nil
			paintCards()
		end
	end
	janitor:Add(hit.MouseEnter:Connect(enter), "Disconnect")
	janitor:Add(hit.SelectionGained:Connect(enter), "Disconnect")
	janitor:Add(hit.MouseLeave:Connect(leave), "Disconnect")
	janitor:Add(hit.SelectionLost:Connect(leave), "Disconnect")
	janitor:Add(hit.MouseButton1Down:Connect(function()
		local entry = cards[mode]
		if entry and playable(mode) then
			UiTheme.Tween(entry.pop, PRESS_SECONDS, { Scale = PRESS_SCALE })
		end
	end), "Disconnect")
	janitor:Add(hit.Activated:Connect(function()
		local follower = party.size > 1 and not party.leader
		if not playable(mode) or follower then
			UiMotion.Shake(card)
			Sfx.Play("ErrorSound")
			local notifications = Loader.NotificationController
			if follower and notifications then
				notifications:Show("Only your party leader can pick the mode", "error")
			end
			return
		end
		selected = mode
		picked = true
		local entry = cards[mode]
		if entry then
			entry.pop.Scale = PRESS_SCALE
			UiTheme.Tween(entry.pop, POP_SECONDS, { Scale = if hovered == mode then HOVER_SCALE else 1 }, Enum.EasingStyle.Back)
		end
		-- The grid picks the mode; the home page's PLAY queues it, so playing is the same one button every time.
		Sfx.Play("UI_Pop")
		paintCards()
		local playHere = Loader.PlayHereController
		if playHere then
			playHere:ShowTab("Home")
		end
	end), "Disconnect")
	local stroke = card:FindFirstChild("select_stroke")
	local info = card:FindFirstChild("info_text")
	local badge = card:FindFirstChild("queue_badge")
	local badgeText = badge and badge:FindFirstChild("badge_text")
	local colorImage = card:GetAttribute("ColorImage")
	local hoverImage = card:GetAttribute("HoverImage")
	local dot = badge and badge:FindFirstChild("live_dot")
	local art = card:FindFirstChild("art")
	local artObject = if art and art:IsA("GuiObject") then art else nil
	cards[mode] = {
		root = card,
		mode = mode,
		check = check,
		pop = UiTheme.New("UIScale", { Name = "Selected" }, card),
		stroke = if stroke and stroke:IsA("UIStroke") then stroke else nil,
		info = if info and info:IsA("TextLabel") then info else nil,
		lock = card:FindFirstChild("lock_icon") :: GuiObject?,
		badge = if badge and badge:IsA("GuiObject") then badge else nil,
		badgeText = if badgeText and badgeText:IsA("TextLabel") then badgeText else nil,
		colorImage = if type(colorImage) == "string" then colorImage else card.Image,
		hoverImage = if type(hoverImage) == "string" then hoverImage else nil,
		dot = if dot and dot:IsA("GuiObject") then dot else nil,
		art = artObject,
		artHome = if artObject then artObject.Position else UDim2.new(),
	}
	if badge and badge:IsA("GuiObject") then
		badge.Visible = false
	end
	if stroke and stroke:IsA("UIStroke") then
		stroke.Transparency = 1
	end
end

local function paintTraining()
	local inParty = party.size > 1
	local label = trainingText
	if label then
		label.Text = if inParty
			then string.format(PARTY_BOTS_TEXT, if party.bots then SHORT_NAMES[party.bots] or "" else "")
			else trainingDefault
	end
	local button = skillButton
	if button then
		button.Visible = inParty and party.leader
		local text = child(button, "button_text")
		if text and text:IsA("TextLabel") then
			text.Text = string.format(BOT_SKILL_TEXT, string.upper(botSkill))
		end
	end
end

local function refuse(button: GuiObject, text: string)
	UiMotion.Shake(button)
	Sfx.Play("ErrorSound")
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(text, "warn")
	end
end

local function startPartyBots(button: GuiObject)
	if not party.leader then
		refuse(button, LEADER_ONLY_TEXT)
		return
	end
	if not party.bots then
		refuse(button, NO_PARTY_MODE_TEXT)
		return
	end
	Sfx.Play("UI_Pop")
	StartPractice:Fire({ kind = "PartyBots", difficulty = botSkill })
	local open = LobbyPanels.Current()
	if open then
		LobbyPanels.Close(open)
	end
end

-- Features the next (`step` 1) or previous (-1) mode the player can queue, in the grid's order.
local function stepMode(step: number, from: GuiObject?)
	if party.size > 1 and not party.leader then
		if from then
			refuse(from, "Only your party leader can pick the mode")
		end
		return
	end
	local at = table.find(FEATURED_ORDER, featuredMode()) or 1
	for _ = 1, #FEATURED_ORDER do
		at = (at - 1 + step) % #FEATURED_ORDER + 1
		local mode = FEATURED_ORDER[at]
		if playable(mode) and not RoundConfig.Modes[mode].comingSoon then
			selected = mode
			picked = true
			Sfx.Play("UI_Pop")
			paintCards()
			return
		end
	end
end

function QueueController:StepMode(step: number)
	stepMode(step)
end

local function bindHome(background: Instance)
	local home = child(background, "home_page")
	local slot = child(home, "featured")
	local sample = child(slot, "featured_card")
	if not home or not slot or not sample or not sample:IsA("GuiObject") then
		log:WarnOnce("home_page", "%s/.../background/home_page/featured/featured_card is missing; the Play home page is not bound", MODES_GUI)
		return
	end
	featuredSlot = slot
	featuredHome = { anchor = sample.AnchorPoint, position = sample.Position, size = sample.Size }
	sample:Destroy()
	for _, art in featuredArt do
		for _, name in FEATURED_HIDDEN do
			local part = art:FindFirstChild(name)
			if part and part:IsA("GuiObject") then
				part.Visible = false
			elseif part and part:IsA("UIStroke") then
				part.Transparency = 1
			end
		end
		art.Name = "featured_card"
	end
	-- ◀ ▶ (LB / RB on a gamepad, a swipe on a phone) flip through the modes without leaving the home page.
	for name, step in { mode_prev = -1, mode_next = 1 } do
		local arrow = child(slot, name)
		if not arrow or not arrow:IsA("GuiButton") then
			continue
		end
		UiMotion.Button(arrow)
		janitor:Add(arrow.Activated:Connect(function()
			stepMode(step, arrow)
		end), "Disconnect")
	end
	local swipeFrom: number? = nil
	janitor:Add(slot.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.Touch then
			swipeFrom = input.Position.X
		end
	end), "Disconnect")
	janitor:Add(slot.InputEnded:Connect(function(input: InputObject)
		local from = swipeFrom
		if input.UserInputType ~= Enum.UserInputType.Touch or not from then
			return
		end
		swipeFrom = nil
		local moved = input.Position.X - from
		if math.abs(moved) >= slot.AbsoluteSize.X * SWIPE_SHARE then
			stepMode(if moved < 0 then 1 else -1)
		end
	end), "Disconnect")
	local playBackground = child(home, "play_background")
	local playButton = child(playBackground, "play_button")
	if playBackground and playBackground:IsA("GuiObject") then
		UiMotion.Breathe(playBackground)
	end
	if playButton and playButton:IsA("GuiButton") then
		UiMotion.Button(playButton)
		janitor:Add(playButton.Activated:Connect(function()
			if party.size > 1 and not party.leader then
				refuse(playButton, LEADER_ONLY_TEXT)
				return
			end
			local mode = featuredMode()
			if not playable(mode) then
				refuse(playButton, describe(mode))
				return
			end
			selected = mode
			play()
		end), "Disconnect")
	end
end

local function bindModes()
	local gui = ClientReady.WaitForGui(MODES_GUI)
	local root = child(gui, "Game_Modes")
	local background = child(root, "background")
	if not root or not background then
		log:WarnOnce("Game_Modes", "%s/Game_Modes/background is missing; the Play menu is not bound", MODES_GUI)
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
				if card:IsA("ImageLabel") then
					featuredArt[mode] = card:Clone()
				end
				bindCard(card, mode, checkTemplate)
			end
		end
	end
	bindHome(background)
	local close = child(background, "close")
	if close then
		janitor:Add(close.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	-- Training Camp is a practice match against the bot, not a queue mode, so it starts straight away; a party gets
	-- VS BOTS from the same button.
	local training = child(background, "training_button")
	if training and training:IsA("GuiButton") then
		UiMotion.Button(training)
		local label = child(training, "button_text")
		if label and label:IsA("TextLabel") then
			trainingText = label
			trainingDefault = label.Text
		end
		janitor:Add(training.Activated:Connect(function()
			if party.size > 1 then
				startPartyBots(training)
				return
			end
			Sfx.Play("UI_Pop")
			StartPractice:Fire({ kind = "Bot" })
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	local skill = child(background, "bots_difficulty")
	if skill and skill:IsA("GuiButton") then
		skillButton = skill
		UiMotion.Button(skill)
		janitor:Add(skill.Activated:Connect(function()
			local index = table.find(BOT_SKILLS, botSkill) or 0
			botSkill = BOT_SKILLS[index % #BOT_SKILLS + 1]
			Sfx.Play("UI_Pop")
			paintTraining()
		end), "Disconnect")
	end
	paintTraining()
	local toggle = child(background, "scope_toggle")
	if toggle and toggle:IsA("GuiObject") then
		scopeToggle = toggle
		for side, name in SCOPE_BUTTONS do
			local button = child(toggle, name)
			if button and button:IsA("GuiButton") then
				scopeButtons[side] = button
				UiMotion.Button(button)
				janitor:Add(button.Activated:Connect(function()
					pickScope(side)
				end), "Disconnect")
			end
		end
	end
	-- Picking a card queues at once; the old PLAY button stays hidden if the screen still has it.
	local playBackground = child(background, "button_background")
	if playBackground and playBackground:IsA("GuiObject") then
		playBackground.Visible = false
	end
	LobbyPanels.Register(PANEL_NAME, {
		open = openModes,
		close = closeModes,
		root = function()
			return modesRoot
		end,
		tabs = function(step: number)
			local playHere = Loader.PlayHereController
			if playHere then
				playHere:StepTab(step)
			end
		end,
	})
end

local function bindSearch()
	local gui = ClientReady.WaitForGui(SEARCH_GUI)
	local root = child(gui, "Searching_For_Players")
	local background = child(root, "Background")
	if not root or not background then
		log:WarnOnce(
			"Searching_For_Players",
			"%s/Searching_For_Players/Background is missing; the queue search screen is not bound",
			SEARCH_GUI
		)
		return
	end
	root.Visible = false
	searchRoot = root
	searchMode = child(background, "duel_label")
	searchTime = child(background, "Time")
	searchTitle = child(background, "Title")
	local slots = child(background, "slots")
	local slot = child(slots, "slot")
	if slots and slots:IsA("Frame") and slot and slot:IsA("GuiObject") then
		slot.Visible = false
		searchSlots = slots
		slotTemplate = slot
	end
	local close = child(background, "Close_button")
	if close then
		UiMotion.Button(close)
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
	for _, pair in { { data.localSizes, localQueued }, { data.globalSizes, globalQueued } } do
		if type(pair[1]) == "table" then
			for mode, size in pair[1] do
				pair[2][mode] = if type(size) == "number" then size else 0
			end
		end
	end
	if type(data.fits) == "table" then
		for mode, ok in data.fits do
			fits[mode] = ok == true
		end
	end
	party.size = if type(data.party) == "number" then data.party else 1
	party.leader = data.leader ~= false
	party.bots = GameModes.Parse(data.partyBots)
	canGlobal = data.canGlobal == true
	localBusy = data.localBusy == true
	-- The server's choice (where the player is queued, or last queued) until the player picks a side here.
	if not canGlobal then
		scope = "Local"
	elseif (queue.inQueue or not scopePicked) and (data.scope == "Local" or data.scope == "Global") then
		scope = data.scope
	end
	if queue.inQueue and CARD_MODES[`Mode_{queue.mode}`] ~= nil then
		selected = queue.mode
	end
	paintCards()
	paintSearch()
	paintTraining()
end

-- VS BOTS for my party at the skill picked on the Play menu; `from` shakes when it can't start.
function QueueController:StartPartyBots(from: GuiObject)
	startPartyBots(from)
end

function QueueController:Init() end

local function bindHudChip()
	ClientReady.BindGui(HUD_NAME, function(gui: Instance)
		local chip = gui:FindFirstChild("mode_chip", true)
		hudChip = if chip and chip:IsA("TextLabel") then chip else nil
		paintCards()
	end)
end

function QueueController:Start()
	bindModes()
	bindSearch()
	bindHudChip()

	janitor:Add(QueueState.OnClientEvent:Connect(applyQueue), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		inMatch = data.phase ~= "Lobby" and RoundView.InMatch(data, Players.LocalPlayer.UserId)
		-- Only while it is open: closing it again mid-close restarts the close animation.
		if inMatch and LobbyPanels.Current() == PANEL_NAME then
			LobbyPanels.Close(PANEL_NAME)
		end
		paintSearch()
	end), "Disconnect")

	local nextPaint = 0
	janitor:Add(RunService.Heartbeat:Connect(function()
		local now = os.clock()
		local pulse = 0.5 + 0.5 * math.sin(now * math.pi * 2 / DOT_PULSE_SECONDS)
		for _, card in cards do
			if card.dot and card.badge and card.badge.Visible then
				card.dot.BackgroundTransparency = 0.45 * pulse
			end
		end
		if not queue.inQueue or now < nextPaint then
			return
		end
		nextPaint = now + REPAINT_SECONDS
		paintSearch()
	end), "Disconnect")

	RequestQueue:Fire({})
end

return QueueController
