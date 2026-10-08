--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local PartyConfig = require(ReplicatedStorage.Shared.Config.PartyConfig)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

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
local PANEL_NAME = "Party"
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local IN_MATCH_PHASES = { Countdown = true, Active = true, Ending = true }
local COUNTDOWN_REPAINT_SECONDS = 0.25
local LABELS = {
	Invite = "INVITE",
	Party = "PARTY",
	Queued = "QUEUED",
	Count = "%d/%d",
	Ours = "YOUR PARTY",
	Others = "INVITE PLAYERS",
	Leader = "LEADER",
	InMatch = "IN MATCH",
	Invited = "%s INVITED YOU TO THEIR PARTY",
	Level = "LEVEL %d",
}

type Row = { userId: number, name: string }
type Invite = { userId: number, name: string, deadline: number }
type State = {
	leaderId: number?,
	isLeader: boolean,
	maxSize: number,
	members: { Row },
	invites: { Invite },
	sent: { [number]: true },
}
type Card = {
	root: GuiObject,
	members: Instance,
	icon: GuiObject,
	add: GuiButton,
	buttonText: TextLabel?,
	status: TextLabel?,
}
type Panel = {
	root: GuiObject,
	list: Instance,
	section: TextLabel,
	member: GuiObject,
	player: GuiObject,
	empty: GuiObject?,
	count: TextLabel?,
	leave: GuiButton?,
}
type Prompt = {
	root: GuiObject,
	text: TextLabel?,
	timer: TextLabel?,
	icon: ImageLabel?,
}

local PartyController = {}

local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local cardTiles = Janitor.new()
local rows = Janitor.new()
local state: State = {
	leaderId = nil,
	isLeader = false,
	maxSize = PartyConfig.MaxSize,
	members = {},
	invites = {},
	sent = {},
}
local roundData: { [string]: any }? = nil
local inMatch = false
local queued = false
local answered: { [number]: true } = {}

local card: Card? = nil
local panel: Panel? = nil
local prompt: Prompt? = nil
local promptInvite: Invite? = nil
local confirm: GuiObject? = nil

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

local function levelOf(userId: number): number?
	local player = Players:GetPlayerByUserId(userId)
	local data = player and player:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	if not xp or not xp:IsA("NumberValue") then
		return nil
	end
	return (PlayerLevel.FromXp(xp.Value))
end

local function playerInMatch(userId: number): boolean
	local data = roundData
	return data ~= nil and IN_MATCH_PHASES[data.phase] == true and RoundView.InMatch(data, userId)
end

local function readRows(list: any): { Row }
	local result: { Row } = {}
	if type(list) ~= "table" then
		return result
	end
	for _, entry in list do
		if type(entry) == "table" and type(entry.userId) == "number" and type(entry.name) == "string" then
			table.insert(result, { userId = entry.userId, name = entry.name })
		end
	end
	return result
end

local function onClick(button: Instance?, callback: () -> ())
	if button and button:IsA("GuiButton") then
		rows:Add(button.Activated:Connect(callback))
	end
end

local function fillIdentity(row: Instance, userId: number, name: string)
	setText(row, "player_text", string.upper(name))
	local other = Players:GetPlayerByUserId(userId)
	setText(row, "handle_text", if other then `@{other.Name}` else "")
	local level = levelOf(userId)
	setVisible(row, "level_label", level ~= nil)
	setText(row, "level_text", string.format(LABELS.Level, level or 0))
	local icon = find(row, "player_icon")
	if icon and icon:IsA("ImageLabel") then
		icon.Image = string.format(HEADSHOT, userId)
	end
end

local function addSection(current: Panel, text: string, order: number)
	local section = current.section:Clone()
	section.Text = text
	section.LayoutOrder = order
	section.Visible = true
	section.Parent = current.list
	rows:Add(section, "Destroy")
end

local function addMember(current: Panel, member: Row, order: number)
	local row = current.member:Clone()
	row.LayoutOrder = order
	row.Visible = true
	fillIdentity(row, member.userId, member.name)
	local leads = member.userId == state.leaderId
	local mine = member.userId == Players.LocalPlayer.UserId
	setVisible(row, "crown", leads)
	setVisible(row, "status_text", leads)
	setText(row, "status_text", LABELS.Leader)
	local manage = state.isLeader and not mine
	setVisible(row, "promote_button", manage)
	setVisible(row, "kick_button", manage)
	onClick(find(row, "promote_button"), function()
		PartyManage:Fire({ action = "promote", userId = member.userId })
	end)
	onClick(find(row, "kick_button"), function()
		PartyManage:Fire({ action = "kick", userId = member.userId })
	end)
	row.Parent = current.list
	rows:Add(row, "Destroy")
end

local function addPlayer(current: Panel, other: Player, order: number)
	local row = current.player:Clone()
	row.LayoutOrder = order
	row.Visible = true
	local userId = other.UserId
	fillIdentity(row, userId, other.DisplayName)
	local busy = playerInMatch(userId)
	local sent = state.sent[userId] == true
	setVisible(row, "status_text", busy)
	setText(row, "status_text", LABELS.InMatch)
	setVisible(row, "invite_button", canInvite() and not sent and not busy)
	setVisible(row, "cancel_button", state.isLeader and sent)
	onClick(find(row, "invite_button"), function()
		PartyInvite:Fire({ userId = userId })
	end)
	onClick(find(row, "cancel_button"), function()
		PartyManage:Fire({ action = "cancel", userId = userId })
	end)
	row.Parent = current.list
	rows:Add(row, "Destroy")
end

local function paintPanel()
	local current = panel
	if not current or not current.root.Visible then
		return
	end
	rows:Cleanup()
	local members = shownMembers()
	local order = 0
	if inParty() then
		order += 1
		addSection(current, LABELS.Ours, order)
		for _, member in members do
			order += 1
			addMember(current, member, order)
		end
	end
	local inMine: { [number]: true } = {}
	for _, member in members do
		inMine[member.userId] = true
	end
	order += 1
	addSection(current, LABELS.Others, order)
	local others = 0
	for _, other in Players:GetPlayers() do
		if not inMine[other.UserId] then
			others += 1
			order += 1
			addPlayer(current, other, order)
		end
	end
	if current.empty then
		current.empty.LayoutOrder = order + 1
		current.empty.Visible = others == 0
	end
	if current.count then
		current.count.Text = string.format(LABELS.Count, #members, state.maxSize)
	end
	if current.leave then
		current.leave.Visible = state.leaderId ~= nil
	end
end

local function openConfirm()
	local frame = confirm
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

local function paintCard()
	local current = card
	if not current then
		return
	end
	current.root.Visible = not inMatch
	if current.buttonText then
		current.buttonText.Text = if canInvite() then LABELS.Invite else LABELS.Party
	end
	if current.status then
		current.status.Text = if queued
			then LABELS.Queued
			else string.format(LABELS.Count, #shownMembers(), state.maxSize)
	end
	cardTiles:Cleanup()
	local members = shownMembers()
	for index, member in members do
		local tile = current.icon:Clone()
		if tile:IsA("ImageLabel") then
			tile.Image = string.format(HEADSHOT, member.userId)
		end
		local crown = tile:FindFirstChild("crown")
		if crown and crown:IsA("GuiObject") then
			crown.Visible = inParty() and member.userId == state.leaderId
		end
		tile.LayoutOrder = index
		tile.Visible = true
		tile.Parent = current.members
		cardTiles:Add(tile, "Destroy")
	end
	if not canInvite() then
		return
	end
	local open = math.min(PartyConfig.VisibleSlots, state.maxSize) - #members
	for slot = 1, open do
		local button = current.add:Clone()
		button.LayoutOrder = #members + slot
		button.Visible = true
		button.Parent = current.members
		cardTiles:Add(button, "Destroy")
		cardTiles:Add(button.Activated:Connect(function()
			LobbyPanels.Open(PANEL_NAME)
		end))
	end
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
	state = {
		leaderId = if type(data.leaderId) == "number" then data.leaderId else nil,
		isLeader = data.isLeader == true,
		maxSize = if type(data.maxSize) == "number" then data.maxSize else PartyConfig.MaxSize,
		members = readRows(data.members),
		invites = invites,
		sent = sent,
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
	roundData = data
	inMatch = IN_MATCH_PHASES[data.phase] == true and RoundView.InMatch(data, Players.LocalPlayer.UserId)
	if inMatch then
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
		warn(`[PartyController] {HUD_NAME}/{table.concat(CARD_PATH, "/")} needs party_members with a player_icon`)
		return
	end
	if not add or not add:IsA("GuiButton") then
		warn("[PartyController] party_members needs an add_button")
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
	local status = root:FindFirstChild("status_text")
	card = {
		root = root,
		members = members,
		icon = icon,
		add = add,
		buttonText = if buttonText and buttonText:IsA("TextLabel") then buttonText else nil,
		status = if status and status:IsA("TextLabel") then status else nil,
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

local function bindButton(root: Instance?, name: string, callback: () -> ())
	local button = find(root, name)
	if button and button:IsA("GuiButton") then
		janitor:Add(button.Activated:Connect(callback))
	end
end

local function bindPanel(gui: Instance)
	local root = gui:FindFirstChild(PANEL_NAME)
	local list = find(root, "party_list")
	local section = find(list, "section_label")
	local member = find(list, "member_row")
	local player = find(list, "player_row")
	if not root or not root:IsA("GuiObject") or not list or not section or not member or not player then
		warn(`[PartyController] {GUI_NAME}/{PANEL_NAME} needs party_list with section_label, member_row, player_row`)
		return
	end
	root.Visible = false
	for _, template in { section, member, player } do
		template.Visible = false
		template.Parent = nil
		janitor:Add(template, "Destroy")
	end
	local empty = find(list, "empty_text")
	local count = find(root, "count_text")
	local leave = find(root, "leave_button")
	panel = {
		root = root,
		list = list,
		section = section,
		member = member,
		player = player,
		empty = if empty and empty:IsA("GuiObject") then empty else nil,
		count = if count and count:IsA("TextLabel") then count else nil,
		leave = if leave and leave:IsA("GuiButton") then leave else nil,
	}
	bindButton(root, "close", function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	bindButton(root, "leave_button", openConfirm)
	LobbyPanels.Register(PANEL_NAME, {
		open = function()
			root.Visible = true
			paintPanel()
			UiMotion.StaggerChildren(list)
		end,
		close = function()
			root.Visible = false
			rows:Cleanup()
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
		warn(`[PartyController] {GUI_NAME}/Invite is missing`)
	end
	local leaveConfirm = gui:FindFirstChild("LeaveConfirm")
	if leaveConfirm and leaveConfirm:IsA("GuiObject") then
		leaveConfirm.Visible = false
		UiMotion.Buttons(leaveConfirm)
		confirm = leaveConfirm
		bindButton(leaveConfirm, "leave_button", function()
			PartyLeave:Fire({})
			closeConfirm()
		end)
		bindButton(leaveConfirm, "stay_button", closeConfirm)
	else
		warn(`[PartyController] {GUI_NAME}/LeaveConfirm is missing`)
	end
end

function PartyController:Init() end

function PartyController:Start()
	janitor:Add(PartyState.OnClientEvent:Connect(applyState), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(applyRound), "Disconnect")
	janitor:Add(QueueState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			queued = data.inQueue == true
			paintCard()
		end
	end), "Disconnect")
	janitor:Add(Players.PlayerAdded:Connect(paintPanel))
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
	RequestPartyState:Fire({})
end

return PartyController
