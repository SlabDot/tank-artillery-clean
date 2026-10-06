--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

local FriendBoostUpdate = Packet("FriendBoostUpdate")
local RequestFriendBoostData = Packet("RequestFriendBoostData")

local Colors = UiTheme.Colors

local BOOST_PER_FRIEND = 5
local HOW_TO_PLAY = table.concat({
	"Take turns firing at rival tanks. Wind bends every shot.",
	"Move with A and D, aim with the arrow keys, fire with Space.",
	"Q and E switch weapons. On a phone use the on-screen buttons.",
	"Blasts carve craters out of the ground. Last tank standing wins.",
	"Win matches to earn currency, level up tanks and unlock more.",
}, "\n\n")

local InfoPanelController = {}

local janitor = Janitor.new()
local boostLabel: TextLabel? = nil

local function paintBoost(friendCount: number)
	if boostLabel then
		boostLabel.Text = `Friend boost: +{friendCount * BOOST_PER_FRIEND}%`
	end
end

local function build(body: Frame)
	UiTheme.Label(body, {
		name = "HowToPlay",
		text = HOW_TO_PLAY,
		size = UDim2.new(1, 0, 1, -56),
		textSize = 16,
		font = UiTheme.BodyFont,
		align = Enum.TextXAlignment.Left,
		valign = Enum.TextYAlignment.Top,
		wrap = true,
	})
	boostLabel = UiTheme.Label(body, {
		name = "Boost",
		size = UDim2.new(1, -170, 0, 40),
		position = UDim2.new(0, 0, 1, -44),
		textSize = 16,
		color = Colors.Accent,
		align = Enum.TextXAlignment.Left,
	})
	paintBoost(0)
	UiTheme.Button(body, {
		name = "Invite",
		text = "Invite friends",
		color = Colors.Blue,
		size = UDim2.fromOffset(160, 40),
		position = UDim2.new(1, 0, 1, -44),
		anchor = Vector2.new(1, 0),
		textSize = 15,
		onClick = function()
			pcall(function()
				if SocialService:CanSendGameInviteAsync(Players.LocalPlayer) then
					SocialService:PromptGameInvite(Players.LocalPlayer)
				end
			end)
		end,
	})
end

function InfoPanelController:Init() end

function InfoPanelController:Start()
	janitor:Add(FriendBoostUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and type(data.FriendCount) == "number" then
			paintBoost(data.FriendCount)
		end
	end), "Disconnect")

	Loader.LobbyController:RegisterPanel({
		id = "Info",
		title = "Info",
		icon = "❓",
		order = 5,
		size = Vector2.new(560, 380),
		build = build,
	})
	RequestFriendBoostData:Fire({})
end

return InfoPanelController
