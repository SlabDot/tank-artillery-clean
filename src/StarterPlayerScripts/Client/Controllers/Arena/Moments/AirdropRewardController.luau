--!strict
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local Badge = require("../../Core/Ui/Badge")
local UiMotion = require("../../Core/Ui/UiMotion")
local WeaponView = require("../../Shop/Weapons/WeaponView")
local ArenaContext = require("../View/ArenaContext")

local AirdropCollected = Packet("AirdropCollected")
local RoundState = Packet("RoundState")

local GUI_NAME = "MatchAirdropReward"
local ROOT_NAME = "Reward"
local HUD_NAME = "MatchHud"
local INVENTORY_BUTTON = "inventory_button"
local BADGE_TEXT = "NEW"
local POP_SECONDS = 0.45
-- Short and see-through, since a crate driven into on your own turn plays this while your clock runs.
local HOLD_SECONDS = 1
local FLY_SECONDS = 0.55
local FADE_SECONDS = 0.25
local SHADE_TRANSPARENCY = 0.7
local RAYS_SPEED = 45
-- The card as the weapon pick shows it: its 3D model's framing and the rarity tint's light top and dark bottom.
local VIEW_DISTANCE = 2.4
local VIEW_YAW = math.rad(-20)
local TINT_TOP = 0.15
local TINT_BOTTOM = 0.55
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

type Card = {
	root: GuiObject,
	home: UDim2,
	scale: UIScale,
	title: TextLabel?,
	rarity: TextLabel?,
	tint: UIGradient?,
	render: ImageLabel?,
	view: ViewportFrame?,
	icon: GuiObject?,
	rays: GuiObject?,
	numbers: { TextLabel? },
}

-- A weapon from an airdrop crate shows what it is: its card pops up in the middle of the screen, holds, then flies
-- into the INVENTORY button, which pops and wears a NEW badge until it is opened, so players see where it went.
local AirdropRewardController = {}

local log = Log.new("AirdropRewardController")

local ui = {
	root = nil :: GuiObject?,
	shade = nil :: GuiObject?,
	words = {} :: { GuiObject },
	card = nil :: Card?,
	button = nil :: GuiObject?,
	badge = nil :: GuiObject?,
}
local queue: { { weaponId: string, amount: number } } = {}
local playing = false
-- Bumped on leaving the match, so a reveal still flying never badges the button afterwards.
local session = 0
local spin: RBXScriptConnection? = nil
local raysSpin: RBXScriptConnection? = nil

local function tween(
	target: Instance,
	seconds: number,
	goal: { [string]: any },
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?
)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	TweenService:Create(target, info, goal):Play()
end

local function scaleOf(target: GuiObject): UIScale
	local existing = target:FindFirstChildOfClass("UIScale")
	if existing then
		return existing
	end
	local made = Instance.new("UIScale")
	made.Parent = target
	return made
end

local function textAt(parent: Instance, name: string): TextLabel?
	local found = parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

local function guiAt(parent: Instance?, name: string): GuiObject?
	local found = parent and parent:FindFirstChild(name, true)
	return if found and found:IsA("GuiObject") then found else nil
end

local function setText(label: TextLabel?, text: string)
	if not label then
		return
	end
	label.Text = text
	local shadow = label.Parent and label.Parent:FindFirstChild(`{label.Name}_shadow`)
	if shadow and shadow:IsA("TextLabel") then
		shadow.Text = text
	end
end

local function rarityOf(weapon: WeaponConfig.Weapon): WeaponConfig.RarityInfo
	for _, info in WeaponConfig.Rarities do
		if info.id == weapon.rarity then
			return info
		end
	end
	return WeaponConfig.Rarities[1]
end

local function bindCard(item: GuiObject): Card
	local render = item:FindFirstChild("weapon_icon", true)
	local view = item:FindFirstChild("weapon_view", true)
	local tint = item:FindFirstChild("rarity_tint")
	return {
		root = item,
		home = item.Position,
		scale = scaleOf(item),
		title = textAt(item, "name_text"),
		rarity = textAt(item, "rarity_text"),
		tint = if tint and tint:IsA("UIGradient") then tint else nil,
		render = if render and render:IsA("ImageLabel") then render else nil,
		view = if view and view:IsA("ViewportFrame") then view else nil,
		icon = guiAt(item, "crate_icon"),
		rays = guiAt(item, "rays"),
		numbers = { textAt(item, "damage_value"), textAt(item, "radius_value"), textAt(item, "ammo_value") },
	}
end

-- The weapon's name, rarity, numbers (its shots are the ones the crate gave) and picture: its render, or failing
-- that its spinning model.
local function paint(card: Card, weapon: WeaponConfig.Weapon, shots: number)
	local rarity = rarityOf(weapon)
	setText(card.title, string.upper(weapon.name))
	if card.rarity then
		card.rarity.Text = string.upper(rarity.name)
		TextStyle.Apply(card.rarity, weapon.rarity)
	end
	if card.tint then
		card.tint.Color = ColorSequence.new(rarity.color:Lerp(WHITE, TINT_TOP), rarity.color:Lerp(BLACK, TINT_BOTTOM))
	end
	local levels = Loader.WeaponLevelsController
	local level = if levels then levels:GetLevel(weapon.id) else 1
	local stats = WeaponView.Stats(weapon, level)
	for index, label in card.numbers do
		local stat = stats[index]
		setText(label, if index == 3 then tostring(shots) elseif stat then stat.value else "")
	end
	if card.icon then
		card.icon.Visible = false
	end
	local image = ImagesConfig.Weapon(weapon.id)
	if card.render then
		card.render.Visible = image ~= ""
		if image ~= "" then
			IconArt.Apply(card.render, image)
		end
	end
	if card.view then
		local model = if image == "" then WeaponView.Fill(card.view, weapon.id, VIEW_DISTANCE, VIEW_YAW, level) else nil
		card.view.Visible = model ~= nil
		if model then
			if spin then
				spin:Disconnect()
			end
			spin = WeaponView.Spin(model)
		end
	end
end

local function spinRays(card: Card)
	if raysSpin then
		raysSpin:Disconnect()
		raysSpin = nil
	end
	local rays = card.rays
	if not rays then
		return
	end
	local connection: RBXScriptConnection? = nil
	connection = RunService.RenderStepped:Connect(function(dt: number)
		if not playing then
			(connection :: RBXScriptConnection):Disconnect()
			return
		end
		rays.Rotation = (rays.Rotation + RAYS_SPEED * dt) % 360
	end)
	raysSpin = connection
end

-- Where the INVENTORY button's middle is, in the reward layer's own offsets.
local function buttonSpot(root: GuiObject, button: GuiObject): UDim2
	local centre = button.AbsolutePosition + button.AbsoluteSize / 2 - root.AbsolutePosition
	return UDim2.fromOffset(centre.X, centre.Y)
end

local function landed()
	local button, badge = ui.button, ui.badge
	if button then
		UiMotion.Pop(button, 1.25)
	end
	if badge then
		Badge.Set(badge, 1, BADGE_TEXT)
	end
	Sfx.Play("UI_Pop")
end

local function play(weaponId: string, shots: number)
	local root, card, shade = ui.root, ui.card, ui.shade
	local weapon = WeaponConfig.Weapons[weaponId]
	if not root or not card or not weapon then
		return
	end
	playing = true
	local started = session
	paint(card, weapon, shots)
	card.root.Position = card.home
	card.scale.Scale = 0
	root.Visible = true
	if shade then
		shade.BackgroundTransparency = 1
		tween(shade, FADE_SECONDS, { BackgroundTransparency = SHADE_TRANSPARENCY })
	end
	for _, word in ui.words do
		local scale = scaleOf(word)
		scale.Scale = 0
		tween(scale, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	tween(card.scale, POP_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	spinRays(card)
	Sfx.Play("Reveal_Chime")

	task.delay(POP_SECONDS + HOLD_SECONDS, function()
		local button = ui.button
		local cardSize = card.root.AbsoluteSize.Y
		local small = if button and cardSize > 0 then button.AbsoluteSize.Y / cardSize else 0.2
		if button then
			tween(card.root, FLY_SECONDS, { Position = buttonSpot(root, button) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end
		tween(card.scale, FLY_SECONDS, { Scale = small }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		if shade then
			tween(shade, FLY_SECONDS, { BackgroundTransparency = 1 })
		end
		for _, word in ui.words do
			tween(scaleOf(word), FADE_SECONDS, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		end
		task.delay(FLY_SECONDS, function()
			root.Visible = false
			card.root.Position = card.home
			playing = false
			if spin then
				spin:Disconnect()
				spin = nil
			end
			if session ~= started then
				return
			end
			landed()
			local nextUp = table.remove(queue, 1)
			if nextUp then
				play(nextUp.weaponId, nextUp.amount)
			end
		end)
	end)
end

local function onCollected(data: any)
	if type(data) ~= "table" or type(data.weaponId) ~= "string" or data.userId ~= ArenaContext.MyId() then
		return
	end
	local shots = if type(data.amount) == "number" then data.amount else 1
	if playing then
		table.insert(queue, { weaponId = data.weaponId, amount = shots })
	else
		play(data.weaponId, shots)
	end
end

local function bind()
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local root = guiAt(gui, ROOT_NAME)
	local card = guiAt(root, "card")
	if not root or not card then
		log:WarnOnce(
			`{GUI_NAME}/{ROOT_NAME}/card`,
			"%s/%s/card is missing; airdrop weapons are not revealed",
			GUI_NAME,
			ROOT_NAME
		)
		return
	end
	root.Visible = false
	ui.root, ui.shade, ui.card = root, guiAt(root, "shade"), bindCard(card)
	for _, name in { "title_text", "title_text_shadow", "hint_text", "hint_text_shadow" } do
		local word = root:FindFirstChild(name)
		if word and word:IsA("GuiObject") then
			table.insert(ui.words, word)
		end
	end
	local hud = ClientReady.WaitForGui(HUD_NAME)
	local button = hud:FindFirstChild(INVENTORY_BUTTON, true)
	if button and button:IsA("GuiObject") then
		ui.button = button
		ui.badge = guiAt(button, "badge")
		-- Opening the inventory clears the NEW badge.
		if button:IsA("GuiButton") then
			button.Activated:Connect(function()
				Badge.Set(ui.badge, 0)
			end)
		end
	end
end

function AirdropRewardController:Init() end

function AirdropRewardController:Start()
	AirdropCollected.OnClientEvent:Connect(onCollected)
	-- A crate weapon lasts the match, and so does its badge.
	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.phase == "Lobby" then
			session += 1
			table.clear(queue)
			Badge.Set(ui.badge, 0)
			if ui.root then
				ui.root.Visible = false
			end
		end
	end)
	bind()
end

return AirdropRewardController
