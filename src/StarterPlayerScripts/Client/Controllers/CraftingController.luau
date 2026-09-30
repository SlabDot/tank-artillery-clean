--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local CraftingConfig = require(ReplicatedStorage.Shared.Config.CraftingConfig)
local HudKit = require(ReplicatedStorage.Shared.Util.HudKit)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local PullRetry = require(ReplicatedStorage.Shared.Util.PullRetry)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)
local UIKit = require(ReplicatedStorage.Shared.Util.UIKit)
local UIAnim = require(script.Parent:WaitForChild("UIAnim"))

local CraftSnapshot = Packet("CraftSnapshot")
local RequestCrafting = Packet("RequestCrafting")
local CraftItem = Packet("CraftItem")
local CraftResult = Packet("CraftResult")
local RecipeDiscovered = Packet("RecipeDiscovered")

local CARD_NAME = "Next"
local ROW_NAME = "Material"
local PANEL_NAME = "Crafting"
local TOGGLE_KEY = Enum.KeyCode.C
local SELECTED_SCALE = 1.06
local MISSING_ICON_ALPHA = 0.55

-- The server answers a refused craft with a code, not a sentence.
local REASONS: { [string]: string } = {
	NotInRound = "Not in a round",
	AlreadyCrafting = "Already crafting",
	UnknownRecipe = "Unknown recipe",
	NotDiscovered = "Not discovered",
	NoItemSpace = "Pack full",
	MissingItems = "Missing items",
	MissingMaterials = "Missing materials",
}

type Recipe = {
	id: string,
	name: string,
	icon: string,
	description: string,
	level: number,
	required: { [string]: number },
	craftSeconds: number,
	craftable: boolean,
	missing: { [string]: number },
}

local CraftingController = {}

local log = Log.new("CraftingController")
local list: ScrollingFrame? = nil
local cardTemplate: Frame? = nil
local rowTemplate: Frame? = nil
local sidePanel: Frame? = nil
local craftButton: Frame? = nil
local craftLabel: TextLabel? = nil
local craftFill: Frame? = nil
local cards: { [string]: Frame } = {}
local recipes: { Recipe } = {}
local selectedId: string? = nil
local active: { recipeId: string, timer: TimerKit.Timer }? = nil
local answered = false

-- "have/need" while something is short, the plain count once it is covered: a row that always
-- reads "2/2" makes the player do the comparison the panel is there to do for them.
local function requirementRows(recipe: Recipe): { HudKit.Row }
	local rows: { HudKit.Row } = {}
	for _, materialId in HudKit.SortedKeys(recipe.required) do
		local material = CraftingConfig.GetMaterial(materialId)
		local need = recipe.required[materialId]
		local short = recipe.missing and recipe.missing[materialId] or 0
		table.insert(rows, {
			icon = if material then material.Icon else "",
			text = if short > 0 then `{need - short}/{need}` else tostring(need),
		})
	end
	return rows
end

local function findRecipe(recipeId: string): Recipe?
	for _, recipe in recipes do
		if recipe.id == recipeId then
			return recipe
		end
	end
	return nil
end

local function paintSelection()
	for id, card in cards do
		UIAnim.Hold(card, id == selectedId, SELECTED_SCALE)
	end
end

local function setCraftLabel(text: string)
	UIKit.SetText(craftLabel, text)
end

local function renderSidePanel()
	local side = sidePanel
	if not side then
		return
	end

	local recipe = if selectedId then findRecipe(selectedId) else nil
	-- SidePanel holds two TextLabels both named "TextLabel": title first, description second.
	HudKit.LabelAt(side, 1, if recipe then recipe.name else "")
	HudKit.LabelAt(side, 2, if recipe then recipe.description else "")
	HudKit.SetIcon(side, "Icon", if recipe then recipe.icon else "")
	HudKit.FillRows(
		side:FindFirstChild("Materials"),
		rowTemplate,
		ROW_NAME,
		if recipe then requirementRows(recipe) else {}
	)

	if not active then
		HudKit.SetFill(craftFill, 0)
		setCraftLabel(if recipe and not recipe.craftable then "Missing" else "Craft")
	end
end

local function renderCards()
	local scroller, template = list, cardTemplate
	if not scroller or not template then
		return
	end
	HudKit.ClearNamed(scroller, CARD_NAME)
	table.clear(cards)

	for order, recipe in recipes do
		local card = template:Clone()
		card.Name = CARD_NAME
		card.LayoutOrder = order
		HudKit.SetIcon(card, "Icon", recipe.icon)
		HudKit.SetLabel(card, "TextLabel", recipe.name)
		HudKit.FillRows(card:FindFirstChild("Materials"), rowTemplate, ROW_NAME, requirementRows(recipe))

		-- A card you cannot afford still reads its recipe; it just stops competing for the eye.
		local icon = card:FindFirstChild("Icon")
		if icon and icon:IsA("ImageLabel") then
			icon.ImageTransparency = if recipe.craftable then 0 else MISSING_ICON_ALPHA
		end

		local id = recipe.id
		HudKit.Button(card, function()
			selectedId = id
			paintSelection()
			renderSidePanel()
		end)

		cards[id] = card
		card.Parent = scroller
	end

	paintSelection()
end

-- HUDController owns panel visibility; see InventoryController for the same delegation.
function CraftingController:IsOpen(): boolean
	return Loader.HUDController:IsPanelOpen(PANEL_NAME)
end

function CraftingController:SetOpen(open: boolean)
	if not open then
		Loader.HUDController:ClosePanel(PANEL_NAME)
		return
	end
	if Loader.HUDController:OpenPanel(PANEL_NAME) then
		RequestCrafting:Fire({})
	end
end

function CraftingController:Toggle()
	self:SetOpen(not self:IsOpen())
end

function CraftingController:Select(recipeId: string)
	selectedId = recipeId
	paintSelection()
	renderSidePanel()
end

function CraftingController:Craft()
	if not active and selectedId then
		CraftItem:Fire({ recipeId = selectedId })
	end
end

function CraftingController:Init() end

function CraftingController:Start()
	local crafting = HudKit.Panel("Crafting")
	if not crafting then
		log:Warn("Main.Crafting not found; controller idle")
		return
	end

	local scroller = crafting:FindFirstChild("ScrollingFrame")
	if not scroller or not scroller:IsA("ScrollingFrame") then
		log:Warn("Main.Crafting.ScrollingFrame not found; controller idle")
		return
	end
	list = scroller

	local side = crafting:FindFirstChild("SidePanel")
	if side and side:IsA("Frame") then
		sidePanel = side
		rowTemplate = HudKit.TakeTemplate(side:FindFirstChild("Materials"), ROW_NAME)

		local craft = side:FindFirstChild("Craft")
		if craft and craft:IsA("Frame") then
			craftButton = craft
			craftLabel = craft:FindFirstChildWhichIsA("TextLabel")
			local bar = craft:FindFirstChild("Bar") or craft
			local fill = bar:FindFirstChild("Filler")
			craftFill = if fill and fill:IsA("Frame") then fill else nil
			HudKit.Button(craft, function()
				self:Craft()
			end)
		end
	end
	if not rowTemplate then
		log:Warn("no '%s' row template under SidePanel.Materials; requirements will not render", ROW_NAME)
	end

	cardTemplate = HudKit.TakeTemplate(scroller, CARD_NAME)
	if not cardTemplate then
		log:Warn("no '%s' card template in Main.Crafting.ScrollingFrame; controller idle", CARD_NAME)
		return
	end

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.KeyCode ~= TOGGLE_KEY then
			return
		end
		self:Toggle()
	end)

	CraftSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.recipes) ~= "table" then
			return
		end
		answered = true
		recipes = data.recipes
		active = if type(data.active) == "table"
			then {
				recipeId = data.active.recipeId,
				timer = { startedAt = data.active.startedAt, duration = data.active.duration },
			}
			else nil

		renderCards()
		if not selectedId and recipes[1] then
			selectedId = recipes[1].id
			paintSelection()
		end
		renderSidePanel()
	end)

	-- A refusal is the only feedback a press gets, so it says why and the button flinches.
	CraftResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.ok == true then
			return
		end
		local reason = tostring(data.reason or "Failed")
		setCraftLabel(REASONS[reason] or reason)
		UIAnim.Pulse(craftButton, 1.08)
	end)

	-- Crafting one recipe can reveal others; the snapshot is where they live.
	RecipeDiscovered.OnClientEvent:Connect(function()
		RequestCrafting:Fire({})
	end)

	RunService.Heartbeat:Connect(function()
		local running = active
		if not running then
			return
		end
		if TimerKit.IsDone(running.timer) then
			active = nil
			renderSidePanel()
			return
		end
		HudKit.SetFill(craftFill, TimerKit.Progress(running.timer))
		setCraftLabel(string.format("%.1fs", TimerKit.Remaining(running.timer)))
	end)

	PullRetry.Run(RequestCrafting, function()
		return answered
	end, "CraftingController")
end

return CraftingController
