--!strict
-- A list of authored player chips for a play-again choice: each player's headshot and name, a check once they are in,
-- dots while they decide, faded with a cross once they leave; a chip with a `status_text` also says so in words. A
-- party sits together behind its crowned leader, and your own group comes first.
local Players = game:GetService("Players")

local ResultsConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ResultsConfig")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local HudFx = require("../Hud/HudFx")
local AvatarPortrait = require("../View/AvatarPortrait")

export type Status = "In" | "Out" | "Deciding"
export type Row = { userId: number, name: string, status: Status, leader: number? }

type Chip = {
	root: GuiObject,
	avatar: ImageLabel?,
	stroke: UIStroke?,
	crown: GuiObject?,
	status: ImageLabel?,
	dots: { TextLabel },
	names: { TextLabel },
	words: { TextLabel },
	shown: Status?,
}

export type Strip = {
	frame: GuiObject,
	template: GuiObject?,
	chips: { [number]: Chip },
	bots: GuiObject?,
	botsText: { TextLabel },
	dotsToken: number,
}

local TEMPLATE = "player_chip"
-- The status badge's art for each status, from attributes on the template's `status`; no art hides the badge.
local IMAGES: { [Status]: string } = { In = "InImage", Out = "OutImage", Deciding = "WaitImage" }
local OUT_FADE = 0.5
local OWN_STROKE = Color3.new(1, 1, 1)
local STATUS_PUNCH = 1.35
local DOTS = { ".", "..", "..." }
local DOTS_SECONDS = 0.4

local PlayerChips = {}

local log = Log.new("PlayerChips")

local function labelsNamed(parent: Instance, name: string): { TextLabel }
	local list = {}
	for _, child in parent:GetChildren() do
		if child:IsA("TextLabel") and (child.Name == name or child.Name == `{name}_shadow`) then
			table.insert(list, child)
		end
	end
	return list
end

local function setText(labels: { TextLabel }, text: string)
	for _, label in labels do
		label.Text = text
	end
end

function PlayerChips.Bind(frame: GuiObject): Strip
	local template = frame:FindFirstChild(TEMPLATE)
	if template and template:IsA("GuiObject") then
		template.Visible = false
	else
		local guiPath = string.gsub(frame:GetFullName(), "^Players%.[^%.]+%.PlayerGui%.", "")
		local where = `{guiPath}/{TEMPLATE}`
		log:WarnOnce(where, "%s is missing; this list shows no player chips", where)
	end
	local bots = frame:FindFirstChild("bots")
	return {
		frame = frame,
		template = if template and template:IsA("GuiObject") then template else nil,
		chips = {},
		bots = if bots and bots:IsA("GuiObject") then bots else nil,
		botsText = if bots then labelsNamed(bots, "bots_text") else {},
		dotsToken = 0,
	}
end

local function makeChip(strip: Strip, userId: number): Chip?
	local template = strip.template
	if not template then
		return nil
	end
	local root = template:Clone()
	root.Name = `chip_{userId}`
	root.Visible = true
	root.Parent = strip.frame
	local avatar = root:FindFirstChild("avatar")
	local stroke = avatar and avatar:FindFirstChildOfClass("UIStroke")
	local crown = root:FindFirstChild("crown")
	local status = root:FindFirstChild("status")
	local chip: Chip = {
		root = root,
		avatar = if avatar and avatar:IsA("ImageLabel") then avatar else nil,
		stroke = stroke,
		crown = if crown and crown:IsA("GuiObject") then crown else nil,
		status = if status and status:IsA("ImageLabel") then status else nil,
		dots = labelsNamed(root, "dots_text"),
		names = labelsNamed(root, "name_text"),
		words = labelsNamed(root, "status_text"),
		shown = nil,
	}
	if chip.avatar then
		AvatarPortrait.Fill(chip.avatar, userId)
	end
	if stroke and userId == Players.LocalPlayer.UserId then
		stroke.Color = OWN_STROKE
	end
	return chip
end

local function paintStatus(strip: Strip, chip: Chip, status: Status)
	local changed = chip.shown ~= nil and chip.shown ~= status
	chip.shown = status
	local template = strip.template
	local badge = chip.status
	if badge then
		local art = template and template:FindFirstChild("status")
		local image = art and art:GetAttribute(IMAGES[status])
		if type(image) == "string" then
			badge.Image = image
		end
		badge.Visible = type(image) == "string"
		if changed and badge.Visible then
			HudFx.Punch(badge, STATUS_PUNCH)
			Sfx.Play("UI_Pop")
		end
	end
	for _, dots in chip.dots do
		dots.Visible = status == "Deciding"
	end
	setText(chip.words, ResultsConfig.PlayAgain.Status[status])
	local color = template and template:FindFirstChild("status_text")
	local tint = color and color:GetAttribute(`{status}Color`)
	for _, word in chip.words do
		if word.Name == "status_text" and typeof(tint) == "Color3" then
			word.TextColor3 = tint
		end
	end
	local fade = if status == "Out" then OUT_FADE else 0
	if chip.avatar then
		chip.avatar.ImageTransparency = fade
	end
	for _, name in chip.names do
		name.TextTransparency = fade
	end
end

-- Leaders and players on their own in server order, each party's members right after its leader, and the local
-- player's group first.
local function ordered(rows: { Row }): { Row }
	local me = Players.LocalPlayer.UserId
	local mine: number? = nil
	for _, row in rows do
		if row.userId == me then
			mine = row.leader or row.userId
		end
	end
	local heads: { Row } = {}
	local place: { [Row]: number } = {}
	for index, row in rows do
		place[row] = index
		if not row.leader or row.leader == row.userId then
			table.insert(heads, row)
		end
	end
	table.sort(heads, function(a, b)
		local aMine, bMine = a.userId == mine, b.userId == mine
		if aMine ~= bMine then
			return aMine
		end
		return place[a] < place[b]
	end)
	local list: { Row } = {}
	for _, head in heads do
		table.insert(list, head)
		for _, row in rows do
			if row.leader == head.userId and row.userId ~= head.userId then
				table.insert(list, row)
			end
		end
	end
	return list
end

local function runDots(strip: Strip)
	strip.dotsToken += 1
	local token = strip.dotsToken
	task.spawn(function()
		local step = 0
		while token == strip.dotsToken and strip.frame.Parent do
			step = step % #DOTS + 1
			for _, chip in strip.chips do
				if chip.shown == "Deciding" then
					setText(chip.dots, DOTS[step])
					setText(chip.words, ResultsConfig.PlayAgain.Status.Deciding .. DOTS[step])
				end
			end
			task.wait(DOTS_SECONDS)
		end
	end)
end

-- `bots` is how many seats bots will fill; `animate` pops chips in as they first appear.
function PlayerChips.Paint(strip: Strip, rows: { Row }, bots: number, animate: boolean)
	local seen: { [number]: boolean } = {}
	local deciding = false
	for index, row in ordered(rows) do
		seen[row.userId] = true
		local fresh = strip.chips[row.userId] == nil
		local chip = strip.chips[row.userId] or makeChip(strip, row.userId)
		if not chip then
			return
		end
		strip.chips[row.userId] = chip
		chip.root.LayoutOrder = index
		setText(chip.names, row.name)
		if chip.crown then
			local members = false
			for _, other in rows do
				members = members or (other.leader == row.userId and other.userId ~= row.userId)
			end
			chip.crown.Visible = row.leader == row.userId and members
		end
		paintStatus(strip, chip, row.status)
		deciding = deciding or row.status == "Deciding"
		if fresh and animate then
			HudFx.Pop(chip.root, 0, (index - 1) * 0.04)
		end
	end
	for userId, chip in strip.chips do
		if not seen[userId] then
			chip.root:Destroy()
			strip.chips[userId] = nil
		end
	end
	if strip.bots then
		strip.bots.Visible = bots > 0
		strip.bots.LayoutOrder = #rows + 1
	end
	local labels = ResultsConfig.PlayAgain
	setText(strip.botsText, if bots == 1 then labels.Bot else string.format(labels.Bots, bots))
	if deciding then
		runDots(strip)
	else
		strip.dotsToken += 1
	end
end

function PlayerChips.Clear(strip: Strip)
	strip.dotsToken += 1
	for userId, chip in strip.chips do
		chip.root:Destroy()
		strip.chips[userId] = nil
	end
end

return PlayerChips
