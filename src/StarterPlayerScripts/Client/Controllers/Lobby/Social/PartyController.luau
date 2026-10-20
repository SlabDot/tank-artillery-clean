--!strict
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SocialService = game:GetService("SocialService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PartyConfig = require("@game/ReplicatedStorage/Shared/Config/Core/PartyConfig")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")

local PartyState = Packet("PartyState")
local PartyInvite = Packet("PartyInvite")
local PartyRespond = Packet("PartyRespond")
local PartyLeave = Packet("PartyLeave")
local PartyManage = Packet("PartyManage")
local RequestPartyState = Packet("RequestPartyState")
local RoundState = Packet("RoundState")
local QueueState = Packet("QueueState")

local HUD_NAME = "LobbyHud"
local CARD_PATH = { "HUD_3", "Container_Right", "party_background" }
local GUI_NAME = "LobbyParty"
local STRIP_GUI = "QueueGameModes"
local PANEL_NAME = "Party"
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local IN_MATCH_PHASES = { Countdown = true, Active = true, Ending = true }
local COUNTDOWN_REPAINT_SECONDS = 0.25
local FRIENDS_MAX = 50
-- GetFriendsOnline is a web call with a rate limit; the list is reused for this long.
local FRIENDS_CACHE_SECONDS = 30
local LOBBY_TAB = "tab_lobby"
local FRIENDS_TAB = "tab_friends"
local INVITE_PROMPT = "Join my party in Tank Trouble!"
local LABELS = {
	Invite = "INVITE",
	Manage = "MANAGE",
	Queued = "QUEUED",
	Count = "%d/%d",
	Lobby = "SERVER (%d)",
	Friends = "FRIENDS (%d)",
	InMatch = "IN MATCH",
	InGame = "PLAYING",
	Leader = "LEADER",
	Member = "MEMBER",
	Simulated = "SIMULATED",
	Invited = "%s INVITED YOU TO THEIR PARTY",
	NoLobby = "NOBODY ELSE IS HERE - INVITE FRIENDS!",
	NoFriends = "NO FRIENDS ONLINE RIGHT NOW",
	Loading = "LOADING FRIENDS...",
	CantInvite = "Invites aren't available here",
	LeaveAsk = "LEAVE YOUR PARTY?",
	LeaveHeir = "LEAVE? %s WILL LEAD THE PARTY",
	LeaveBreak = "LEAVE? YOUR PARTY WILL BREAK UP",
}

type Row = { userId: number, name: string, ghost: boolean? }
type Invite = { userId: number, name: string, deadline: number }
type Ghost = { userId: number, name: string, busy: boolean }
type State = {
	leaderId: number?,
	isLeader: boolean,
	maxSize: number,
	members: { Row },
	invites: { Invite },
	sent: { [number]: true },
	ghosts: { Ghost },
}
type Friend = { userId: number, name: string, handle: string, inGame: boolean }
type Card = {
	root: GuiObject,
	members: Instance,
	icon: GuiObject,
	add: GuiButton,
	buttonText: TextLabel?,
	status: TextLabel?,
	leave: GuiObject?,
}
type Panel = {
	root: GuiObject,
	slots: Instance,
	slot: GuiObject,
	list: ScrollingFrame,
	row: GuiObject,
	empty: TextLabel?,
	count: TextLabel?,
	leave: GuiObject?,
	bots: GuiObject?,
	tabs: { [string]: GuiButton },
	activeImage: string?,
	idleImage: string?,
	filledColor: Color3?,
	emptyColor: Color3?,
	leaderColor: Color3?,
	memberColor: Color3?,
}
type Prompt = {
	root: GuiObject,
	text: TextLabel?,
	timer: TextLabel?,
	icon: ImageLabel?,
}

local PartyController = {}

local log = Log.new("PartyController")

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local cardTiles = Janitor.new()
local slotTiles = Janitor.new()
local rows = Janitor.new()
local state: State = {
	leaderId = nil,
	isLeader = false,
	maxSize = PartyConfig.MaxSize,
	members = {},
	invites = {},
	sent = {},
	ghosts = {},
}
local inMatch = false
local queued = false
local answered: { [number]: true } = {}
local tab = LOBBY_TAB
local friends: { Friend }? = nil
local friendsAt = -math.huge
local loadingFriends = false

local card: Card? = nil
-- The Play menu's party strip (`QueueGameModes/.../party_bar`): the same headshots and `+` slots as the HUD card.
local strip: { container: Instance, icon: GuiObject, add: GuiButton, tiles: Janitor.Janitor }? = nil
local panel: Panel? = nil
local prompt: Prompt? = nil
local promptInvite: Invite? = nil
local confirm: GuiObject? = nil
local confirmText: TextLabel? = nil
-- The panel opened from the Play menu replaces it; closing the panel brings this one back.
local returnTo: string? = nil

local paintPanel: () -> ()

local function inParty(): boolean
	return #state.members > 1
end

local function canInvite(): boolean
	return state.leaderId == nil or state.isLeader
end

local function shownMembers(): { Row }
	if #state.members > 0 then
		return state.members
	end
	local me = Players.LocalPlayer
	return { { userId = me.UserId, name = me.DisplayName } }
end

local function find(root: Instance?, name: string): any
	return if root then root:FindFirstChild(name, true) else nil
end

local function setText(root: Instance?, name: string, text: string)
	local label = find(root, name)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

local function setVisible(root: Instance?, name: string, visible: boolean)
	local item = find(root, name)
	if item and item:IsA("GuiObject") then
		item.Visible = visible
	end
end

local function notify(text: string, kind: string)
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(text, kind)
	end
end

local function levelOf(userId: number): number?
	local player = Players:GetPlayerByUserId(userId)
	local data = player and player:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	if not xp or not xp:IsA("NumberValue") then
		return nil
	end
	return (PlayerLevel.FromXp(xp.Value))
end

-- The star takes the colour of the highest `Color_<minLevel>` attribute the level has reached.
local function paintStar(row: Instance, level: number?)
	local star = find(row, "level_star")
	if not star or not star:IsA("ImageLabel") then
		return
	end
	star.Visible = level ~= nil
	if not level then
		return
	end
	setText(star, "level_text", tostring(level))
	local best = -1
	for name, value in star:GetAttributes() do
		local minLevel = tonumber(string.match(name, "^Color_(%d+)$"))
		if minLevel and typeof(value) == "Color3" and level >= minLevel and minLevel > best then
			best = minLevel
			star.ImageColor3 = value
		end
	end
end

-- Each match only talks to its own players, so another player's match shows as the InMatch attribute RoundService
-- sets on them.
local function playerInMatch(userId: number): boolean
	local other = Players:GetPlayerByUserId(userId)
	return other ~= nil and other:GetAttribute("InMatch") == true
end

local function readRows(list: any): { Row }
	local result: { Row } = {}
	if type(list) ~= "table" then
		return result
	end
	for _, entry in list do
		if type(entry) == "table" and type(entry.userId) == "number" and type(entry.name) == "string" then
			table.insert(result, { userId = entry.userId, name = entry.name, ghost = entry.ghost == true })
		end
	end
	return result
end

local function onClick(owner: Janitor.Janitor, button: Instance?, callback: () -> ())
	if button and button:IsA("GuiButton") then
		owner:Add(button.Activated:Connect(callback), "Disconnect")
	end
end

-- Roblox's own friend picker; with `friendId` it goes straight to that friend. The join data carries our id so the
-- friend lands in this party when they arrive (PartyService reads it).
local function inviteFriends(friendId: number?)
	local me = Players.LocalPlayer
	task.spawn(function()
		local ok, allowed = pcall(function()
			return SocialService:CanSendGameInviteAsync(me, friendId)
		end)
		if not ok or not allowed then
			notify(LABELS.CantInvite, "error")
			return
		end
		local options = Instance.new("ExperienceInviteOptions")
		options.PromptMessage = INVITE_PROMPT
		options.LaunchData = HttpService:JSONEncode({ partyInviter = me.UserId })
		if friendId then
			options.InviteUser = friendId
		end
		local sent, err = pcall(function()
			SocialService:PromptGameInvite(me, options)
		end)
		if not sent then
			log:Warn(
				"SocialService:PromptGameInvite failed: %s; the player is told the invite could not be sent",
				tostring(err)
			)
			notify(LABELS.CantInvite, "error")
		end
	end)
end

local function loadFriends()
	if loadingFriends or os.clock() - friendsAt < FRIENDS_CACHE_SECONDS then
		return
	end
	loadingFriends = true
	task.spawn(function()
		local ok, online = pcall(function()
			return Players.LocalPlayer:GetFriendsOnline(FRIENDS_MAX)
		end)
		loadingFriends = false
		friendsAt = os.clock()
		local result: { Friend } = {}
		if ok and type(online) == "table" then
			for _, entry in online do
				local userId = tonumber(entry.VisitorId)
				if userId and not Players:GetPlayerByUserId(userId) then
					local handle = tostring(entry.UserName or "")
					table.insert(result, {
						userId = userId,
						name = tostring(entry.DisplayName or handle),
						handle = handle,
						inGame = entry.PlaceId == game.PlaceId,
					})
				end
			end
		else
			log:Info(
				"GetFriendsOnline failed: %s; the invite list shows no online friends until it refreshes",
				tostring(online)
			)
		end
		table.sort(result, function(a, b)
			if a.inGame ~= b.inGame then
				return a.inGame
			end
			return a.name < b.name
		end)
		friends = result
		paintPanel()
	end)
end

local function fillRow(row: Instance, userId: number, name: string, handle: string, level: number?)
	setText(row, "player_text", string.upper(name))
	setText(row, "handle_text", if handle ~= "" then `@{handle}` else "")
	paintStar(row, level)
	local icon = find(row, "player_icon")
	if icon and icon:IsA("ImageLabel") then
		icon.Image = string.format(HEADSHOT, userId)
	end
end

local function addRow(current: Panel, order: number): GuiObject
	local row = current.row:Clone()
	row.LayoutOrder = order
	row.Visible = true
	row.Parent = current.list
	rows:Add(row, "Destroy")
	return row
end

local function lobbyRow(current: Panel, order: number, userId: number, name: string, handle: string, busy: boolean)
	local row = addRow(current, order)
	fillRow(row, userId, name, handle, levelOf(userId))
	local sent = state.sent[userId] == true
	setVisible(row, "status_text", busy)
	setText(row, "status_text", LABELS.InMatch)
	setVisible(row, "invite_button", canInvite() and not sent and not busy)
	setVisible(row, "cancel_button", state.isLeader and sent)
	onClick(rows, find(row, "invite_button"), function()
		PartyInvite:Fire({ userId = userId })
	end)
	onClick(rows, find(row, "cancel_button"), function()
		PartyManage:Fire({ action = "cancel", userId = userId })
	end)
end

local function friendRow(current: Panel, order: number, friend: Friend)
	local row = addRow(current, order)
	fillRow(row, friend.userId, friend.name, friend.handle, nil)
	setVisible(row, "status_text", friend.inGame)
	setText(row, "status_text", LABELS.InGame)
	setVisible(row, "invite_button", true)
	setVisible(row, "cancel_button", false)
	onClick(rows, find(row, "invite_button"), function()
		inviteFriends(friend.userId)
	end)
end

-- Everyone here who isn't in my party: real players, then the simulated ones an admin added.
local function lobbyPeople(): { { userId: number, name: string, handle: string, busy: boolean } }
	local mine: { [number]: true } = {}
	for _, member in shownMembers() do
		mine[member.userId] = true
	end
	local people = {}
	for _, other in Players:GetPlayers() do
		if not mine[other.UserId] then
			table.insert(people, { userId = other.UserId, name = other.DisplayName, handle = other.Name, busy = playerInMatch(other.UserId) })
		end
	end
	for _, ghost in state.ghosts do
		if not mine[ghost.userId] then
			table.insert(people, { userId = ghost.userId, name = ghost.name, handle = ghost.name, busy = ghost.busy })
		end
	end
	return people
end

local function paintSlots(current: Panel)
	slotTiles:Cleanup()
	local members = shownMembers()
	local me = Players.LocalPlayer.UserId
	for index = 1, state.maxSize do
		local member = members[index]
		local tile = current.slot:Clone()
		tile.LayoutOrder = index
		tile.Visible = true
		tile.Parent = current.slots
		slotTiles:Add(tile, "Destroy")
		setVisible(tile, "member", member ~= nil)
		setVisible(tile, "empty", member == nil)
		local tint = if member then current.filledColor else current.emptyColor
		if tint and tile:IsA("ImageButton") then
			tile.ImageColor3 = tint
		end
		if not member then
			setVisible(tile, "invite_text", canInvite())
			if tile:IsA("GuiButton") then
				slotTiles:Add(tile.Activated:Connect(function()
					tab = if #lobbyPeople() > 0 then LOBBY_TAB else FRIENDS_TAB
					paintPanel()
					UiMotion.StaggerChildren(current.list)
				end), "Disconnect")
			end
			continue
		end
		local leads = member.userId == state.leaderId or (not inParty() and member.userId == me)
		local icon = find(tile, "player_icon")
		if icon and icon:IsA("ImageLabel") then
			icon.Image = string.format(HEADSHOT, member.userId)
		end
		setVisible(tile, "crown", leads)
		setText(tile, "name_text", string.upper(member.name))
		local role = find(tile, "role_text")
		if role and role:IsA("TextLabel") then
			role.Text = if leads then LABELS.Leader elseif member.ghost then LABELS.Simulated else LABELS.Member
			local badge = if leads then current.leaderColor else current.memberColor
			if badge then
				role.BackgroundColor3 = badge
			end
		end
		local manage = state.isLeader and member.userId ~= me
		setVisible(tile, "promote_button", manage)
		setVisible(tile, "kick_button", manage)
		onClick(slotTiles, find(tile, "promote_button"), function()
			PartyManage:Fire({ action = "promote", userId = member.userId })
		end)
		onClick(slotTiles, find(tile, "kick_button"), function()
			PartyManage:Fire({ action = "kick", userId = member.userId })
		end)
	end
end

local function paintTabs(current: Panel, lobbyCount: number)
	for name, button in current.tabs do
		local image = if name == tab then current.activeImage else current.idleImage
		if image and button:IsA("ImageButton") then
			button.Image = image
		end
		local count = if name == LOBBY_TAB then lobbyCount else (if friends then #(friends :: { Friend }) else 0)
		setText(button, "button_text", string.format(if name == LOBBY_TAB then LABELS.Lobby else LABELS.Friends, count))
	end
end

function paintPanel()
	local current = panel
	if not current or not current.root.Visible then
		return
	end
	paintSlots(current)
	rows:Cleanup()
	local people = lobbyPeople()
	paintTabs(current, #people)
	local shown = 0
	local emptyText = LABELS.NoLobby
	if tab == LOBBY_TAB then
		for index, person in people do
			lobbyRow(current, index, person.userId, person.name, person.handle, person.busy)
		end
		shown = #people
	else
		loadFriends()
		local list = friends
		if not list then
			emptyText = LABELS.Loading
		else
			for index, friend in list do
				friendRow(current, index, friend)
			end
			shown = #list
			emptyText = LABELS.NoFriends
		end
	end
	if current.empty then
		current.empty.Text = emptyText
		current.empty.LayoutOrder = shown + 1
		current.empty.Visible = shown == 0
	end
	if current.count then
		current.count.Text = string.format(LABELS.Count, #shownMembers(), state.maxSize)
	end
	if current.leave then
		current.leave.Visible = inParty()
	end
	if current.bots then
		current.bots.Visible = inParty() and state.isLeader
	end
end

-- The leader's heir is the next real member (PartyService hands the lead on in member order); simulated ones never lead.
local function leaveQuestion(): string
	if not state.isLeader then
		return LABELS.LeaveAsk
	end
	local me = Players.LocalPlayer.UserId
	for _, member in state.members do
		if member.userId ~= me and not member.ghost then
			return string.format(LABELS.LeaveHeir, string.upper(member.name))
		end
	end
	return LABELS.LeaveBreak
end

local function openConfirm()
	local frame = confirm
	if confirmText then
		confirmText.Text = leaveQuestion()
	end
	if frame and not frame.Visible then
		frame.Visible = true
		UiMotion.Open(frame)
	end
end

local function closeConfirm()
	local frame = confirm
	if frame and frame.Visible then
		UiMotion.Close(frame, function()
			frame.Visible = false
		end)
	end
end

local function currentInvite(): Invite?
	if inMatch then
		return nil
	end
	local now = os.clock()
	for _, invite in state.invites do
		if not answered[invite.userId] and invite.deadline > now then
			return invite
		end
	end
	return nil
end

local function paintPrompt()
	local current = prompt
	if not current then
		return
	end
	local invite = currentInvite()
	local changed = (promptInvite and promptInvite.userId) ~= (invite and invite.userId)
	promptInvite = invite
	if not invite then
		if current.root.Visible then
			UiMotion.Close(current.root, function()
				current.root.Visible = promptInvite ~= nil
			end)
		end
		return
	end
	if current.text then
		current.text.Text = string.format(LABELS.Invited, string.upper(invite.name))
	end
	if current.timer then
		current.timer.Text = `{math.max(0, math.ceil(invite.deadline - os.clock()))}s`
	end
	if current.icon and changed then
		current.icon.Image = string.format(HEADSHOT, invite.userId)
	end
	if not current.root.Visible then
		current.root.Visible = true
		UiMotion.Open(current.root)
		Sfx.Play("UI_Pop")
	end
end

local function respond(accept: boolean)
	local invite = promptInvite
	if not invite then
		return
	end
	answered[invite.userId] = true
	PartyRespond:Fire({ leaderId = invite.userId, accept = accept })
	paintPrompt()
end

-- The HUD's `+` opens the panel on whoever can be invited: people here first, friends when the lobby is empty.
local function openToInvite()
	tab = if #lobbyPeople() > 0 then LOBBY_TAB else FRIENDS_TAB
	LobbyPanels.Open(PANEL_NAME)
end

local function fromPlayMenu(open: () -> ()): () -> ()
	return function()
		returnTo = LobbyPanels.Current()
		open()
	end
end

-- Tapping anywhere on a party card or strip: straight to inviting while there is room and I may invite, otherwise the
-- panel as it is (members, LEAVE). A full party or a member has no `+` to tap, so this is their way in.
local function openFromCard()
	if canInvite() and #shownMembers() < state.maxSize then
		openToInvite()
	else
		LobbyPanels.Open(PANEL_NAME)
	end
end

-- Fills `container` with the party's headshots (the leader's wears its `crown`), then open `+` slots for whoever
-- can invite.
local function paintTiles(owner: Janitor.Janitor, container: Instance, icon: GuiObject, add: GuiButton, onAdd: () -> ())
	owner:Cleanup()
	local members = shownMembers()
	for index, member in members do
		local tile = icon:Clone()
		if tile:IsA("ImageLabel") then
			tile.Image = string.format(HEADSHOT, member.userId)
		end
		local crown = tile:FindFirstChild("crown")
		if crown and crown:IsA("GuiObject") then
			crown.Visible = inParty() and member.userId == state.leaderId
		end
		tile.LayoutOrder = index
		tile.Visible = true
		tile.Parent = container
		owner:Add(tile, "Destroy")
	end
	if not canInvite() then
		return
	end
	local open = math.min(PartyConfig.VisibleSlots, state.maxSize) - #members
	for slot = 1, open do
		local button = add:Clone()
		-- The HUD binds its buttons' hover before the template is taken out; a clone carrying that binding is skipped.
		button:SetAttribute("UiMotion", nil)
		local press = button:FindFirstChild("Press")
		if press then
			press:Destroy()
		end
		button.LayoutOrder = #members + slot
		button.Visible = true
		-- An inactive GuiButton never fires Activated; the authored `+` came that way.
		button.Active = true
		UiMotion.Button(button)
		button.Parent = container
		owner:Add(button, "Destroy")
		owner:Add(button.Activated:Connect(onAdd), "Disconnect")
	end
end

local function paintStrip()
	local current = strip
	if current then
		paintTiles(current.tiles, current.container, current.icon, current.add, fromPlayMenu(openToInvite))
	end
end

local function paintCard()
	paintStrip()
	local current = card
	if not current then
		return
	end
	current.root.Visible = not inMatch
	if current.buttonText then
		current.buttonText.Text = if inParty() then LABELS.Manage else LABELS.Invite
	end
	if current.leave then
		current.leave.Visible = inParty()
	end
	if current.status then
		current.status.Text = if queued
			then LABELS.Queued
			else string.format(LABELS.Count, #shownMembers(), state.maxSize)
	end
	paintTiles(cardTiles, current.members, current.icon, current.add, openToInvite)
end

local function repaint()
	paintCard()
	paintPanel()
	paintPrompt()
end

local function applyState(data: any)
	if type(data) ~= "table" then
		return
	end
	local invites: { Invite } = {}
	local live: { [number]: true } = {}
	local now = os.clock()
	for _, entry in if type(data.invites) == "table" then data.invites else {} do
		if type(entry) == "table" and type(entry.userId) == "number" and type(entry.name) == "string" then
			local expiresIn = if type(entry.expiresIn) == "number" then entry.expiresIn else PartyConfig.InviteSeconds
			table.insert(invites, { userId = entry.userId, name = entry.name, deadline = now + expiresIn })
			live[entry.userId] = true
		end
	end
	for userId in answered do
		if not live[userId] then
			answered[userId] = nil
		end
	end
	local sent: { [number]: true } = {}
	for _, row in readRows(data.sent) do
		sent[row.userId] = true
	end
	local ghosts: { Ghost } = {}
	for _, entry in if type(data.ghosts) == "table" then data.ghosts else {} do
		if type(entry) == "table" and type(entry.userId) == "number" and type(entry.name) == "string" then
			table.insert(ghosts, { userId = entry.userId, name = entry.name, busy = entry.busy == true })
		end
	end
	state = {
		leaderId = if type(data.leaderId) == "number" then data.leaderId else nil,
		isLeader = data.isLeader == true,
		maxSize = if type(data.maxSize) == "number" then data.maxSize else PartyConfig.MaxSize,
		members = readRows(data.members),
		invites = invites,
		sent = sent,
		ghosts = ghosts,
	}
	if state.leaderId == nil then
		closeConfirm()
	end
	repaint()
end

local function applyRound(data: any)
	if type(data) ~= "table" or type(data.phase) ~= "string" then
		return
	end
	inMatch = IN_MATCH_PHASES[data.phase] == true and RoundView.InMatch(data, Players.LocalPlayer.UserId)
	if inMatch then
		returnTo = nil
		LobbyPanels.Close(PANEL_NAME)
		closeConfirm()
	end
	repaint()
end

local function findPath(root: Instance, path: { string }): Instance?
	local current: Instance? = root
	for _, name in path do
		current = current and current:FindFirstChild(name)
	end
	return current
end

local bindCard: (gui: Instance) -> ()

-- The lobby HUD card: the party's avatars (the leader's wears its `crown`), open `+` slots, and a button that
-- opens the party panel.
function bindCard(gui: Instance)
	cardTiles:Cleanup()
	cardJanitor:Cleanup()
	card = nil
	local root = findPath(gui, CARD_PATH)
	local members = root and root:FindFirstChild("party_members")
	local icon = members and members:FindFirstChild("player_icon")
	local add = members and members:FindFirstChild("add_button")
	if not root or not root:IsA("GuiObject") or not members or not icon or not icon:IsA("GuiObject") then
		log:WarnOnce(
			"party_members",
			"%s/%s has no party_members with a player_icon; the HUD party card is not bound",
			HUD_NAME,
			table.concat(CARD_PATH, "/")
		)
		return
	end
	if not add or not add:IsA("GuiButton") then
		log:WarnOnce(
			"add_button",
			"%s/%s/party_members has no add_button; the HUD party card is not bound",
			HUD_NAME,
			table.concat(CARD_PATH, "/")
		)
		return
	end
	for _, child in members:GetChildren() do
		if child == icon or child == add then
			child.Parent = nil
		elseif child.Name == "player_icon" or child.Name == "add_button" then
			child:Destroy()
		end
	end
	cardJanitor:Add(icon, "Destroy")
	cardJanitor:Add(add, "Destroy")
	local layout = members:FindFirstChildOfClass("UIListLayout")
	if layout then
		layout.SortOrder = Enum.SortOrder.LayoutOrder
	end
	local button = root:FindFirstChild("invite_button")
	local buttonText = button and button:FindFirstChild("button_text", true)
	if button and button:IsA("GuiButton") then
		cardJanitor:Add(button.Activated:Connect(function()
			LobbyPanels.Open(PANEL_NAME)
		end))
	end
	-- The whole card opens the panel, so a member who can't invite (no `+`) still reaches it to leave.
	local open = root:FindFirstChild("open_button")
	if open and open:IsA("GuiButton") then
		cardJanitor:Add(open.Activated:Connect(openFromCard))
	end
	local leave = root:FindFirstChild("leave_button")
	if leave and leave:IsA("GuiButton") then
		UiMotion.Button(leave)
		cardJanitor:Add(leave.Activated:Connect(openConfirm))
	end
	local status = root:FindFirstChild("status_text")
	card = {
		root = root,
		members = members,
		icon = icon,
		add = add,
		buttonText = if buttonText and buttonText:IsA("TextLabel") then buttonText else nil,
		status = if status and status:IsA("TextLabel") then status else nil,
		leave = if leave and leave:IsA("GuiObject") then leave else nil,
	}
	-- LobbyHud may be a ResetOnSpawn gui: a respawn replaces it, so bind the new copy.
	cardJanitor:Add(gui.AncestryChanged:Connect(function()
		if not gui.Parent then
			cardTiles:Cleanup()
			cardJanitor:Cleanup()
			card = nil
			ClientReady.BindGui(HUD_NAME, bindCard)
		end
	end))
	paintCard()
end

local function bindStrip(gui: Instance)
	local bar = gui:FindFirstChild("party_bar", true)
	local icon = bar and bar:FindFirstChild("player_icon")
	local add = bar and bar:FindFirstChild("add_button")
	if not bar or not icon or not icon:IsA("GuiObject") or not add or not add:IsA("GuiButton") then
		log:WarnOnce(
			"party_bar",
			"%s has no party_bar with a player_icon and an add_button; the queue party strip is not bound",
			STRIP_GUI
		)
		return
	end
	for _, child in bar:GetChildren() do
		if child == icon or child == add then
			child.Parent = nil
		elseif child.Name == "player_icon" or child.Name == "add_button" then
			child:Destroy()
		end
	end
	local tiles = Janitor.new()
	janitor:Add(tiles, "Destroy")
	janitor:Add(icon, "Destroy")
	janitor:Add(add, "Destroy")
	strip = { container = bar, icon = icon, add = add, tiles = tiles }
	local open = gui:FindFirstChild("party_open", true)
	if open and open:IsA("GuiButton") then
		janitor:Add(open.Activated:Connect(fromPlayMenu(openFromCard)))
	end
	paintStrip()
end

local function bindButton(root: Instance?, name: string, callback: () -> ())
	local button = find(root, name)
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(callback))
	end
end

local function bindPanel(gui: Instance)
	local root = gui:FindFirstChild(PANEL_NAME)
	local slots = find(root, "slots")
	local slot = find(slots, "slot")
	local list = find(root, "party_list")
	local row = find(list, "player_row")
	local tabsFrame = find(root, "tabs")
	if not root or not root:IsA("GuiObject") or not slots or not slot or not slot:IsA("GuiObject") then
		log:WarnOnce("slots", "%s/%s has no slots/slot template; the party panel is not bound", GUI_NAME, PANEL_NAME)
		return
	end
	if not list or not list:IsA("ScrollingFrame") or not row or not row:IsA("GuiObject") or not tabsFrame then
		log:WarnOnce(
			"party_list",
			"%s/%s has no party_list ScrollingFrame with player_row, or no tabs; the party panel is not bound",
			GUI_NAME,
			PANEL_NAME
		)
		return
	end
	root.Visible = false
	-- The panel art is 9-sliced so its header stays a slim band; the slice scale follows the panel's size so the
	-- band is the same share of the panel on every screen.
	local art = root:FindFirstChild("background")
	local headerFraction = art and art:GetAttribute("HeaderFraction")
	local headerPixels = art and art:GetAttribute("HeaderPixels")
	if art and art:IsA("ImageLabel") and type(headerFraction) == "number" and type(headerPixels) == "number" then
		local function fitHeader()
			art.SliceScale = math.max(0.01, art.AbsoluteSize.Y * headerFraction / headerPixels)
		end
		janitor:Add(art:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitHeader))
		fitHeader()
	end
	for _, template in { slot, row } do
		template.Visible = false
		template.Parent = nil
		janitor:Add(template, "Destroy")
	end
	for _, child in list:GetChildren() do
		if child.Name == "_preview" then
			child:Destroy()
		end
	end
	for _, child in slots:GetChildren() do
		if child.Name == "_preview" then
			child:Destroy()
		end
	end
	local tabs: { [string]: GuiButton } = {}
	for _, name in { LOBBY_TAB, FRIENDS_TAB } do
		local button = tabsFrame:FindFirstChild(name)
		if button and button:IsA("GuiButton") then
			tabs[name] = button
			janitor:Add(button.Activated:Connect(function()
				if tab ~= name then
					tab = name
					paintPanel()
					UiMotion.StaggerChildren(list)
				end
			end))
		end
	end
	local activeImage = tabsFrame:GetAttribute("ActiveImage")
	local idleImage = tabsFrame:GetAttribute("IdleImage")
	local filledColor = slots:GetAttribute("FilledColor")
	local emptyColor = slots:GetAttribute("EmptyColor")
	local leaderColor = slots:GetAttribute("LeaderColor")
	local memberColor = slots:GetAttribute("MemberColor")
	local empty = find(list, "empty_text")
	local count = find(root, "count_text")
	local leave = find(root, "leave_button")
	local bots = find(root, "bots_button")
	panel = {
		root = root,
		slots = slots,
		slot = slot,
		list = list,
		row = row,
		empty = if empty and empty:IsA("TextLabel") then empty else nil,
		count = if count and count:IsA("TextLabel") then count else nil,
		leave = if leave and leave:IsA("GuiObject") then leave else nil,
		bots = if bots and bots:IsA("GuiObject") then bots else nil,
		tabs = tabs,
		activeImage = if type(activeImage) == "string" then activeImage else nil,
		idleImage = if type(idleImage) == "string" then idleImage else nil,
		filledColor = if typeof(filledColor) == "Color3" then filledColor else nil,
		emptyColor = if typeof(emptyColor) == "Color3" then emptyColor else nil,
		leaderColor = if typeof(leaderColor) == "Color3" then leaderColor else nil,
		memberColor = if typeof(memberColor) == "Color3" then memberColor else nil,
	}
	bindButton(root, "close", function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	bindButton(root, "leave_button", openConfirm)
	bindButton(root, "invite_friends_button", function()
		inviteFriends(nil)
	end)
	-- VS BOTS: the party against as many bots, at the skill picked on the Play menu.
	bindButton(root, "bots_button", function()
		local queue = Loader.QueueController
		if queue and bots and bots:IsA("GuiObject") then
			returnTo = nil
			queue:StartPartyBots(bots)
		end
	end)
	LobbyPanels.Register(PANEL_NAME, {
		open = function()
			root.Visible = true
			paintPanel()
			UiMotion.StaggerChildren(list)
		end,
		close = function()
			root.Visible = false
			rows:Cleanup()
			slotTiles:Cleanup()
			local back = returnTo
			returnTo = nil
			if back and back ~= PANEL_NAME then
				task.defer(function()
					if not inMatch and LobbyPanels.Current() == nil then
						LobbyPanels.Open(back)
					end
				end)
			end
		end,
		tabs = function(step: number)
			local nextTab = LobbyPanels.Step({ LOBBY_TAB, FRIENDS_TAB }, tab, step)
			if nextTab ~= tab then
				tab = nextTab
				paintPanel()
				UiMotion.StaggerChildren(list)
			end
		end,
		root = function()
			return root
		end,
	})
end

local function bindPopups(gui: Instance)
	local invite = gui:FindFirstChild("Invite")
	if invite and invite:IsA("GuiObject") then
		invite.Visible = false
		UiMotion.Buttons(invite)
		local text, timer, icon = find(invite, "invite_text"), find(invite, "timer_text"), find(invite, "player_icon")
		prompt = {
			root = invite,
			text = if text and text:IsA("TextLabel") then text else nil,
			timer = if timer and timer:IsA("TextLabel") then timer else nil,
			icon = if icon and icon:IsA("ImageLabel") then icon else nil,
		}
		bindButton(invite, "accept_button", function()
			respond(true)
		end)
		bindButton(invite, "decline_button", function()
			respond(false)
		end)
	else
		log:WarnOnce("Invite", "%s/Invite is missing; party invites cannot be accepted or declined", GUI_NAME)
	end
	local leaveConfirm = gui:FindFirstChild("LeaveConfirm")
	if leaveConfirm and leaveConfirm:IsA("GuiObject") then
		leaveConfirm.Visible = false
		UiMotion.Buttons(leaveConfirm)
		confirm = leaveConfirm
		local question = find(leaveConfirm, "confirm_text")
		confirmText = if question and question:IsA("TextLabel") then question else nil
		bindButton(leaveConfirm, "leave_button", function()
			PartyLeave:Fire({})
			closeConfirm()
		end)
		bindButton(leaveConfirm, "stay_button", closeConfirm)
	else
		log:WarnOnce("LeaveConfirm", "%s/LeaveConfirm is missing; leaving the party is not confirmed", GUI_NAME)
	end
end

-- True while I'm in a party with someone else; solo modes (training, campaign, daily challenges) need me alone.
function PartyController:InParty(): boolean
	return inParty()
end

function PartyController:Init() end

function PartyController:Start()
	janitor:Add(rows, "Destroy")
	janitor:Add(slotTiles, "Destroy")
	janitor:Add(PartyState.OnClientEvent:Connect(applyState), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(applyRound), "Disconnect")
	janitor:Add(QueueState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			queued = data.inQueue == true
			paintCard()
		end
	end), "Disconnect")
	local function watchInMatch(other: Player)
		janitor:Add(other:GetAttributeChangedSignal("InMatch"):Connect(paintPanel))
	end
	for _, other in Players:GetPlayers() do
		watchInMatch(other)
	end
	janitor:Add(Players.PlayerAdded:Connect(function(other: Player)
		watchInMatch(other)
		paintPanel()
	end))
	janitor:Add(Players.PlayerRemoving:Connect(function()
		task.defer(paintPanel)
	end))

	local nextPaint = 0
	janitor:Add(RunService.Heartbeat:Connect(function()
		if not promptInvite then
			return
		end
		local now = os.clock()
		if now >= nextPaint then
			nextPaint = now + COUNTDOWN_REPAINT_SECONDS
			paintPrompt()
		end
	end))

	local gui = ClientReady.WaitForGui(GUI_NAME)
	bindPanel(gui)
	bindPopups(gui)
	ClientReady.BindGui(HUD_NAME, bindCard)
	bindStrip(ClientReady.WaitForGui(STRIP_GUI))
	RequestPartyState:Fire({})
end

return PartyController
