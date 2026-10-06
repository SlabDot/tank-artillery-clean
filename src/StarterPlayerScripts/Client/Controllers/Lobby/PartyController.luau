--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local PartyConfig = require(ReplicatedStorage.Shared.Config.PartyConfig)
local RoundView = require(ReplicatedStorage.Shared.Util.RoundView)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local PartyState = Packet("PartyState")
local PartyInvite = Packet("PartyInvite")
local PartyRespond = Packet("PartyRespond")
local PartyLeave = Packet("PartyLeave")
local RequestPartyState = Packet("RequestPartyState")
local RoundState = Packet("RoundState")

local Colors = UiTheme.Colors

local GUI_NAME = "LobbyHud"
local PANEL_PATH = { "HUD_3", "Container_Right", "party_background" }
local OVERLAY_NAME = "PartyUi"
local OVERLAY_ORDER = 25
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local IN_MATCH_PHASES = { Countdown = true, Active = true, Ending = true }
local PICKER_SIZE = Vector2.new(380, 400)
local PROMPT_SIZE = Vector2.new(360, 120)
local COUNTDOWN_REPAINT_SECONDS = 0.25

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

local PartyController = {}

local janitor = Janitor.new()
local tiles = Janitor.new()
local binding = Janitor.new()
local state: State = {
	leaderId = nil,
	isLeader = false,
	maxSize = PartyConfig.MaxSize,
	members = {},
	invites = {},
	sent = {},
}
local inMatch = false
local answered: { [number]: true } = {}

local panel: GuiObject? = nil
local membersFrame: Instance? = nil
local iconTemplate: ImageLabel? = nil
local addTemplate: GuiButton? = nil
local inviteText: TextLabel? = nil

local pickerBackdrop: TextButton? = nil
local pickerList: ScrollingFrame? = nil
local pickerLeave: TextButton? = nil
local prompt: Frame? = nil
local promptText: TextLabel? = nil
local promptTimer: TextLabel? = nil
local promptInvite: Invite? = nil

local function isMemberOnly(): boolean
	return state.leaderId ~= nil and not state.isLeader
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

local function readRows(list: any): { Row }
	local rows: { Row } = {}
	if type(list) ~= "table" then
		return rows
	end
	for _, entry in list do
		if type(entry) == "table" and type(entry.userId) == "number" and type(entry.name) == "string" then
			table.insert(rows, { userId = entry.userId, name = entry.name })
		end
	end
	return rows
end

local function closePicker()
	if pickerBackdrop then
		pickerBackdrop.Visible = false
	end
end

local function fillPicker()
	local list = pickerList
	if not list then
		return
	end
	UiTheme.ClearChildren(list)
	local inMine: { [number]: true } = {}
	for _, member in state.members do
		inMine[member.userId] = true
	end
	local me = Players.LocalPlayer
	local order = 0
	for _, other in Players:GetPlayers() do
		if other ~= me and not inMine[other.UserId] then
			order += 1
			local userId = other.UserId
			local sent = state.sent[userId] == true
			UiTheme.Row(list, {
				title = other.DisplayName,
				detail = `@{other.Name}`,
				layoutOrder = order,
				action = {
					text = if sent then "SENT" else "INVITE",
					color = Colors.Good,
					enabled = not sent and canInvite(),
					onClick = function()
						PartyInvite:Fire({ userId = userId })
						closePicker()
					end,
				},
			})
		end
	end
	if order == 0 then
		UiTheme.Label(list, {
			text = "Nobody else is here yet",
			size = UDim2.new(1, 0, 0, 40),
			textSize = 16,
			color = Colors.Muted,
			font = UiTheme.BodyFont,
		})
	end
	if pickerLeave then
		pickerLeave.Visible = state.leaderId ~= nil
	end
end

local function openPicker()
	if inMatch or not pickerBackdrop then
		return
	end
	fillPicker()
	pickerBackdrop.Visible = true
end

local function buildPicker(gui: ScreenGui)
	local backdrop: TextButton = UiTheme.New("TextButton", {
		Name = "PickerBackdrop",
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.55,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
	}, gui)
	backdrop.Activated:Connect(closePicker)

	local card = UiTheme.Card(backdrop, UDim2.fromOffset(PICKER_SIZE.X, PICKER_SIZE.Y), UDim2.fromScale(0.5, 0.5), "Picker")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Active = true
	UiTheme.BindScale(card)
	UiTheme.Label(card, {
		name = "Title",
		text = "Invite to party",
		size = UDim2.new(1, -24, 0, 40),
		position = UDim2.fromOffset(14, 6),
		textSize = 22,
		font = UiTheme.TitleFont,
		color = Colors.Accent,
		align = Enum.TextXAlignment.Left,
	})
	pickerList = UiTheme.List(card, 6, UDim2.fromOffset(12, 52), UDim2.new(1, -24, 1, -114))
	pickerLeave = UiTheme.Button(card, {
		name = "Leave",
		text = "LEAVE PARTY",
		color = Colors.Bad,
		size = UDim2.new(1, -24, 0, 40),
		position = UDim2.new(0, 12, 1, -10),
		anchor = Vector2.new(0, 1),
		textSize = 16,
		onClick = function()
			PartyLeave:Fire({})
			closePicker()
		end,
	})
	pickerBackdrop = backdrop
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
	local frame, text = prompt, promptText
	if not frame or not text then
		return
	end
	local invite = currentInvite()
	promptInvite = invite
	frame.Visible = invite ~= nil
	if not invite then
		return
	end
	text.Text = `{invite.name} invited you to a party`
	if promptTimer then
		promptTimer.Text = `{math.max(0, math.ceil(invite.deadline - os.clock()))}s`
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

local function buildPrompt(gui: ScreenGui)
	local card = UiTheme.Card(gui, UDim2.fromOffset(PROMPT_SIZE.X, PROMPT_SIZE.Y), UDim2.fromScale(0.5, 0.3), "Invite")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Visible = false
	UiTheme.BindScale(card)
	promptText = UiTheme.Label(card, {
		name = "Text",
		size = UDim2.new(1, -70, 0, 50),
		position = UDim2.fromOffset(14, 8),
		textSize = 17,
		wrap = true,
		align = Enum.TextXAlignment.Left,
	})
	promptTimer = UiTheme.Label(card, {
		name = "Timer",
		size = UDim2.fromOffset(48, 30),
		position = UDim2.new(1, -12, 0, 10),
		anchor = Vector2.new(1, 0),
		textSize = 15,
		color = Colors.Muted,
	})
	UiTheme.Button(card, {
		name = "Accept",
		text = "ACCEPT",
		color = Colors.Good,
		size = UDim2.new(0.5, -18, 0, 40),
		position = UDim2.new(0, 12, 1, -12),
		anchor = Vector2.new(0, 1),
		textSize = 16,
		onClick = function()
			respond(true)
		end,
	})
	UiTheme.Button(card, {
		name = "Decline",
		text = "DECLINE",
		color = Colors.Bad,
		size = UDim2.new(0.5, -18, 0, 40),
		position = UDim2.new(1, -12, 1, -12),
		anchor = Vector2.new(1, 1),
		textSize = 16,
		onClick = function()
			respond(false)
		end,
	})
	prompt = card
end

local function paintPanel()
	local root = panel
	if not root then
		return
	end
	root.Visible = not inMatch
	if inviteText then
		inviteText.Text = if isMemberOnly() then "LEAVE" else "INVITE"
	end

	local frame, icon, add = membersFrame, iconTemplate, addTemplate
	if not frame or not icon or not add then
		return
	end
	tiles:Cleanup()
	local members = shownMembers()
	for index, member in members do
		local tile = icon:Clone()
		tile.Image = HEADSHOT:format(member.userId)
		tile.LayoutOrder = index
		tile.Visible = true
		tile.Parent = frame
		tiles:Add(tile, "Destroy")
	end
	if not canInvite() then
		return
	end
	local open = math.min(PartyConfig.VisibleSlots, state.maxSize) - #members
	for slot = 1, open do
		local button = add:Clone()
		button.LayoutOrder = #members + slot
		button.Visible = true
		button.Parent = frame
		tiles:Add(button, "Destroy")
		tiles:Add(button.Activated:Connect(openPicker))
	end
end

local function applyState(data: any)
	if type(data) ~= "table" then
		return
	end
	local invites: { Invite } = {}
	local live: { [number]: true } = {}
	local now = os.clock()
	if type(data.invites) == "table" then
		for _, entry in data.invites do
			if type(entry) == "table" and type(entry.userId) == "number" and type(entry.name) == "string" then
				local expiresIn = if type(entry.expiresIn) == "number" then entry.expiresIn else PartyConfig.InviteSeconds
				table.insert(invites, { userId = entry.userId, name = entry.name, deadline = now + expiresIn })
				live[entry.userId] = true
			end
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
	paintPanel()
	paintPrompt()
	if pickerBackdrop and pickerBackdrop.Visible then
		fillPicker()
	end
end

local function applyRound(data: any)
	if type(data) ~= "table" or type(data.phase) ~= "string" then
		return
	end
	inMatch = IN_MATCH_PHASES[data.phase] == true and RoundView.InMatch(data, Players.LocalPlayer.UserId)
	if inMatch then
		closePicker()
	end
	paintPanel()
	paintPrompt()
end

local function findPath(root: Instance, path: { string }): Instance?
	local current: Instance? = root
	for _, name in path do
		current = current and current:FindFirstChild(name)
	end
	return current
end

local function unbindPanel()
	tiles:Cleanup()
	binding:Cleanup()
	panel = nil
	membersFrame = nil
	iconTemplate = nil
	addTemplate = nil
	inviteText = nil
end

local bindPanel: (gui: Instance) -> ()

function bindPanel(gui: Instance)
	unbindPanel()
	local root = findPath(gui, PANEL_PATH)
	if not root or not root:IsA("GuiObject") then
		warn(`[PartyController] {GUI_NAME}/{table.concat(PANEL_PATH, "/")} is missing`)
		return
	end
	local frame = root:FindFirstChild("party_members")
	local icon = frame and frame:FindFirstChild("player_icon")
	local add = frame and frame:FindFirstChild("add_button")
	local inviteButton = root:FindFirstChild("invite_button")
	if not frame or not icon or not icon:IsA("ImageLabel") or not add or not add:IsA("GuiButton") then
		warn("[PartyController] party_members needs a player_icon ImageLabel and an add_button")
		return
	end

	for _, child in frame:GetChildren() do
		if child == icon or child == add then
			child.Parent = nil
		elseif child.Name == "player_icon" or child.Name == "add_button" then
			child:Destroy()
		end
	end
	binding:Add(icon, "Destroy")
	binding:Add(add, "Destroy")
	local layout = frame:FindFirstChildOfClass("UIListLayout")
	if layout then
		layout.SortOrder = Enum.SortOrder.LayoutOrder
	end

	if inviteButton and inviteButton:IsA("GuiButton") then
		local text = inviteButton:FindFirstChild("button_text", true)
		inviteText = if text and text:IsA("TextLabel") then text else nil
		binding:Add(inviteButton.Activated:Connect(function()
			if isMemberOnly() then
				PartyLeave:Fire({})
			else
				openPicker()
			end
		end))
	else
		warn("[PartyController] party_background/invite_button is missing")
	end

	panel = root
	membersFrame = frame
	iconTemplate = icon
	addTemplate = add
	-- LobbyHud may be a ResetOnSpawn gui: a respawn replaces it, so bind the new copy.
	binding:Add(gui.AncestryChanged:Connect(function()
		if gui.Parent then
			return
		end
		unbindPanel()
		ClientReady.BindGui(GUI_NAME, bindPanel)
	end))
	paintPanel()
end

function PartyController:Init() end

function PartyController:Start()
	local gui = janitor:Add(UiTheme.Screen(OVERLAY_NAME, OVERLAY_ORDER, false), "Destroy") :: ScreenGui
	buildPicker(gui)
	buildPrompt(gui)

	local lobby = Loader.LobbyController
	inMatch = lobby ~= nil and lobby:IsInMatch()

	janitor:Add(PartyState.OnClientEvent:Connect(applyState), "Disconnect")
	janitor:Add(RoundState.OnClientEvent:Connect(applyRound), "Disconnect")
	local function refreshPicker()
		if pickerBackdrop and pickerBackdrop.Visible then
			fillPicker()
		end
	end
	janitor:Add(Players.PlayerAdded:Connect(refreshPicker))
	janitor:Add(Players.PlayerRemoving:Connect(function()
		task.defer(refreshPicker)
	end))

	local nextPaint = 0
	janitor:Add(RunService.Heartbeat:Connect(function()
		if not promptInvite then
			return
		end
		local now = os.clock()
		if now < nextPaint then
			return
		end
		nextPaint = now + COUNTDOWN_REPAINT_SECONDS
		paintPrompt()
	end))

	ClientReady.BindGui(GUI_NAME, bindPanel)
	RequestPartyState:Fire({})
end

return PartyController
