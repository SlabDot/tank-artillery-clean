--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local RoundConfig = require("@game/ReplicatedStorage/Shared/Config/Match/RoundConfig")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local GuideGate = require("@game/ReplicatedStorage/Shared/Util/Match/GuideGate")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local SpectateConfig = require("@game/ReplicatedStorage/Shared/Config/Match/SpectateConfig")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")
local AvatarPortrait = require("../../Arena/View/AvatarPortrait")

local RequestRooms = Packet("RequestRooms")
local RoomState = Packet("RoomState")
local RoomAction = Packet("RoomAction")
local Challenge = Packet("Challenge")
local ChallengeOffer = Packet("ChallengeOffer")
local ChallengeRespond = Packet("ChallengeRespond")
local JoinQueue = Packet("JoinQueue")
local PartyInvite = Packet("PartyInvite")
local PartyState = Packet("PartyState")
local QueueState = Packet("QueueState")
local WatchMatch = Packet("WatchMatch")
local WatchList = Packet("WatchList")
local RequestWatchList = Packet("RequestWatchList")

local MODES_GUI = "QueueGameModes"
local MODES_PANEL = "GameModes"
local CHALLENGE_GUI = "LobbyChallenge"
-- The ONLINE tab is the mode grid QueueController binds; these are its parts. The party bar shows on the home page too.
local ONLINE_PARTS = { "Mode_FFA", "first_row", "second_row", "selected_text", "party_bar", "party_open" }
local HOME_PARTS: { [string]: boolean } = { party_bar = true, party_open = true }
local ICON_LEAN_SECONDS = 0.2
local ICON_HOVER_ROTATION = 4
local ICON_POP = 1.15
local HOME_POP = 1.05
-- The home page's rows, and the page each one opens.
local HOME_LINKS: { [string]: string } = {
	link_campaign = "Campaign",
	link_daily = "Daily",
	link_challenges = "Challenges",
	link_server = "Here",
}
local CREATE_MODES = { "Duel", "Teams", "Teams3", "Teams4", "FFA" }
local IN_MATCH_ATTRIBUTE = "InMatch"
local QUEUE_MODE_ATTRIBUTE = "QueueMode"
local QUEUE_SCOPE_ATTRIBUTE = "QueueScope"
local ROOM_ATTRIBUTE = "RoomId"
local GUIDE_ATTRIBUTE = "LobbyGuide"
local WATCHED = { IN_MATCH_ATTRIBUTE, QUEUE_MODE_ATTRIBUTE, QUEUE_SCOPE_ATTRIBUTE, ROOM_ATTRIBUTE, GUIDE_ATTRIBUTE }
local UNPICKED = Color3.fromRGB(110, 116, 132)
local BOTS_ON = Color3.fromRGB(170, 95, 255)
-- In the create popup every choice reads the same way: the picked one blue, the rest grey, green kept for CREATE.
local CREATE_PICKED = Color3.fromRGB(60, 150, 255)
-- The tab bar is a slider: a green `pill` glides under the open tab, the closed ones fade back.
local TAB_ORDER = { "tab_here", "tab_online", "tab_campaign", "tab_daily", "tab_challenges" }
local TAB_IDS: { [string]: string } = {
	tab_here = "Here",
	tab_online = "Online",
	tab_campaign = "Campaign",
	tab_daily = "Daily",
	tab_challenges = "Challenges",
}
local TAB_FADE = 0.5
local EVEN_SIZE = "EvenSize"
-- Row text fills this share of its box, on one line, so every row's names and lines match in size.
local ROW_TEXT_FILL = 0.72
-- A room row's name and player count reach to its buttons: past JOIN on others' rooms, short of LEAVE/BOTS/START on
-- your own.
local ROOM_TEXT_WIDE = 0.54
local ROOM_TEXT_NARROW = 0.3
local TIMER_PAINT_SECONDS = 0.25
-- How long the room view stays as it was while the panel closes for its match.
local START_HOLD_SECONDS = 2
-- The room timer turns red and pops every second for its last this-many seconds.
local TIMER_URGENT_SECONDS = 10
-- A seat's name grows to this share of its box at most, so short and long names come out about the same size.
local SEAT_NAME_FILL = 0.85
local ROW_TEXT = { "title_text", "info_text", "name_text", "status_text" }
local PILL_SECONDS = 0.22
local SEAT_FILLED = Color3.fromRGB(46, 50, 68)
local SEAT_OPEN = Color3.fromRGB(32, 34, 46)
local SEAT_RING = Color3.fromRGB(120, 126, 150)
local SIDE_ONE = Color3.fromRGB(60, 150, 255)
local SIDE_TWO = Color3.fromRGB(255, 80, 70)
local TEXT_WIDTH = 0.38
local TEXT_WIDE = 0.65
local THUMB = Enum.ThumbnailType.HeadShot
local THUMB_SIZE = Enum.ThumbnailSize.Size100x100

type RoomView = {
	id: number,
	hostId: number,
	hostName: string,
	-- A bot host's outfit (a bot-hosted game, MatchmakingConfig.Rooms.BotRooms); nil for a player.
	hostLook: any?,
	mode: string,
	friends: boolean,
	bots: boolean,
	max: number,
	members: { { userId: number, name: string, team: number?, look: any? } },
	-- Seconds until the room starts by itself, as sent; `startsAt` is when that is on this client's clock.
	startsIn: number?,
	startsAt: number?,
}

-- A match in progress on this server that this player may watch (WatchService).
type LiveGame = { matchId: number, mode: string, players: number, alive: number, userIds: { number } }

-- The Play menu's tabs: PLAY HERE (this lobby's games, made by players, and everyone here, with one-tap 1v1
-- challenges), ONLINE (QueueController's mode grid) and CAMPAIGN (CampaignController). The server decides every join,
-- start and challenge.
local PlayHereController = {}

local log = Log.new("PlayHereController")
local janitor = Janitor.new()
local listJanitor = Janitor.new()
-- The games list's row buttons: cleaned only when the rows are rebuilt, since a repaint may keep them.
local rowJanitor = Janitor.new()
local background: Instance? = nil
local herePage: GuiObject? = nil
local homePage: GuiObject? = nil
local roomList: Instance? = nil
local roomTemplate: GuiObject? = nil
local peopleList: Instance? = nil
local personTemplate: GuiObject? = nil
local createPanel: GuiObject? = nil
local offerRoot: GuiObject? = nil
local rooms: { RoomView } = {}
local liveGames: { LiveGame } = {}
local localSizes: { [string]: number } = {}
local partyIds: { [number]: boolean } = {}
local partyLeader = true
-- Simulated party members (`/party fill`) never take a seat, so only real ones count towards a game's free seats.
local partyReal = 1
local roomView: GuiObject? = nil
local seatTemplate: GuiObject? = nil
local offerRoom: number? = nil
local thumbs: { [number]: string } = {}
local watching: { [Player]: { RBXScriptConnection } } = {}
local tab = "Home"
-- The pill's authored width as a share of a tab's, so it keeps fitting when the tabs are resized.
local pillShare: number? = nil
local TERRAIN_UNPICKED_FADE = 0.35
-- `terrain` indexes ArenaConfig.MapStyles.
local pick = { mode = "Teams", friends = false, bots = true, terrain = 1 }
local offerFrom: number? = nil
local offerUntil = 0
-- The games list's rows, for the countdown in each one's player count.
local timedRows: { { row: Instance, room: RoomView } } = {}
-- What the games list's rows were last built from (roomsSignature), so an unchanged list is left alone.
local builtSignature = ""
local lastRoomId: number? = nil
local holdUntil = 0
local shownSecond = -1
local timerStyle = ""
-- The members the room view last showed, so a seat that just filled pops.
local seenRoomId: number? = nil
local seenMembers: { [number]: boolean } = {}
-- Seat names already resizing with their box (the first seat is the template, reused every paint).
local fittedNames: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function find(parent: Instance?, name: string): any
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function setText(parent: Instance?, name: string, value: string, style: string?)
	local label = find(parent, name)
	if label and label:IsA("TextLabel") then
		label.Text = value
		if style then
			TextStyle.Apply(label, style)
		end
	end
end

local function show(parent: Instance?, name: string, visible: boolean)
	local item = find(parent, name)
	if item and item:IsA("GuiObject") then
		item.Visible = visible
	end
end

local function modeName(mode: string): string
	local config = (RoundConfig.Modes :: any)[mode]
	return if config then string.upper(config.name) else string.upper(mode)
end

local function levelOf(player: Player): number
	local data = player:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	return (PlayerLevel.FromXp(if xp and xp:IsA("NumberValue") then xp.Value else 0))
end

local function headshot(userId: number, image: ImageLabel?)
	if not image then
		return
	end
	local cached = thumbs[userId]
	if cached then
		image.Image = cached
		return
	end
	task.spawn(function()
		local ok, content = pcall(function()
			return Players:GetUserThumbnailAsync(userId, THUMB, THUMB_SIZE)
		end)
		if ok and content then
			thumbs[userId] = content
			if image.Parent then
				image.Image = content
			end
		end
	end)
end

-- A bot (with an outfit) shows it in the avatar's authored AvatarView; a player shows their headshot.
local function portrait(userId: number, look: any?, image: ImageLabel?)
	if not image then
		return
	end
	if type(look) == "table" or image:FindFirstChild("AvatarView") then
		AvatarPortrait.Fill(image, userId, look)
	else
		headshot(userId, image)
	end
end

-- A label's height before any UIScale above it. A UITextSizeConstraint is in those units (UIScale multiplies the text
-- after), so a cap taken from AbsoluteSize while the panel's open pop was still small kept the text tiny for good.
local function unscaledHeight(label: GuiObject): number
	local scale = 1
	local node: Instance? = label
	while node and node:IsA("GuiObject") do
		local own = node:FindFirstChildOfClass("UIScale")
		if own and own.Scale > 0 then
			scale *= own.Scale
		end
		node = node.Parent
	end
	return label.AbsoluteSize.Y / scale
end

local function partySize(): number
	local count = 0
	for _ in partyIds do
		count += 1
	end
	return count
end

-- A party member the leader brings along: the leader makes, joins, leaves and invites for the whole party.
local function follower(): boolean
	return partySize() > 1 and not partyLeader
end

-- Says straight away why a game can't be made, joined or left; the server checks again (and says why) for the rest.
-- `leaderAction` is something only a party's leader may do, so a member gets a LEAVE PARTY button with the note.
local function blocked(leaderAction: boolean?): boolean
	local player = Players.LocalPlayer
	local reason = if GuideGate.Busy(player) then "Finish the tutorial first"
		elseif player:GetAttribute(IN_MATCH_ATTRIBUTE) == true then "You're in a match - finish it first"
		else nil
	local action: string? = nil
	if not reason and leaderAction and partySize() > 1 and not partyLeader then
		reason, action = "Only your party leader can do that", "LeaveParty"
	end
	if not reason then
		return false
	end
	Sfx.Play("ErrorSound")
	local notes = Loader.NotificationController
	if notes then
		notes:Show(reason, "warn", nil, action)
	end
	return true
end

local function connect(button: Instance?, onClick: () -> (), scope: any?)
	if button and button:IsA("GuiButton") then
		UiMotion.Button(button)
		local holder = scope or janitor
		holder:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

local function clearRows(holder: Instance?, name: string, keep: GuiObject?)
	local children: { Instance } = if holder then holder:GetChildren() else {}
	for _, child in children do
		if child.Name == name and child ~= keep then
			child:Destroy()
		end
	end
end

local function roomOfMine(): RoomView?
	local id = Players.LocalPlayer:GetAttribute(ROOM_ATTRIBUTE)
	for _, room in rooms do
		if room.id == id then
			return room
		end
	end
	return nil
end

local function formatClock(seconds: number): string
	local whole = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", whole // 60, whole % 60)
end

local function secondsLeft(room: RoomView): number
	return if room.startsAt then room.startsAt - os.clock() else 0
end

-- Out of time, a room starts as soon as it has two tanks: bots, or a second player.
local function canStart(room: RoomView): boolean
	return room.bots or #room.members > 1
end

local function roomInfo(room: RoomView): string
	local left = secondsLeft(room)
	local timer = if left > 0 then `  {formatClock(left)}` else ""
	return `{#room.members} / {room.max} PLAYERS{if room.friends then "  FRIENDS ONLY" else ""}{timer}`
end

local function paintRoomTimer(room: RoomView)
	local view = roomView
	if not view then
		return
	end
	local left = secondsLeft(room)
	local full = #room.members >= room.max
	show(view, "timer_text", left > 0)
	local timer = find(view, "timer_text")
	local second = math.ceil(left)
	if left > 0 and timer and second ~= shownSecond then
		shownSecond = second
		local urgent = second <= TIMER_URGENT_SECONDS
		local style = if urgent then "Red" else "Blue"
		setText(view, "timer_text", formatClock(left), if style ~= timerStyle then style else nil)
		timerStyle = style
		if urgent then
			UiMotion.Pop(timer, 1.25)
		end
	end
	setText(view, "waiting_text", if left > 0 then "STARTS WHEN THE TIMER ENDS"
		elseif canStart(room) then "STARTING..."
		else "WAITING FOR PLAYERS...")
	setText(view, "hint_text", if follower() then "YOUR PARTY LEADER RUNS THIS GAME"
		elseif full then "ALL SEATS FULL!"
		elseif left <= 0 and canStart(room) then "STARTING..."
		elseif left > 0 and room.bots then "INVITE PLAYERS → BOTS FILL THE REST AT 0:00"
		else "INVITE PLAYERS FROM THE LIST →")
end

-- The open game's own lobby, in place of the games list: every seat with its player (or open), sides for team
-- modes, and the host's BOTS and START.
local function paintRoomView(room: RoomView)
	local view, template = roomView, seatTemplate
	if not view or not template then
		return
	end
	local me = Players.LocalPlayer
	local host = room.hostId == me.UserId
	local teams = GameModes.IsTeams(room.mode :: any)
	setText(view, "room_title", if host then `YOUR {modeName(room.mode)}` else `{string.upper(room.hostName)}'S {modeName(room.mode)}`)
	setText(view, "chip_text", if room.friends then "FRIENDS ONLY" else "ANYONE CAN JOIN")
	show(view, "side_left", teams)
	show(view, "side_right", teams)
	-- Seats run in rows of two: side 1 on the left and side 2 on the right in team modes.
	-- `false` marks an open seat.
	local order: { any } = {}
	if teams then
		local sides: { { { userId: number, name: string } } } = { {}, {} }
		for _, member in room.members do
			table.insert(sides[if member.team == 2 then 2 else 1], member)
		end
		for index = 1, math.ceil(room.max / 2) do
			table.insert(order, sides[1][index] or false)
			table.insert(order, sides[2][index] or false)
		end
	else
		for index = 1, room.max do
			table.insert(order, room.members[index] or false)
		end
	end
	local holder = template.Parent :: Instance
	clearRows(holder, "seat", template)
	local rows = math.ceil(room.max / 2)
	local grid = holder:FindFirstChildOfClass("UIGridLayout")
	if grid then
		local gap = if rows > 3 then 0.03 else 0.06
		grid.CellPadding = UDim2.fromScale(0.04, gap)
		grid.CellSize = UDim2.fromScale(0.48, (1 - gap * (rows - 1)) / rows)
	end
	for index, member in order do
		local seat = if index == 1 then template else template:Clone()
		seat.LayoutOrder = index
		seat.Visible = true
		local filled = member ~= false
		local who = if filled then member else nil
		local ring = seat:FindFirstChild("ring")
		if ring and ring:IsA("UIStroke") then
			ring.Color = if not teams then SEAT_RING elseif index % 2 == 1 then SIDE_ONE else SIDE_TWO
		end
		seat.BackgroundColor3 = if filled then SEAT_FILLED else SEAT_OPEN
		show(seat, "avatar", filled)
		show(seat, "name_text", filled)
		show(seat, "empty_text", not filled)
		show(seat, "host_icon", who ~= nil and who.userId == room.hostId)
		if who then
			setText(seat, "name_text", string.upper(who.name))
			portrait(who.userId, who.look, find(seat, "avatar"))
		end
		seat.Parent = holder
		local name = find(seat, "name_text")
		local limit = name and name:FindFirstChildOfClass("UITextSizeConstraint")
		if limit and not fittedNames[name] then
			fittedNames[name] = true
			local function fit()
				limit.MaxTextSize = math.max(1, math.floor(unscaledHeight(name) * SEAT_NAME_FILL))
			end
			name:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
			fit()
		end
		if who and seenRoomId == room.id and not seenMembers[who.userId] then
			UiMotion.Pop(seat, 1.12)
			Sfx.Play("UI_Pop")
		end
	end
	seenRoomId = room.id
	table.clear(seenMembers)
	for _, member in room.members do
		seenMembers[member.userId] = true
	end
	show(view, "bots_button", host)
	show(view, "start_button", host)
	show(view, "waiting_text", not host)
	show(view, "leave_button", not follower())
	local bots = find(view, "bots_button")
	if bots and bots:IsA("ImageButton") then
		bots.ImageColor3 = if room.bots then BOTS_ON else UNPICKED
		setText(bots, "button_text", if room.bots then "BOTS: ON" else "BOTS: OFF")
	end
	paintRoomTimer(room)
end

-- Every row label grows to the same share of its box, on one line, so short names and lines all match; one too long
-- for its box shrinks just enough to fit rather than ending in "..." (a narrow window cut "EPIC'S FFA" to "EPIC'S...").
local function fitRowText(row: Instance, template: Instance?)
	for _, name in ROW_TEXT do
		local label = row:FindFirstChild(name, true)
		if not label or not label:IsA("TextLabel") then
			continue
		end
		local cap = label:FindFirstChildOfClass("UITextSizeConstraint") or Instance.new("UITextSizeConstraint")
		cap.Parent = label
		-- A fresh clone has no size until it is parented, so its cap comes from the template's label first; without
		-- it the text drew a frame at full size and then snapped down.
		local source = template and template:FindFirstChild(name, true)
		local function fit()
			local height = unscaledHeight(label)
			if height <= 0 and source and source:IsA("GuiObject") then
				height = unscaledHeight(source)
			end
			if height > 0 then
				cap.MaxTextSize = math.max(1, math.floor(height * ROW_TEXT_FILL))
			end
		end
		-- TextWrapped is left on: turning it off after TextScaled makes Roblox turn TextScaled off again, and every
		-- row label then sat at its authored size and ran under the buttons.
		label.TextScaled = true
		label.TextTruncate = Enum.TextTruncate.None
		label:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		fit()
	end
end

-- The row's WATCH button: `watch_button`, or, in a place without one yet, its JOIN button relabelled.
local function watchButton(row: Instance): GuiButton?
	local found = find(row, "watch_button")
	if found and found:IsA("GuiButton") then
		return found
	end
	log:WarnOnce(`{row.Name}/watch_button`, "%s has no watch_button; its join_button says WATCH instead", row.Name)
	local join = find(row, "join_button")
	if join and join:IsA("GuiButton") then
		setText(join, "button_text", "WATCH")
		return join
	end
	return nil
end

local function startWatching(matchId: number)
	if blocked() then
		return
	end
	Sfx.Play("UI_Pop")
	WatchMatch:Fire({ matchId = matchId })
	LobbyPanels.Close(MODES_PANEL)
end

local function bindWatch(row: Instance, matchId: number)
	local button = watchButton(row)
	if button then
		button.Visible = true
		connect(button, function()
			startWatching(matchId)
		end, rowJanitor)
	end
end

local function liveGameOf(userId: number): LiveGame?
	for _, game in liveGames do
		if table.find(game.userIds, userId) then
			return game
		end
	end
	return nil
end

local function paintLiveGames(holder: Instance, template: GuiObject)
	for index, game in liveGames do
		local row = template:Clone()
		row.Name = "room_row"
		row.Visible = true
		row.LayoutOrder = #rooms + index
		fitRowText(row, template)
		local ring = row:FindFirstChildOfClass("UIStroke")
		if ring then
			ring.Enabled = false
		end
		setText(row, "title_text", `LIVE · {modeName(game.mode)}`)
		setText(row, "info_text", `{game.alive} / {game.players} TANKS LEFT`)
		for _, name in { "title_text", "info_text" } do
			local label = find(row, name)
			if label and label:IsA("GuiObject") then
				label.Size = UDim2.fromScale(ROOM_TEXT_WIDE, label.Size.Y.Scale)
			end
		end
		for _, name in { "friends_icon", "join_button", "start_button", "bots_button", "leave_button" } do
			show(row, name, false)
		end
		portrait(game.userIds[1] or 0, nil, find(row, "avatar"))
		bindWatch(row, game.matchId)
		row.Parent = holder
	end
end

-- Everything the room and live-game rows show apart from their timers, so a repaint can tell whether to rebuild them.
local function roomsSignature(mine: RoomView?): string
	local parts = { if mine then tostring(mine.id) else "", tostring(partyReal), tostring(follower()) }
	for _, room in rooms do
		table.insert(
			parts,
			`r{room.id}:{room.hostId}:{room.hostName}:{room.mode}:{#room.members}/{room.max}:{room.friends}:{room.bots}`
		)
	end
	for _, game in liveGames do
		table.insert(parts, `g{game.matchId}:{game.mode}:{game.alive}/{game.players}:{game.userIds[1] or 0}`)
	end
	return table.concat(parts, "|")
end

local function paintRooms()
	local holder, template = roomList, roomTemplate
	if not holder or not template then
		return
	end
	local me = Players.LocalPlayer
	local mine = roomOfMine()
	show(herePage, "games", mine == nil)
	if roomView then
		roomView.Visible = mine ~= nil
	end
	if mine then
		paintRoomView(mine)
	end
	show(find(herePage, "games"), "empty_text", #rooms == 0 and #liveGames == 0)
	show(find(herePage, "games"), "create_button", mine == nil)
	-- Rows are only rebuilt when what they show has changed: a rebuild reloads every avatar and refits every label,
	-- which flickered on each refresh. Timers tick in place (paintTimers).
	local signature = roomsSignature(mine)
	if signature == builtSignature and #timedRows > 0 and timedRows[1].row.Parent == holder then
		return
	end
	builtSignature = signature
	rowJanitor:Cleanup()
	clearRows(holder, "room_row", template)
	table.clear(timedRows)
	for index, room in rooms do
		local row = template:Clone()
		row.Name = "room_row"
		row.Visible = true
		fitRowText(row, template)
		local isMine = mine ~= nil and mine.id == room.id
		local host = room.hostId == me.UserId
		row.LayoutOrder = if isMine then 0 else index
		row.BackgroundColor3 = if isMine then Color3.fromRGB(40, 92, 60) else Color3.fromRGB(46, 50, 68)
		local ring = row:FindFirstChildOfClass("UIStroke")
		if ring then
			ring.Enabled = isMine
		end
		local owner = if host then "YOUR" else `{string.upper(room.hostName)}'S`
		setText(row, "title_text", `{owner} {modeName(room.mode)}`)
		for _, name in { "title_text", "info_text" } do
			local label = find(row, name)
			if label and label:IsA("GuiObject") then
				label.Size = UDim2.fromScale(if isMine then ROOM_TEXT_NARROW else ROOM_TEXT_WIDE, label.Size.Y.Scale)
			end
		end
		setText(row, "info_text", roomInfo(room))
		table.insert(timedRows, { row = row :: Instance, room = room })
		show(row, "friends_icon", false)
		portrait(room.hostId, room.hostLook, find(row, "avatar"))
		show(row, "join_button", not isMine and not follower() and room.max - #room.members >= partyReal)
		show(row, "start_button", isMine and host)
		show(row, "bots_button", isMine and host)
		show(row, "leave_button", isMine and not follower())
		local bots = find(row, "bots_button")
		if bots and bots:IsA("ImageButton") then
			bots.ImageColor3 = if room.bots then BOTS_ON else UNPICKED
			setText(bots, "button_text", if room.bots then "BOTS: ON" else "BOTS: OFF")
		end
		local leave = find(row, "leave_button")
		if leave and leave:IsA("GuiObject") then
			leave.Position = UDim2.fromScale(if host then 0.595 else 0.97, 0.5)
		end
		local roomId, botsOn = room.id, room.bots
		connect(find(row, "join_button"), function()
			if blocked(true) then
				return
			end
			Sfx.Play("UI_Pop")
			RoomAction:Fire({ action = "join", roomId = roomId })
		end, rowJanitor)
		connect(find(row, "start_button"), function()
			Sfx.Play("UI_Pop")
			RoomAction:Fire({ action = "start" })
		end, rowJanitor)
		connect(find(row, "bots_button"), function()
			RoomAction:Fire({ action = "bots", bots = not botsOn })
		end, rowJanitor)
		connect(find(row, "leave_button"), function()
			lastRoomId = nil
			RoomAction:Fire({ action = "leave" })
		end, rowJanitor)
		row.Parent = holder
	end
	if mine == nil then
		paintLiveGames(holder, template)
	end
end

type Status = { text: string, style: string, join: string?, free: boolean }

local function statusOf(player: Player): Status
	local level = `LV {levelOf(player)} · `
	if player:GetAttribute(IN_MATCH_ATTRIBUTE) == true then
		return { text = level .. "IN MATCH", style = "Red", free = false }
	end
	local room = player:GetAttribute(ROOM_ATTRIBUTE)
	if room ~= nil and room == Players.LocalPlayer:GetAttribute(ROOM_ATTRIBUTE) then
		return { text = level .. "IN YOUR GAME", style = "Green", free = false }
	end
	if room ~= nil then
		return { text = level .. "IN A GAME", style = "Green", free = false }
	end
	local mode = player:GetAttribute(QUEUE_MODE_ATTRIBUTE)
	if type(mode) == "string" then
		local here = player:GetAttribute(QUEUE_SCOPE_ATTRIBUTE) == "Local"
		local config = (RoundConfig.Modes :: any)[mode]
		local fill = if here and config and localSizes[mode] then ` {localSizes[mode]}/{config.maxPlayers}` else ""
		return { text = `{level}QUEUED {modeName(mode)}{fill}`, style = "Green", join = if here then mode else nil, free = false }
	end
	if GuideGate.Busy(player) then
		return { text = level .. "LEARNING", style = "White", free = false }
	end
	return { text = level .. "LOBBY", style = "White", free = true }
end

local function others(): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player ~= Players.LocalPlayer then
			table.insert(list, player)
		end
	end
	table.sort(list, function(a, b)
		return a.DisplayName < b.DisplayName
	end)
	return list
end

local function paintPeople()
	local holder, template = peopleList, personTemplate
	if not holder or not template then
		return
	end
	clearRows(holder, "player_row", template)
	local people = others()
	setText(herePage, "people_title", `PLAYERS HERE ({#people})`)
	show(find(herePage, "people"), "empty_text", #people == 0)
	for index, player in people do
		local row = template:Clone()
		row.Name = "player_row"
		row.LayoutOrder = index
		row.Visible = true
		fitRowText(row)
		local status = statusOf(player)
		local live = if player:GetAttribute(IN_MATCH_ATTRIBUTE) == true then liveGameOf(player.UserId) else nil
		setText(row, "name_text", string.upper(player.DisplayName))
		setText(row, "status_text", status.text, status.style)
		headshot(player.UserId, find(row, "avatar"))
		-- With no buttons on the row, the name and status take its whole width.
		local width = if status.free or status.join or live then TEXT_WIDTH else TEXT_WIDE
		for _, name in { "name_text", "status_text" } do
			local label = find(row, name)
			if label and label:IsA("GuiObject") then
				label.Size = UDim2.fromScale(width, label.Size.Y.Scale)
			end
		end
		-- In a game of your own, INVITE asks them into it; otherwise it asks them into your party.
		local inRoom = roomOfMine() ~= nil
		show(row, "challenge_button", status.free and not inRoom and not follower())
		show(row, "invite_button", status.free and not follower() and (inRoom or not partyIds[player.UserId]))
		show(row, "join_button", status.join ~= nil)
		show(row, "watch_button", false)
		if live then
			bindWatch(row, live.matchId)
		end
		local userId, mode = player.UserId, status.join
		connect(find(row, "challenge_button"), function()
			if blocked(true) then
				return
			end
			Sfx.Play("UI_Pop")
			Challenge:Fire({ userId = userId })
			show(row, "challenge_button", false)
		end, listJanitor)
		connect(find(row, "invite_button"), function()
			Sfx.Play("UI_Pop")
			if roomOfMine() then
				if blocked(true) then
					return
				end
				RoomAction:Fire({ action = "invite", userId = userId })
			else
				PartyInvite:Fire({ userId = userId })
			end
			show(row, "invite_button", false)
		end, listJanitor)
		connect(find(row, "join_button"), function()
			if mode then
				Sfx.Play("UI_Pop")
				JoinQueue:Fire({ mode = mode, scope = "Local" })
				LobbyPanels.Close(MODES_PANEL)
			end
		end, listJanitor)
		row.Parent = holder
	end
end

local function paintHere()
	if tab ~= "Here" then
		return
	end
	listJanitor:Cleanup()
	paintRooms()
	paintPeople()
end

local function paintTabs(instant: boolean?)
	local root = background
	if not root then
		return
	end
	local home = tab == "Home"
	for _, name in ONLINE_PARTS do
		show(root, name, tab == "Online" or (home and HOME_PARTS[name] == true))
	end
	if herePage then
		herePage.Visible = tab == "Here"
	end
	if homePage then
		homePage.Visible = home
	end
	-- The home page is the menu's front: its title instead of the tab bar, which the other pages share with BACK.
	for name, visible in { title = home, tabs = not home, back_button = not home } do
		local part = root:FindFirstChild(name)
		if part and part:IsA("GuiObject") then
			part.Visible = visible
		end
	end
	show(root, "campaign_page", tab == "Campaign")
	show(root, "daily_page", tab == "Daily")
	show(root, "challenges_page", tab == "Challenges")
	local bar = root:FindFirstChild("tabs")
	local pill = bar and bar:FindFirstChild("pill")
	for _, name in TAB_ORDER do
		local button = bar and bar:FindFirstChild(name)
		if not button then
			continue
		end
		local open = TAB_IDS[name] == tab
		local fade = if open then 0 else TAB_FADE
		local label, icon = button:FindFirstChild("button_text"), button:FindFirstChild("icon")
		if label and label:IsA("TextLabel") then
			label.TextTransparency = fade
		end
		if icon and icon:IsA("ImageLabel") then
			icon.ImageTransparency = fade
		end
		if open and pill and pill:IsA("GuiObject") and button:IsA("GuiObject") then
			local width = button.Size.X.Scale * (pillShare or 1)
			local centre = button.Position.X.Scale + button.Size.X.Scale * (0.5 - button.AnchorPoint.X)
			local goal = UDim2.fromScale(centre + width * (pill.AnchorPoint.X - 0.5), pill.Position.Y.Scale)
			local size = UDim2.fromScale(width, pill.Size.Y.Scale)
			if instant then
				pill.Position = goal
				pill.Size = size
			else
				local motion = TweenInfo.new(PILL_SECONDS, Enum.EasingStyle.Quint)
				TweenService:Create(pill, motion, { Position = goal, Size = size }):Play()
			end
		end
	end
end

-- Each tab label fits its own box, so a short word comes out bigger and reads as the open tab. Every label is capped
-- at the size the tightest one fits, measured again whenever the bar is resized.
local function evenTabText(bar: Instance)
	local labels: { TextLabel } = {}
	for _, name in TAB_ORDER do
		local button = bar:FindFirstChild(name)
		local label = button and button:FindFirstChild("button_text")
		if label and label:IsA("TextLabel") then
			table.insert(labels, label)
			local cap = label:FindFirstChild(EVEN_SIZE)
			if cap then
				cap:Destroy()
			end
		end
	end
	task.defer(function()
		local smallest = math.huge
		for _, label in labels do
			if label.TextBounds.Y > 0 then
				smallest = math.min(smallest, label.TextBounds.Y)
			end
		end
		if smallest == math.huge then
			return
		end
		for _, label in labels do
			local cap = Instance.new("UITextSizeConstraint")
			cap.Name = EVEN_SIZE
			cap.MaxTextSize = math.max(1, math.floor(smallest))
			cap.Parent = label
		end
	end)
end

local function setTab(next: string, instant: boolean?)
	tab = next
	paintTabs(instant)
	if next == "Home" and homePage then
		UiMotion.StaggerChildren(find(homePage, "links"))
		local featured = find(homePage, "featured")
		if featured then
			UiMotion.Pop(featured, HOME_POP)
		end
	end
	paintHere()
	local campaign = Loader.CampaignController
	if campaign and (next == "Campaign" or next == "Daily") then
		campaign:Refresh()
	end
	local challenges = Loader.ChallengesController
	if challenges and next == "Challenges" then
		challenges:Refresh()
	end
end

-- Opens the Play menu on one of its pages: "Home", "Here", "Online", "Campaign", "Daily" or "Challenges".
local opening: string? = nil
function PlayHereController:ShowTab(name: string)
	if LobbyPanels.Current() == MODES_PANEL then
		setTab(name)
		return
	end
	opening = name
	LobbyPanels.Open(MODES_PANEL)
end

-- L1 / R1 on a gamepad: the next or previous tab, wrapping round.
function PlayHereController:StepTab(step: number)
	-- The home page has no tab bar: there the bumpers flip the featured mode, as its LB / RB prompts say.
	local queue = Loader.QueueController
	if tab == "Home" and queue then
		queue:StepMode(step)
		return
	end
	local ids = { "Home" }
	for _, name in TAB_ORDER do
		table.insert(ids, TAB_IDS[name])
	end
	Sfx.Play("UI_Pop")
	setTab(LobbyPanels.Step(ids, tab, step))
end

local function paintChoice(button: Instance?, picked: boolean)
	if not button or not button:IsA("ImageButton") then
		return
	end
	button.ImageColor3 = if picked then CREATE_PICKED else UNPICKED
end

local function paintCreate()
	local panel = createPanel
	if not panel then
		return
	end
	for _, mode in CREATE_MODES do
		paintChoice(find(panel, `mode_{mode}`), pick.mode == mode)
	end
	paintChoice(find(panel, "who_public"), not pick.friends)
	paintChoice(find(panel, "who_friends"), pick.friends)
	paintChoice(find(panel, "bots_on"), pick.bots)
	paintChoice(find(panel, "bots_off"), not pick.bots)
	for index, style in ArenaConfig.MapStyles do
		local card = find(panel, `terrain_{style.id}`)
		if not card or not card:IsA("ImageButton") then
			continue
		end
		local picked = index == pick.terrain
		card.ImageTransparency = if picked then 0 else TERRAIN_UNPICKED_FADE
		local outline = card:FindFirstChild("picked")
		if outline and outline:IsA("GuiObject") then
			outline.Visible = picked
		end
	end
end

local function bindCreate(page: Instance)
	-- The create popup sits at the gui's top level so its shade covers the whole screen, tabs included; it closes
	-- with the page or the menu around it.
	local gui = page:FindFirstAncestorOfClass("ScreenGui")
	local panel = find(gui, "create_panel")
	if not panel or not panel:IsA("GuiObject") then
		return
	end
	createPanel = panel
	panel.Visible = false
	local holder: Instance? = page
	while holder and holder ~= gui do
		local shown = holder
		if shown:IsA("GuiObject") then
			janitor:Add(shown:GetPropertyChangedSignal("Visible"):Connect(function()
				if not shown.Visible then
					panel.Visible = false
				end
			end), "Disconnect")
		end
		holder = holder.Parent
	end
	connect(find(page, "create_button"), function()
		if blocked(true) then
			return
		end
		Sfx.Play("UI_Pop")
		paintCreate()
		panel.Visible = true
		local card = panel:FindFirstChild("card")
		if card and card:IsA("GuiObject") then
			UiMotion.Open(card)
		end
	end)
	-- `create_panel` is a dark shade over the page with the `card` on it; a tap on the shade closes it. The shade's
	-- `click_block` button keeps taps from reaching the menu beneath, so it is the one that hears them.
	local shade = panel:FindFirstChild("click_block") or panel
	shade.InputBegan:Connect(function(input: InputObject)
		local tap = input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
		local card = panel:FindFirstChild("card")
		if not tap or not card or not card:IsA("GuiObject") then
			return
		end
		local at = Vector2.new(input.Position.X, input.Position.Y)
		local min, max = card.AbsolutePosition, card.AbsolutePosition + card.AbsoluteSize
		if at.X < min.X or at.X > max.X or at.Y < min.Y or at.Y > max.Y then
			panel.Visible = false
		end
	end)
	connect(find(panel, "close_create"), function()
		panel.Visible = false
	end)
	for _, mode in CREATE_MODES do
		connect(find(panel, `mode_{mode}`), function()
			pick.mode = mode
			paintCreate()
		end)
	end
	connect(find(panel, "who_public"), function()
		pick.friends = false
		paintCreate()
	end)
	connect(find(panel, "who_friends"), function()
		pick.friends = true
		paintCreate()
	end)
	connect(find(panel, "bots_on"), function()
		pick.bots = true
		paintCreate()
	end)
	connect(find(panel, "bots_off"), function()
		pick.bots = false
		paintCreate()
	end)
	-- One `terrain_<style id>` picture card per ArenaConfig map style; the art comes from ImagesConfig.Terrain.
	for index, style in ArenaConfig.MapStyles do
		local card = find(panel, `terrain_{style.id}`)
		if card and card:IsA("ImageButton") then
			local art = ImagesConfig.TerrainCard(style.id)
			if art ~= "" then
				card.Image = art
			end
			setText(card, "name_text", style.name)
		end
		connect(card, function()
			pick.terrain = index
			paintCreate()
		end)
	end
	connect(find(panel, "create_go"), function()
		Sfx.Play("UI_Pop")
		local style = ArenaConfig.MapStyles[pick.terrain]
		RoomAction:Fire({
			action = "create",
			mode = pick.mode,
			friends = pick.friends,
			bots = pick.bots,
			terrain = if style then style.id else nil,
		})
		panel.Visible = false
	end)
end

local function hideOffer()
	offerFrom = nil
	offerRoom = nil
	if offerRoot then
		offerRoot.Visible = false
	end
end

local function answer(accept: boolean)
	local from, room = offerFrom, offerRoom
	hideOffer()
	if accept and room and blocked(true) then
		return
	end
	if from then
		Sfx.Play(if accept then "UI_Pop" else "UI_Close")
		ChallengeRespond:Fire({ fromId = from, accept = accept, roomId = room })
	end
end

local function onOffer(data: any)
	local view = offerRoot
	if type(data) ~= "table" or type(data.fromId) ~= "number" or not view then
		return
	end
	if GuideGate.Busy(Players.LocalPlayer) then
		return
	end
	offerFrom = data.fromId
	offerRoom = if type(data.roomId) == "number" then data.roomId else nil
	local seconds = if type(data.seconds) == "number" then data.seconds else 20
	offerUntil = os.clock() + seconds
	local name = if type(data.fromName) == "string" then string.upper(data.fromName) else "SOMEONE"
	-- One popup for both: a 1v1 challenge, or an invite into someone's game.
	if offerRoom then
		local mode = if type(data.mode) == "string" then modeName(data.mode) else "GAME"
		setText(view, "title_text", `{name} INVITES YOU!`)
		setText(view, "sub_text", `JOIN THEIR {mode} IN THIS SERVER`)
		setText(find(view, "accept_button"), "button_text", "JOIN!")
	else
		setText(view, "title_text", `{name} CHALLENGES YOU!`)
		setText(view, "sub_text", "A FRIENDLY 1V1, RIGHT NOW")
		setText(find(view, "accept_button"), "button_text", "FIGHT!")
	end
	headshot(data.fromId, find(view, "avatar"))
	view.Visible = true
	UiMotion.Open(view)
	Sfx.Play("Reveal_Chime")
	-- An invite into a game opens PLAY HERE behind the popup, so the game it means is there to see and join.
	if offerRoom and Players.LocalPlayer:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true then
		PlayHereController:ShowTab("Here")
	end
end

local function bindOffer()
	local gui = ClientReady.WaitForGui(CHALLENGE_GUI)
	local view = gui and gui:FindFirstChild("Offer")
	if not view or not view:IsA("GuiObject") then
		return
	end
	offerRoot = view
	view.Visible = false
	connect(find(view, "accept_button"), function()
		answer(true)
	end)
	connect(find(view, "decline_button"), function()
		answer(false)
	end)
	local bar = find(view, "timer_bar")
	janitor:Add(RunService.Heartbeat:Connect(function()
		if not view.Visible or not offerFrom then
			return
		end
		local left = offerUntil - os.clock()
		if left <= 0 or Players.LocalPlayer:GetAttribute(IN_MATCH_ATTRIBUTE) == true then
			hideOffer()
			return
		end
		if bar and bar:IsA("GuiObject") then
			bar.Size = UDim2.new(0.94 * left / 20, 0, bar.Size.Y.Scale, 0)
		end
	end), "Disconnect")
end

local function menuOpen(): boolean
	local menu = background and background.Parent
	return menu ~= nil and menu:IsA("GuiObject") and menu.Visible
end

local function repaint()
	if menuOpen() and os.clock() >= holdUntil then
		paintHere()
	end
end

local function paintTimers()
	if os.clock() < holdUntil then
		return
	end
	local mine = roomOfMine()
	if mine and roomView and roomView.Visible then
		paintRoomTimer(mine)
	end
	for _, entry in timedRows do
		setText(entry.row, "info_text", roomInfo(entry.room))
	end
end

local function watch(player: Player)
	local connections = {}
	for _, name in WATCHED do
		table.insert(connections, player:GetAttributeChangedSignal(name):Connect(repaint))
	end
	watching[player] = connections
end

local function unwatch(player: Player)
	local connections: { RBXScriptConnection } = watching[player] or {}
	for _, connection in connections do
		connection:Disconnect()
	end
	watching[player] = nil
end

local function template(holder: Instance?, name: string): GuiObject?
	local found: GuiObject? = nil
	local children: { Instance } = if holder then holder:GetChildren() else {}
	for _, child in children do
		if child.Name ~= name or not child:IsA("GuiObject") then
			continue
		end
		if found then
			child:Destroy()
		else
			found = child
			child.Visible = false
		end
	end
	return found
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(MODES_GUI)
	local root = find(gui, "background")
	local page = find(root, "here_page")
	if not root or not page or not page:IsA("GuiObject") then
		log:WarnOnce("here_page", "%s/.../background/here_page is missing; the Play Here page is not bound", MODES_GUI)
		return false
	end
	background = root
	herePage = page
	roomList = find(find(page, "games"), "list")
	roomTemplate = template(roomList, "room_row")
	peopleList = find(find(page, "people"), "list")
	personTemplate = template(peopleList, "player_row")
	bindCreate(page)
	local seats = find(page, "seats")
	roomView = find(page, "room_view")
	seatTemplate = template(seats, "seat")
	if roomView then
		roomView.Visible = false
		connect(find(roomView, "leave_button"), function()
			if blocked(true) then
				return
			end
			Sfx.Play("UI_Close")
			lastRoomId = nil
			RoomAction:Fire({ action = "leave" })
		end)
		connect(find(roomView, "start_button"), function()
			Sfx.Play("UI_Pop")
			RoomAction:Fire({ action = "start" })
		end)
		connect(find(roomView, "bots_button"), function()
			local mine = roomOfMine()
			if mine then
				RoomAction:Fire({ action = "bots", bots = not mine.bots })
			end
		end)
	end
	local home = find(root, "home_page")
	homePage = if home and home:IsA("GuiObject") then home else nil
	for name, page in HOME_LINKS do
		local row = find(home, name)
		connect(row, function()
			Sfx.Play("UI_Pop")
			setTab(page)
		end)
		local icon = find(row, "icon")
		if row and row:IsA("GuiButton") and icon and icon:IsA("GuiObject") then
			-- Hovering a row (a gamepad's selection) straightens its tilted icon and gives it a bounce.
			local rest = icon.Rotation
			local function lean(rotation: number)
				TweenService:Create(icon, TweenInfo.new(ICON_LEAN_SECONDS, Enum.EasingStyle.Back), { Rotation = rotation }):Play()
			end
			local function enter()
				lean(ICON_HOVER_ROTATION)
				UiMotion.Pop(icon, ICON_POP)
			end
			janitor:Add(row.MouseEnter:Connect(enter), "Disconnect")
			janitor:Add(row.SelectionGained:Connect(enter), "Disconnect")
			janitor:Add(row.MouseLeave:Connect(function()
				lean(rest)
			end), "Disconnect")
			janitor:Add(row.SelectionLost:Connect(function()
				lean(rest)
			end), "Disconnect")
		end
	end
	connect(find(home, "change_mode"), function()
		Sfx.Play("UI_Pop")
		setTab("Online")
	end)
	connect(root:FindFirstChild("back_button"), function()
		Sfx.Play("UI_Close")
		setTab("Home")
	end)
	connect(find(root, "tab_here"), function()
		Sfx.Play("UI_Pop")
		setTab("Here")
	end)
	connect(find(root, "tab_online"), function()
		Sfx.Play("UI_Pop")
		setTab("Online")
	end)
	connect(find(root, "tab_campaign"), function()
		Sfx.Play("UI_Pop")
		setTab("Campaign")
	end)
	connect(find(root, "tab_daily"), function()
		Sfx.Play("UI_Pop")
		setTab("Daily")
	end)
	connect(find(root, "tab_challenges"), function()
		Sfx.Play("UI_Pop")
		setTab("Challenges")
	end)
	local tabs = find(root, "tabs")
	local pill = tabs and tabs:FindFirstChild("pill")
	local first = tabs and tabs:FindFirstChild(TAB_ORDER[1])
	if pill and first and pill:IsA("GuiObject") and first:IsA("GuiObject") and first.Size.X.Scale > 0 then
		pillShare = pill.Size.X.Scale / first.Size.X.Scale
	end
	if tabs and tabs:IsA("GuiObject") then
		evenTabText(tabs)
		janitor:Add(tabs:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			evenTabText(tabs)
		end), "Disconnect")
	end
	-- Every visit opens on the home page (or the page asked for), with the create panel folded away.
	janitor:Add(LobbyPanels.Changed:Connect(function(name: string?)
		if name == MODES_PANEL then
			if createPanel then
				createPanel.Visible = false
			end
			RequestRooms:Fire({})
			RequestWatchList:Fire({})
			setTab(opening or "Home", true)
			opening = nil
		end
	end), "Disconnect")
	setTab("Home", true)
	return true
end

local function onRooms(data: any)
	if type(data) ~= "table" or type(data.rooms) ~= "table" then
		return
	end
	local list: { RoomView } = {}
	for _, room in data.rooms do
		if type(room) == "table" and type(room.id) == "number" and type(room.members) == "table" then
			room.startsAt = if type(room.startsIn) == "number" then os.clock() + room.startsIn else nil
			table.insert(list, room :: any)
		end
	end
	-- The server closes a room as its match starts. The panel closes on the room as it was instead of flipping to the
	-- games list first, so it is gone before the match's doors close.
	local wasMine = lastRoomId
	local stillOpen = false
	for _, room in list do
		stillOpen = stillOpen or room.id == wasMine
	end
	rooms = list
	local mine = roomOfMine()
	lastRoomId = if mine then mine.id else nil
	if wasMine and not stillOpen and Players.LocalPlayer:GetAttribute(QUEUE_MODE_ATTRIBUTE) == nil and menuOpen() then
		holdUntil = os.clock() + START_HOLD_SECONDS
		show(roomView, "timer_text", false)
		setText(roomView, "hint_text", "STARTING...")
		setText(roomView, "waiting_text", "STARTING...")
		local hint = find(roomView, "hint_text")
		if hint then
			UiMotion.Pop(hint, 1.3)
		end
		LobbyPanels.Close(MODES_PANEL)
		return
	end
	repaint()
end

local function onWatchList(data: any)
	if type(data) ~= "table" or type(data.games) ~= "table" then
		return
	end
	local list: { LiveGame } = {}
	for _, game in data.games do
		if type(game) ~= "table" or type(game.matchId) ~= "number" or type(game.mode) ~= "string" then
			continue
		end
		local ids: { number } = {}
		for _, userId in (if type(game.userIds) == "table" then game.userIds else {}) :: { any } do
			if type(userId) == "number" then
				table.insert(ids, userId)
			end
		end
		table.insert(list, {
			matchId = game.matchId,
			mode = game.mode,
			players = if type(game.players) == "number" then game.players else #ids,
			alive = if type(game.alive) == "number" then game.alive else 0,
			userIds = ids,
		})
	end
	liveGames = list
	repaint()
end

local function onQueue(data: any)
	if type(data) == "table" and type(data.localSizes) == "table" then
		localSizes = data.localSizes
		repaint()
	end
end

local function onParty(data: any)
	table.clear(partyIds)
	partyLeader = type(data) ~= "table" or data.isLeader ~= false
	partyReal = 0
	local members = if type(data) == "table" and type(data.members) == "table" then data.members else {}
	for _, member in members do
		local id = if type(member) == "table" then member.userId else member
		if type(id) == "number" then
			partyIds[id] = true
			if not (type(member) == "table" and member.ghost == true) then
				partyReal += 1
			end
		end
	end
	partyReal = math.max(1, partyReal)
	repaint()
end

function PlayHereController:Init() end

function PlayHereController:Start()
	if not bind() then
		return
	end
	bindOffer()
	janitor:Add(listJanitor, "Destroy")
	janitor:Add(rowJanitor, "Destroy")
	janitor:Add(RoomState.OnClientEvent:Connect(onRooms), "Disconnect")
	janitor:Add(QueueState.OnClientEvent:Connect(onQueue), "Disconnect")
	janitor:Add(WatchList.OnClientEvent:Connect(onWatchList), "Disconnect")
	janitor:Add(PartyState.OnClientEvent:Connect(onParty), "Disconnect")
	janitor:Add(ChallengeOffer.OnClientEvent:Connect(onOffer), "Disconnect")
	local nextTimerPaint = 0
	local nextWatchList = 0
	janitor:Add(RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now >= nextTimerPaint and menuOpen() then
			nextTimerPaint = now + TIMER_PAINT_SECONDS
			paintTimers()
		end
		if now >= nextWatchList and menuOpen() and tab == "Here" then
			nextWatchList = now + SpectateConfig.ListRefreshSeconds
			RequestWatchList:Fire({})
		end
	end), "Disconnect")
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	janitor:Add(Players.PlayerAdded:Connect(function(player)
		watch(player)
		repaint()
	end), "Disconnect")
	janitor:Add(Players.PlayerRemoving:Connect(function(player)
		thumbs[player.UserId] = nil
		unwatch(player)
		task.defer(repaint)
	end), "Disconnect")
	RequestRooms:Fire({})
	RequestWatchList:Fire({})
end

return PlayHereController
