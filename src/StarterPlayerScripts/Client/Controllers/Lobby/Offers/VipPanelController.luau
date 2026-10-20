--!strict
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local PremiumShopConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local RandomOdds = require("@game/ReplicatedStorage/Shared/Util/Data/RandomOdds")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local LevelTrack = require("../Progress/LevelTrack")
local LobbyPanels = require("../LobbyPanels")
local UiMotion = require("../../Core/Ui/UiMotion")

local PromptGamepass = Packet("PromptGamepass")
local PromptSubscription = Packet("PromptSubscription")

local PANEL_NAME = "Vip"
local LEVELS_PANEL = "LevelRewards"
local GUI_NAME = "LobbyVip"
local ROOT_NAME = "Vip"
local VIP_ATTRIBUTE = "VipPerksActive"
local CLUB_ATTRIBUTE = "ClubMember"
local TITLE_STYLE = "TitleGold"
local RAYS_DEGREES_PER_SECOND = 20
local HERO_BOB = 0.012
local HERO_BOB_SPEED = 2.2
local OWNED_POP = 1.15

-- The VIP gamepass, sold like a season pass: its perks, the gold level-road rewards it opens (and how many are
-- already waiting), a Robux buy button, and once owned a way to the Level Rewards panel. Beside it the Tank Club
-- monthly subscription (SubscriptionService). Roblox Premium members get their own small line.
local VipPanelController = {}

local log = Log.new("VipPanelController")

type Ui = {
	root: GuiObject,
	rays: GuiObject?,
	hero: GuiObject?,
	heroHome: UDim2?,
	perks: { GuiObject },
	waiting: TextLabel?,
	buy: GuiButton?,
	price: TextLabel?,
	owned: GuiObject?,
	premium: GuiObject?,
	clubJoin: GuiObject?,
	clubActive: GuiObject?,
}

local janitor = Janitor.new()
local openJanitor = Janitor.new()
local ui: Ui? = nil
local wasVip = false

local function find(parent: Instance, name: string): Instance?
	return parent:FindFirstChild(name, true)
end

local function gui(parent: Instance, name: string): GuiObject?
	local found = find(parent, name)
	return if found and found:IsA("GuiObject") then found else nil
end

local function text(parent: Instance, name: string): TextLabel?
	local found = find(parent, name)
	return if found and found:IsA("TextLabel") then found else nil
end

local function currentLevel(): number
	local data = Players.LocalPlayer:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	return (PlayerLevel.FromXp(if xp and xp:IsA("NumberValue") then xp.Value else 0))
end

local function paint()
	local view = ui
	if not view then
		return
	end
	local vip = LevelTrack.IsVip()
	local current = currentLevel()
	if view.buy then
		view.buy.Visible = not vip
	end
	if view.owned then
		view.owned.Visible = vip
	end
	if view.price then
		view.price.Text = Format.Comma(PremiumShopConfig.GamePasses.VIP.Robux)
	end
	if view.waiting then
		local count = #LevelTrack.VipPending(current, not vip)
		view.waiting.Text = if count == 0
			then "A GOLD REWARD ON EVERY LEVEL"
			elseif vip then `{count} VIP REWARD{if count == 1 then "" else "S"} TO CLAIM!`
			else `{count} REWARD{if count == 1 then "" else "S"} WAITING FOR YOU!`
	end
	if view.premium then
		view.premium.Visible = Players.LocalPlayer.MembershipType ~= Enum.MembershipType.Premium
	end
	local member = Players.LocalPlayer:GetAttribute(CLUB_ATTRIBUTE) == true
	if view.clubJoin then
		view.clubJoin.Visible = not member
	end
	if view.clubActive then
		view.clubActive.Visible = member
	end
	if vip and not wasVip and view.root.Visible and view.owned then
		UiMotion.Pop(view.owned, OWNED_POP)
		Sfx.Play("Reveal_Chime")
	end
	wasVip = vip
end

local function open()
	local view = ui
	if not view then
		return
	end
	view.root.Visible = true
	wasVip = LevelTrack.IsVip()
	paint()
	UiMotion.Stagger(view.perks)
	openJanitor:Add(RunService.RenderStepped:Connect(function(dt: number)
		if view.rays then
			view.rays.Rotation = (view.rays.Rotation + dt * RAYS_DEGREES_PER_SECOND) % 360
		end
		local hero, home = view.hero, view.heroHome
		if hero and home then
			hero.Position = home + UDim2.fromScale(0, math.sin(os.clock() * HERO_BOB_SPEED) * HERO_BOB)
		end
	end), "Disconnect")
end

local function close()
	openJanitor:Cleanup()
	if ui then
		ui.root.Visible = false
	end
end

-- Opens the VIP panel (the shop's VIP card and the locked VIP rewards call this).
function VipPanelController:Show()
	LobbyPanels.Open(PANEL_NAME)
end

local function connect(button: Instance?, onClick: () -> ())
	if button and button:IsA("GuiButton") then
		UiMotion.Button(button)
		janitor:Add(button.Activated:Connect(onClick), "Disconnect")
	end
end

local function bind(): boolean
	local screen = ClientReady.WaitForGui(GUI_NAME)
	local root = screen and screen:FindFirstChild(ROOT_NAME)
	if not root or not root:IsA("GuiObject") then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing; the VIP panel is not bound", GUI_NAME, ROOT_NAME)
		return false
	end
	root.Visible = false
	local perks: { GuiObject } = {}
	local list = find(root, "perks")
	if list then
		for _, row in list:GetChildren() do
			if row:IsA("GuiObject") then
				table.insert(perks, row)
			end
		end
	end
	table.sort(perks, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	local hero = gui(root, "hero")
	local buyButton = find(root, "buy_button")
	ui = {
		root = root,
		rays = gui(root, "rays"),
		hero = hero,
		heroHome = if hero then hero.Position else nil,
		perks = perks,
		waiting = text(root, "waiting_text"),
		buy = if buyButton and buyButton:IsA("GuiButton") then buyButton else nil,
		price = if buyButton then text(buyButton, "price_text") else nil,
		owned = gui(root, "owned"),
		premium = gui(root, "premium"),
		clubJoin = gui(root, "club_join"),
		clubActive = gui(root, "club_active"),
	}
	local title = text(root, "title")
	if title then
		TextStyle.Apply(title, TITLE_STYLE)
	end
	connect(buyButton, function()
		PromptGamepass:Fire({ key = "VIP" })
	end)
	connect(find(root, "club_join"), function()
		PromptSubscription:Fire({})
	end)
	connect(find(root, "levels_button"), function()
		LobbyPanels.Open(LEVELS_PANEL)
	end)
	-- Both reach the road's crates through Robux, so their odds show before buying: VIP opens the VIP road, and the
	-- Tank Club doubles every level reward as well as opening it.
	local vipItems = RandomOdds.VipRoadItems()
	local clubItems = RandomOdds.LevelRoadItems()
	for _, id in vipItems do
		if not table.find(clubItems, id) then
			table.insert(clubItems, id)
		end
	end
	for cardName, items in ({ vip_card = vipItems, club_card = clubItems } :: { [string]: { string } }) do
		local card = find(root, cardName)
		connect(card and find(card, "odds_button"), function()
			local odds = Loader.OddsPanelController
			if odds then
				odds:ShowItems(items)
			end
		end)
	end
	connect(find(root, "premium_button"), function()
		pcall(function()
			MarketplaceService:PromptPremiumPurchase(Players.LocalPlayer)
		end)
	end)
	connect(find(root, "close"), function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	return true
end

function VipPanelController:Init() end

function VipPanelController:Start()
	if not bind() then
		return
	end
	janitor:Add(openJanitor, "Destroy")
	LobbyPanels.Register(PANEL_NAME, {
		root = function()
			return if ui then ui.root else nil
		end,
		open = open,
		close = close,
	})
	local player = Players.LocalPlayer
	janitor:Add(player:GetAttributeChangedSignal(VIP_ATTRIBUTE):Connect(paint), "Disconnect")
	janitor:Add(player:GetAttributeChangedSignal(CLUB_ATTRIBUTE):Connect(paint), "Disconnect")
	janitor:Add(player:GetPropertyChangedSignal("MembershipType"):Connect(paint), "Disconnect")
end

return VipPanelController
