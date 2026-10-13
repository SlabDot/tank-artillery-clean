--!strict
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local HudFx = require("../Hud/HudFx")
local HudWidgets = require("../Hud/HudWidgets")

local MapVotePacket = Packet("MapVote")

local PICKED_SCALE = 1.08
local UNPICKED_FADE = 0.35

type Option = { button: GuiButton, name: TextLabel?, votes: TextLabel?, picked: GuiObject? }

-- The results screen's map vote on a match server: one authored `option` per ArenaConfig map style, each showing its
-- votes; the player's pick stands out. The server tallies them for the rematch.
local MapVote = {}

local ui: { root: GuiObject?, template: GuiButton?, options: { [string]: Option } } = { options = {} }

local function label(parent: Instance, name: string): TextLabel?
	local found = HudWidgets.Find(parent, name)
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
	button.LayoutOrder = index
	button.Visible = true
	button.Parent = template.Parent
	local picked = HudWidgets.Find(button, "picked")
	local option: Option = {
		button = button,
		name = label(button, "name_text"),
		votes = label(button, "votes_text"),
		picked = if picked and picked:IsA("GuiObject") then picked else nil,
	}
	HudWidgets.PressFeedback(button)
	button.Activated:Connect(function()
		Sfx.Play("UI_Pop")
		MapVotePacket:Fire({ style = id })
	end)
	ui.options[id] = option
	return option
end

function MapVote.Bind(root: Instance?)
	if not root or not root:IsA("GuiObject") then
		warn("[MapVote] MatchResults is missing Results/footer/map_vote")
		return
	end
	ui.root = root
	root.Visible = false
	local template = HudWidgets.Find(root, "option")
	if template and template:IsA("GuiButton") then
		ui.template = template
		template.Visible = false
	else
		warn("[MapVote] map_vote is missing its option template")
	end
end

-- `state` is a RematchState payload.
function MapVote.Paint(state: { [string]: any })
	local root = ui.root
	if not root or type(state.options) ~= "table" then
		return
	end
	if not root.Visible then
		root.Visible = true
		HudFx.Pop(root, 0.6)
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
		if option.votes then
			option.votes.Text = if count > 0 then `{count}` else ""
		end
		if option.picked then
			option.picked.Visible = mine
		end
		if option.button:IsA("ImageButton") then
			option.button.ImageTransparency = if state.myVote and not mine then UNPICKED_FADE else 0
		end
		local scale = option.button:FindFirstChild("FxPick") :: UIScale?
		if not scale then
			local made = Instance.new("UIScale")
			made.Name = "FxPick"
			made.Parent = option.button
			scale = made
		end
		if scale then
			scale.Scale = if mine then PICKED_SCALE else 1
		end
	end
end

function MapVote.Hide()
	if ui.root then
		ui.root.Visible = false
	end
end

return MapVote
