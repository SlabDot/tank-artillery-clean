--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ChallengeConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ChallengeConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local GuideGate = require("@game/ReplicatedStorage/Shared/Util/Match/GuideGate")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")

local QueueState = Packet("QueueState")
local StartPractice = Packet("StartPractice")

local MODES_GUI = "QueueGameModes"
local MODES_PANEL = "GameModes"
local PAGE = "challenges_page"
local CARD = "challenge_card"
-- Sample cards authored in Studio so the page can be previewed there.
local PREVIEW = "_preview"
local BOSS_KIND = "Boss"
local FIGHT_TEXT = "FIGHT!"
local LEADER_TEXT = "LEADER STARTS"
local LEADER_ONLY_TEXT = "Only your party leader can start a challenge"
local IN_MATCH_ATTRIBUTE = "InMatch"
-- Difficulty reads as gradient text in its own hue (a TextStyle preset), like the daily cards.
local DIFFICULTY: { [string]: { text: string, style: string } } = {
	Easy = { text = "EASY", style = "Uncommon" },
	Normal = { text = "NORMAL", style = "Rare" },
	Hard = { text = "HARD", style = "Mythic" },
}

type Card = { challenge: ChallengeConfig.Challenge, card: GuiObject }

-- The Play menu's CHALLENGES tab: a card per boss challenge. The server decides who may start one.
local ChallengesController = {}

local log = Log.new("ChallengesController")
local janitor = Janitor.new()
local cards: { Card } = {}
local partySize = 1
local leader = true

local function find(parent: Instance?, name: string): any
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function setText(parent: Instance?, name: string, value: string)
	local label = find(parent, name)
	if label and label:IsA("TextLabel") then
		label.Text = value
	else
		log:WarnOnce(`missing_{name}`, "%s/.../%s/%s is missing", MODES_GUI, CARD, name)
	end
end

local function matchup(boss: ChallengeConfig.Boss): string
	if partySize > 1 then
		return `YOUR PARTY ({partySize}) VS {boss.name}`
	end
	return `YOU VS {boss.name}`
end

local function paintCard(entry: Card)
	local card, challenge = entry.card, entry.challenge
	setText(find(card, "banner"), "name_text", string.upper(challenge.name))
	local level = DIFFICULTY[challenge.difficulty]
	local difficulty = find(find(card, "difficulty"), "chip_text")
	if difficulty and difficulty:IsA("TextLabel") and level then
		difficulty.Text = level.text
		TextStyle.Apply(difficulty, level.style)
	end
	setText(card, "enemy_text", matchup(challenge.boss))
	setText(find(card, "twist"), "chip_text", challenge.twist)
	setText(find(card, "reward"), "reward_text", challenge.reward)
	setText(find(card, "play_button"), "button_text", if partySize > 1 and not leader then LEADER_TEXT else FIGHT_TEXT)
end

local function paint()
	for _, entry in cards do
		paintCard(entry)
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

-- Only what the client can already see is refused here; the server checks everything again.
local function blocked(): string?
	local player = Players.LocalPlayer
	if GuideGate.Busy(player) then
		return "Finish the tutorial first"
	elseif player:GetAttribute(IN_MATCH_ATTRIBUTE) == true then
		return "You're in a match - finish it first"
	elseif partySize > 1 and not leader then
		return LEADER_ONLY_TEXT
	end
	return nil
end

local function fight(button: GuiObject, challenge: ChallengeConfig.Challenge)
	local reason = blocked()
	if reason then
		refuse(button, reason)
		return
	end
	Sfx.Play("UI_Pop")
	StartPractice:Fire({ kind = BOSS_KIND, challengeId = challenge.id })
	LobbyPanels.Close(MODES_PANEL)
end

local function template(holder: Instance): GuiObject?
	local found: GuiObject? = nil
	for _, child in holder:GetChildren() do
		if child.Name == PREVIEW then
			child:Destroy()
			continue
		end
		if child.Name ~= CARD or not child:IsA("GuiObject") then
			continue
		end
		if found then
			child:Destroy()
		else
			found = child
		end
	end
	return found
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(MODES_GUI)
	local page = find(find(gui, "background"), PAGE)
	local holder = find(page, "cards")
	if not holder then
		log:WarnOnce("missing_page", "%s/.../%s/cards is missing", MODES_GUI, PAGE)
		return false
	end
	local card = template(holder)
	if not card then
		log:WarnOnce("missing_card", "%s/.../%s/cards/%s is missing", MODES_GUI, PAGE, CARD)
		return false
	end
	card.Visible = false
	for index, challenge in ChallengeConfig.Challenges do
		local copy = card:Clone()
		copy.Name = `{CARD}_{challenge.id}`
		copy.LayoutOrder = index
		copy.Visible = true
		local banner = find(copy, "banner")
		if banner and banner:IsA("ImageLabel") then
			banner.Image = challenge.banner
		end
		local button = find(copy, "play_button")
		if button and button:IsA("GuiButton") then
			UiMotion.Button(button)
			janitor:Add(button.Activated:Connect(function()
				fight(button, challenge)
			end), "Disconnect")
		else
			log:WarnOnce("missing_play_button", "%s/.../%s/play_button is missing", MODES_GUI, CARD)
		end
		copy.Parent = holder
		janitor:Add(copy, "Destroy")
		table.insert(cards, { challenge = challenge, card = copy })
	end
	return true
end

local function onQueue(data: any)
	if type(data) ~= "table" then
		return
	end
	partySize = if type(data.party) == "number" then math.max(1, math.floor(data.party)) else 1
	leader = data.leader ~= false
	paint()
end

function ChallengesController:Refresh()
	paint()
end

function ChallengesController:Init() end

function ChallengesController:Start()
	if not bind() then
		return
	end
	janitor:Add(QueueState.OnClientEvent:Connect(onQueue), "Disconnect")
	paint()
end

return ChallengesController
