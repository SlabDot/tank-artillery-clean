--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local HudFx = require("../Hud/HudFx")
local HudStyle = require("../Hud/HudStyle")
local HudWidgets = require("../Hud/HudWidgets")
local AvatarPortrait = require("../View/AvatarPortrait")
local PlayerChips = require("./PlayerChips")

local MapVotePacket = Packet("MapVote")

local ROOT_NAME = "Vote"
local TIMER_TEXT = "STARTING IN %d"
local TICK_SECONDS = 0.25
local PICKED_SCALE = 1.06
local UNPICKED_FADE = 0.35
local VOTES_PUNCH = 1.25
-- Past this many voters a card shows this many heads and "+n".
local MAX_HEADS = 4
-- A VIP's head on a card gets a gold ring: their pick wins a tie.
local VIP_RING = Color3.fromRGB(255, 196, 30)

type Option = {
	button: GuiButton,
	name: { TextLabel },
	info: { TextLabel },
	votes: { TextLabel },
	picked: GuiObject?,
	voters: GuiObject?,
	more: { TextLabel },
	heads: { [number]: ImageLabel },
	count: number,
}

-- The terrain vote between PLAY AGAIN and the rematch: one authored `option` card per ArenaConfig map style, each with
-- its votes and the heads of who picked it, the player's pick standing out, who has voted, and a countdown.
local MapVote = {}

local log = Log.new("MapVote")

local ui: {
	root: GuiObject?,
	panel: GuiObject?,
	timer: { TextLabel },
	vip: { TextLabel },
	template: GuiButton?,
	options: { [string]: Option },
	strip: PlayerChips.Strip?,
} =
	{ timer = {}, vip = {}, options = {} }
local endsAt = 0
local tickToken = 0

-- A label and its `<name>_shadow` copy, anywhere under `parent`.
local function labels(parent: Instance, name: string): { TextLabel }
	local list: { TextLabel } = {}
	for _, path in { name, `{name}_shadow` } do
		local found = parent:FindFirstChild(path, true)
		if found and found:IsA("TextLabel") then
			table.insert(list, found)
		end
	end
	return list
end

local function setTexts(list: { TextLabel }, text: string)
	for _, label in list do
		label.Text = text
	end
end

local function optionFor(id: string, index: number): Option?
	local made = ui.options[id]
	local template = ui.template
	if made or not template then
		return made
	end
	local button = template:Clone()
	button.Name = `option_{id}`
	local art = ImagesConfig.TerrainCard(id)
	if art ~= "" and button:IsA("ImageButton") then
		button.Image = art
	end
	button.LayoutOrder = index
	button.Visible = true
	button.Parent = template.Parent
	local picked = button:FindFirstChild("picked")
	local voters = button:FindFirstChild("voters", true)
	local voter = voters and voters:FindFirstChild("voter")
	if voter and voter:IsA("GuiObject") then
		voter.Visible = false
	end
	local option: Option = {
		button = button,
		name = labels(button, "name_text"),
		info = labels(button, "info_text"),
		votes = labels(button, "votes_text"),
		picked = if picked and picked:IsA("GuiObject") then picked else nil,
		voters = if voters and voters:IsA("GuiObject") then voters else nil,
		more = if voters then labels(voters, "more_text") else {},
		heads = {},
		count = 0,
	}
	local scale = Instance.new("UIScale")
	scale.Name = "FxPick"
	scale.Parent = button
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		Sfx.Play("UI_Pop")
		MapVotePacket:Fire({ style = id })
	end)
	ui.options[id] = option
	return option
end

local function paintTimer()
	local left = math.max(0, math.ceil(endsAt - Workspace:GetServerTimeNow()))
	setTexts(ui.timer, string.format(TIMER_TEXT, left))
end

local function runTimer()
	tickToken += 1
	local token = tickToken
	task.spawn(function()
		while token == tickToken and ui.root and ui.root.Visible do
			paintTimer()
			task.wait(TICK_SECONDS)
		end
	end)
end

-- The heads of who picked this card, VIPs ringed in gold; a head is filled once and kept while its vote stands.
local function paintVoters(option: Option, voters: { { userId: number, vip: boolean } })
	local holder = option.voters
	local template = holder and holder:FindFirstChild("voter")
	if not holder or not template or not template:IsA("ImageLabel") then
		return
	end
	local shown: { [number]: boolean } = {}
	for index, voter in voters do
		if index > MAX_HEADS and #voters > MAX_HEADS + 1 then
			break
		end
		shown[voter.userId] = true
		local head = option.heads[voter.userId]
		if not head then
			local made = template:Clone()
			made.Name = `voter_{voter.userId}`
			made.Visible = true
			made.Parent = holder
			AvatarPortrait.Fill(made, voter.userId)
			HudFx.Pop(made, 0.4)
			option.heads[voter.userId] = made
			head = made
		end
		head.LayoutOrder = index
		local ring = head:FindFirstChildOfClass("UIStroke")
		local rest = template:FindFirstChildOfClass("UIStroke")
		if ring and rest then
			ring.Color = if voter.vip then VIP_RING else rest.Color
		end
	end
	for userId, head in option.heads do
		if not shown[userId] then
			head:Destroy()
			option.heads[userId] = nil
		end
	end
	local extra = #voters - MAX_HEADS
	for _, label in option.more do
		label.Visible = extra > 1
		label.Text = `+{extra}`
	end
end

function MapVote.Bind(gui: Instance)
	local root = gui:FindFirstChild(ROOT_NAME)
	if not root or not root:IsA("GuiObject") then
		log:WarnOnce(`{gui.Name}/{ROOT_NAME}`, "%s/%s is missing; there is no map vote", gui.Name, ROOT_NAME)
		return
	end
	ui.root = root
	root.Visible = false
	local panel = root:FindFirstChild("panel")
	ui.panel = if panel and panel:IsA("GuiObject") then panel else nil
	ui.timer = labels(root, "timer_text")
	ui.vip = labels(root, "vip_text")
	local players = root:FindFirstChild("players", true)
	ui.strip = if players and players:IsA("GuiObject") then PlayerChips.Bind(players) else nil
	local template = root:FindFirstChild("option", true)
	if template and template:IsA("GuiButton") then
		ui.template = template
		template.Visible = false
	else
		log:WarnOnce(
			`{gui.Name}/{ROOT_NAME}/option`,
			"%s/%s has no option GuiButton template; the map vote shows no choices",
			gui.Name,
			ROOT_NAME
		)
	end
end

function MapVote.IsOpen(): boolean
	return ui.root ~= nil and ui.root.Visible
end

-- `state` is a RematchState payload in its "Vote" stage.
function MapVote.Show(state: { [string]: any })
	local root = ui.root
	if not root or type(state.options) ~= "table" then
		return
	end
	endsAt = tonumber(state.endsAt) or Workspace:GetServerTimeNow()
	if not root.Visible then
		root.Visible = true
		if ui.panel then
			HudFx.Pop(ui.panel, HudStyle.Motion.PanelPop)
		end
		Sfx.Play("UI_Open")
		runTimer()
	end
	local me = Players.LocalPlayer.UserId
	local rows: { PlayerChips.Row } = {}
	local votersOf: { [string]: { { userId: number, vip: boolean } } } = {}
	local myVip = false
	for _, player in if type(state.players) == "table" then state.players else {} do
		if type(player) ~= "table" or type(player.userId) ~= "number" or player.choice ~= "Again" then
			continue
		end
		local vote = if type(player.vote) == "string" then player.vote else nil
		table.insert(rows, {
			userId = player.userId,
			name = tostring(player.name or "?"),
			status = if vote then "In" else "Deciding",
			leader = if type(player.leader) == "number" then player.leader else nil,
		})
		if vote then
			votersOf[vote] = votersOf[vote] or {}
			table.insert(votersOf[vote], { userId = player.userId, vip = player.vip == true })
		end
		myVip = myVip or (player.userId == me and player.vip == true)
	end
	for _, label in ui.vip do
		label.Visible = myVip
	end
	if ui.strip then
		ui.strip.frame.Visible = #rows > 1
		PlayerChips.Paint(ui.strip, rows, 0, true)
	end
	local votes = if type(state.votes) == "table" then state.votes else {}
	for index, entry in state.options do
		local id = if type(entry) == "table" then tostring(entry.id) else nil
		local option = id and optionFor(id, index)
		if not option or not id then
			continue
		end
		local count = tonumber(votes[id]) or 0
		local mine = state.myVote == id
		setTexts(option.name, tostring(entry.name or id))
		setTexts(option.info, tostring(entry.blurb or ""))
		setTexts(option.votes, if count == 1 then "1 VOTE" elseif count > 1 then `{count} VOTES` else "")
		if count > option.count and option.votes[1] then
			HudFx.Punch(option.votes[1], VOTES_PUNCH)
		end
		option.count = count
		paintVoters(option, votersOf[id] or {})
		if option.picked then
			option.picked.Visible = mine
		end
		if option.button:IsA("ImageButton") then
			option.button.ImageTransparency = if state.myVote and not mine then UNPICKED_FADE else 0
		end
		local scale = option.button:FindFirstChild("FxPick")
		if scale and scale:IsA("UIScale") then
			scale.Scale = if mine then PICKED_SCALE else 1
		end
	end
	paintTimer()
end

function MapVote.Hide()
	tickToken += 1
	if ui.root then
		ui.root.Visible = false
	end
	if ui.strip then
		PlayerChips.Clear(ui.strip)
	end
	for _, option in ui.options do
		for userId, head in option.heads do
			head:Destroy()
			option.heads[userId] = nil
		end
		option.count = 0
	end
end

return MapVote
