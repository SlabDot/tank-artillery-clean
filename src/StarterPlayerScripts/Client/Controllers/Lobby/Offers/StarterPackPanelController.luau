--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local PremiumShopConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local FixedPrize = require("@game/ReplicatedStorage/Shared/Util/Data/FixedPrize")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local LobbyPanels = require("../LobbyPanels")
local ShopText = require("../../Shop/Views/ShopText")
local UiMotion = require("../../Core/Ui/UiMotion")

local PromptProduct = Packet("PromptProduct")

local PANEL_NAME = "StarterPack"
local GUI_NAME = "LobbyStarterPack"
local ROOT_NAME = "StarterPack"
local STARTER_KEY = "StarterPack"
-- When the limited offer ends; 0 once it is over or bought (MonetizationService).
local STARTER_ATTRIBUTE = "StarterOfferEndsAt"
local HURRY_SECONDS = 60
local HURRY_COLOR = Color3.fromRGB(255, 70, 60)
local RAYS_DEGREES_PER_SECOND = 20
local HERO_BOB = 0.012
local HERO_BOB_SPEED = 2.2
-- Closing, the panel shrinks into the HUD's offer card, so the player sees where the offer still waits.
local HUD_GUI = "LobbyHud"
local HUD_CARD_PATH = { "HUD_3", "Container_Right", "offer_slot", "offer_card" }
local FLY_SECONDS = 0.45
local LANDED_POP = 1.15

-- The limited Starter Pack in the VIP panel's style: what is in it, the countdown, and a Robux buy button.
local StarterPackPanelController = {}

local log = Log.new("StarterPackPanelController")

type Ui = {
	root: GuiObject,
	card: GuiObject?,
	rays: GuiObject?,
	hero: GuiObject?,
	heroHome: UDim2?,
	perks: { GuiObject },
	timer: TextLabel?,
	timerColor: Color3,
	price: TextLabel?,
	oldPrice: TextLabel?,
}

local janitor = Janitor.new()
local openJanitor = Janitor.new()
local ui: Ui? = nil
local offered = false
local flight = 0
local wired = false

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

local function endsAt(): number
	local value = Players.LocalPlayer:GetAttribute(STARTER_ATTRIBUTE)
	return if type(value) == "number" then value else 0
end

-- Still on offer: not bought and the clock still running.
local function offerable(): boolean
	return endsAt() > os.time()
end

local function setPerk(row: Instance?, image: string, label: string)
	if not row then
		return
	end
	local icon = row:FindFirstChild("icon")
	if icon and icon:IsA("ImageLabel") and image ~= "" then
		IconArt.Apply(icon, image)
	end
	local line = row:FindFirstChild("perk_text")
	if line and line:IsA("TextLabel") then
		line.Text = label
	end
end

local function paint()
	local view = ui
	local starter = PremiumShopConfig.Products.StarterPack
	if not view or not starter then
		return
	end
	local grant = starter.Grant
	local list = find(view.root, "perks")
	if list then
		setPerk(list:FindFirstChild("perk_1"), "", `{Format.Comma(grant.Medals or 0)} MEDALS`)
		local tickets = grant.Items and grant.Items.SkinTicket or 0
		-- Where paid random items are restricted the ticket is paid as one named skin, shown here before the buy.
		local fixed = FixedPrize.Read(Players.LocalPlayer, "SkinTicket")
		if fixed then
			setPerk(list:FindFirstChild("perk_2"), fixed.image, fixed.label)
		else
			setPerk(list:FindFirstChild("perk_2"), "", if tickets > 1 then `{tickets} SKIN TICKETS` else "A SKIN TICKET")
		end
		-- A random ticket bought with Robux shows its odds before the buy; a fixed prize has none.
		local odds = find(list, "odds_button")
		if odds and odds:IsA("GuiObject") then
			odds.Visible = fixed == nil
		end
		local weaponId = grant.Weapon
		local weapon = weaponId and WeaponConfig.Weapons[weaponId]
		if weaponId and weapon then
			setPerk(list:FindFirstChild("perk_3"), ImagesConfig.Weapon(weaponId), string.upper(weapon.name))
		end
	end
	local heroWeapon = find(view.root, "hero_weapon")
	if heroWeapon and heroWeapon:IsA("ImageLabel") and grant.Weapon then
		IconArt.Apply(heroWeapon, ImagesConfig.Weapon(grant.Weapon))
	end
	if view.price then
		view.price.Text = ShopText.RobuxAmount(STARTER_KEY, starter.Robux or 0)
	end
	local was = starter.OldRobux or 0
	if view.oldPrice then
		view.oldPrice.Text = Format.Comma(was)
		-- The "was" tag only shows a price the pack was really sold at.
		local tag = view.oldPrice.Parent
		if tag and tag:IsA("GuiObject") and tag.Name == "old_tag" then
			tag.Visible = was > (starter.Robux or 0)
		end
	end
end

local function tick(dt: number)
	local view = ui
	if not view then
		return
	end
	if not offerable() then
		LobbyPanels.Close(PANEL_NAME)
		return
	end
	local left = endsAt() - os.time()
	if view.timer then
		view.timer.Text = Format.Clock(left)
		local hurry = left <= HURRY_SECONDS and math.sin(os.clock() * 8) > 0
		view.timer.TextColor3 = if hurry then HURRY_COLOR else view.timerColor
	end
	if view.rays then
		view.rays.Rotation = (view.rays.Rotation + dt * RAYS_DEGREES_PER_SECOND) % 360
	end
	local hero, home = view.hero, view.heroHome
	if hero and home then
		hero.Position = home + UDim2.fromScale(0, math.sin(os.clock() * HERO_BOB_SPEED) * HERO_BOB)
	end
end

local function hudCard(): GuiObject?
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local node: Instance? = playerGui and playerGui:FindFirstChild(HUD_GUI)
	for _, name in HUD_CARD_PATH do
		node = node and node:FindFirstChild(name)
	end
	return if node and node:IsA("GuiObject") then node else nil
end

local function scaleOf(frame: GuiObject): UIScale
	local scale = frame:FindFirstChildOfClass("UIScale")
	if scale then
		return scale
	end
	local made = Instance.new("UIScale")
	made.Parent = frame
	return made
end

local function hide()
	if ui then
		ui.root.Visible = false
	end
end

-- Shrinks the panel into the HUD's offer card (wherever it is on screen right now), then pops that card.
local function flyAway(view: Ui)
	flight += 1
	local mine = flight
	local target = hudCard()
	local parent = view.root.Parent
	if not target or not parent or not parent:IsA("GuiBase2d") or not view.card or not view.root.Visible then
		hide()
		return
	end
	local scale = scaleOf(view.root)
	local goal = target.AbsolutePosition + target.AbsoluteSize / 2 - parent.AbsolutePosition
	local shrink = scale.Scale * target.AbsoluteSize.X / math.max(1, view.card.AbsoluteSize.X)
	local info = TweenInfo.new(FLY_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(view.root, info, { Position = UDim2.fromOffset(goal.X, goal.Y) }):Play()
	TweenService:Create(scale, info, { Scale = shrink }):Play()
	task.delay(FLY_SECONDS, function()
		if flight ~= mine then
			return
		end
		hide()
		local card = hudCard()
		if card and card.Visible then
			UiMotion.Pop(card, LANDED_POP)
		end
	end)
end

local function open()
	local view = ui
	if not view then
		return
	end
	flight += 1
	if not wired then
		wired = true
		-- Without this a click on empty panel art falls through to the shade behind it and closes the panel.
		view.root.Active = true
		UiMotion.Buttons(view.root)
	end
	UiMotion.Open(view.root)
	paint()
	UiMotion.Stagger(view.perks)
	openJanitor:Add(RunService.RenderStepped:Connect(tick), "Disconnect")
	openJanitor:Add(FixedPrize.Changed(Players.LocalPlayer, "SkinTicket"):Connect(paint), "Disconnect")
end

local function close()
	openJanitor:Cleanup()
	if ui then
		flyAway(ui)
	end
end

-- Opens the panel while the pack is on offer (the HUD and shop cards call this).
function StarterPackPanelController:Show(): boolean
	if not ui or not offerable() then
		return false
	end
	LobbyPanels.Open(PANEL_NAME)
	return true
end

-- For the lobby guide: opens the panel once a session, and only while the pack can really be bought.
function StarterPackPanelController:OfferOnce(): boolean
	if offered or not self:Show() then
		return false
	end
	offered = true
	return true
end

local function bind(): boolean
	local screen = ClientReady.WaitForGui(GUI_NAME)
	local root = screen and screen:FindFirstChild(ROOT_NAME)
	if not root or not root:IsA("GuiObject") then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing; the Starter Pack panel is not bound", GUI_NAME, ROOT_NAME)
		return false
	end
	root.Visible = false
	local perks: { GuiObject } = {}
	local list = find(root, "perks")
	local rows: { Instance } = if list then list:GetChildren() else {}
	for _, row in rows do
		if row:IsA("GuiObject") then
			table.insert(perks, row)
		end
	end
	table.sort(perks, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	local hero = gui(root, "hero")
	local timer = text(root, "timer_text")
	ui = {
		root = root,
		card = gui(root, "card"),
		rays = gui(root, "rays"),
		hero = hero,
		heroHome = if hero then hero.Position else nil,
		perks = perks,
		timer = timer,
		timerColor = if timer then timer.TextColor3 else Color3.new(1, 1, 1),
		price = text(root, "price_text"),
		oldPrice = text(root, "old_price"),
	}
	local buy = find(root, "buy_button")
	if buy and buy:IsA("GuiButton") then
		UiMotion.Button(buy)
		janitor:Add(buy.Activated:Connect(function()
			PromptProduct:Fire({ key = STARTER_KEY })
		end), "Disconnect")
	end
	local odds = find(root, "odds_button")
	if odds and odds:IsA("GuiButton") then
		UiMotion.Button(odds)
		janitor:Add(odds.Activated:Connect(function()
			local panel = Loader.OddsPanelController
			if panel then
				panel:ShowItem("SkinTicket")
			end
		end), "Disconnect")
	end
	local closeButton = find(root, "close")
	if closeButton and closeButton:IsA("GuiButton") then
		UiMotion.Button(closeButton)
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	return true
end

function StarterPackPanelController:Init() end

function StarterPackPanelController:Start()
	if not bind() then
		return
	end
	janitor:Add(openJanitor, "Destroy")
	-- No `root`: the panel plays its own open and its fly-into-the-HUD close instead of LobbyPanels' pop.
	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
	})
end

return StarterPackPanelController
