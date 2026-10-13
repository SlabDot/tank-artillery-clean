--!strict
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local HudFx = require("../Hud/HudFx")
local HudStyle = require("../Hud/HudStyle")
local HudWidgets = require("../Hud/HudWidgets")

local MapVotePacket = Packet("MapVote")

local ROOT_NAME = "Vote"
local TIMER_TEXT = "STARTING IN %d"
local VIP_TEXT = "  ·  VIP VOTE x%d"
local TICK_SECONDS = 0.25
local PICKED_SCALE = 1.06
local UNPICKED_FADE = 0.35

type Option = { button: GuiButton, name: TextLabel?, info: TextLabel?, votes: TextLabel?, picked: GuiObject? }

-- The terrain vote between PLAY AGAIN and the rematch on a match server: one authored `option` card per ArenaConfig
-- map style, each with its votes, the player's pick standing out, and a countdown to the rematch.
local MapVote = {}

local ui: { root: GuiObject?, panel: GuiObject?, timer: TextLabel?, template: GuiButton?, options: { [string]: Option } } =
	{ options = {} }
local endsAt = 0
local myWeight = 1
local tickToken = 0

local function label(parent: Instance, name: string): TextLabel?
	local found = parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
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
	local option: Option = {
		button = button,
		name = label(button, "name_text"),
		info = label(button, "info_text"),
		votes = label(button, "votes_text"),
		picked = if picked and picked:IsA("GuiObject") then picked else nil,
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
	if ui.timer then
		local left = math.max(0, math.ceil(endsAt - Workspace:GetServerTimeNow()))
		ui.timer.Text = string.format(TIMER_TEXT, left) .. (if myWeight > 1 then string.format(VIP_TEXT, myWeight) else "")
	end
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

function MapVote.Bind(gui: Instance)
	local root = gui:FindFirstChild(ROOT_NAME)
	if not root or not root:IsA("GuiObject") then
		warn(`[MapVote] {gui.Name}/{ROOT_NAME} is missing`)
		return
	end
	ui.root = root
	root.Visible = false
	local panel = root:FindFirstChild("panel")
	ui.panel = if panel and panel:IsA("GuiObject") then panel else nil
	ui.timer = label(root, "timer_text")
	local template = root:FindFirstChild("option", true)
	if template and template:IsA("GuiButton") then
		ui.template = template
		template.Visible = false
	else
		warn("[MapVote] Vote is missing its option template")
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
	myWeight = tonumber(state.myWeight) or 1
	if not root.Visible then
		root.Visible = true
		if ui.panel then
			HudFx.Pop(ui.panel, HudStyle.Motion.PanelPop)
		end
		Sfx.Play("UI_Open")
		runTimer()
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
		if option.name then
			option.name.Text = tostring(entry.name or id)
		end
		if option.info then
			option.info.Text = tostring(entry.blurb or "")
		end
		if option.votes then
			option.votes.Text = if count == 1 then "1 VOTE" elseif count > 1 then `{count} VOTES` else ""
		end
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
end

return MapVote
