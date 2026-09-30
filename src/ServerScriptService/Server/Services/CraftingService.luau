--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local PacketGuard = require(ServerScriptService.Modules.PacketGuard)
local CraftingConfig = require(ReplicatedStorage.Shared.Config.CraftingConfig)
local Enums = require(ReplicatedStorage.Shared.Config.Enums)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local JoeConfig = require(ReplicatedStorage.Shared.Config.JoeConfig)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local PlayerProfile = require(ServerScriptService.Modules.PlayerProfile)
local TimerKit = require(ReplicatedStorage.Shared.Util.TimerKit)

local CraftSnapshot = Packet("CraftSnapshot")
local RequestCrafting = Packet("RequestCrafting")
local CraftItem = Packet("CraftItem")
local CraftResult = Packet("CraftResult")
local RecipeDiscovered = Packet("RecipeDiscovered")

type CarriedItem = { itemId: string, charges: number }

type ActiveCraft = {
	recipeId: string,
	recipe: CraftingConfig.Recipe,
	timer: TimerKit.Timer,
	position: Vector3,
	spentItems: { CarriedItem },
}

local CraftingService = {}

local log = Log.new("CraftingService")
local crafting: { [Player]: ActiveCraft } = {}

local function reject(player: Player, recipeId: string, reason: string)
	CraftResult:FireClient(player, { recipeId = recipeId, ok = false, reason = reason })
end

-- A recipe with no RevealedBy is known from the start; the rest stay hidden until the player
-- has crafted one of the recipes that reveals them. Discovery is per account, not per round.
local function isDiscovered(player: Player, recipe: CraftingConfig.Recipe): boolean
	local revealedBy = recipe.RevealedBy
	if not revealedBy or #revealedBy == 0 then
		return true
	end
	if not PlayerProfile.IsLoaded(player) then
		return false
	end

	local DataManager = Loader.DataManager
	for _, requiredId in revealedBy do
		if DataManager:GetValue(player, `DiscoveredRecipes.{requiredId}`) == true then
			return true
		end
	end
	return false
end

local function markDiscovered(player: Player, recipeId: string)
	if not PlayerProfile.IsLoaded(player) then
		return
	end

	local DataManager = Loader.DataManager
	if DataManager:GetValue(player, `DiscoveredRecipes.{recipeId}`) == true then
		return
	end
	DataManager:SetValue(player, `DiscoveredRecipes.{recipeId}`, true)

	-- Crafting X is what reveals everything gated behind X, so tell the client about each one
	-- it can now see rather than making it re-derive the graph.
	for id, recipe in CraftingConfig.Recipes do
		if recipe.RevealedBy and table.find(recipe.RevealedBy, recipeId) then
			RecipeDiscovered:FireClient(player, { recipeId = id })
		end
	end
end

local function snapshotFor(player: Player): { [string]: any }
	local InventoryService = Loader.InventoryService
	local active = crafting[player]
	local rows = {}

	for _, recipeId in CraftingConfig.CraftableIds() do
		local recipe = CraftingConfig.Recipes[recipeId]
		if not isDiscovered(player, recipe) then
			continue
		end
		table.insert(rows, {
			id = recipeId,
			name = recipe.Name,
			icon = recipe.Icon,
			description = recipe.Description,
			level = recipe.Level,
			required = recipe.Required,
			requiredItems = recipe.RequiredItems,
			craftSeconds = recipe.CraftSeconds,
			charges = recipe.Charges,
			use = recipe.Use,
			craftable = InventoryService:HasMaterials(player, recipe.Required)
				and InventoryService:HasItems(player, recipe.RequiredItems or {})
				and InventoryService:HasItemSpace(player),
			missing = InventoryService:MissingFor(player, recipe.Required),
			missingItems = InventoryService:MissingItemsFor(player, recipe.RequiredItems or {}),
		})
	end

	return {
		recipes = rows,
		active = if active
			then { recipeId = active.recipeId, startedAt = active.timer.startedAt, duration = active.timer.duration }
			else nil,
	}
end

local function push(player: Player)
	if player.Parent then
		CraftSnapshot:FireClient(player, snapshotFor(player))
	end
end

local function raiseCraftNoise(player: Player, position: Vector3)
	local profile = JoeConfig.Hearing[Enums.NoiseKind.Craft]
	if profile then
		GameEvents.NoiseEmitted:Fire(player, Enums.NoiseKind.Craft :: any, position, profile.loudness)
	end
end

-- Materials are consumed when the craft starts, so a cancel has to hand them back. Every exit
-- from a craft that is not completion goes through here.
function CraftingService:Cancel(player: Player, reason: string)
	local active = crafting[player]
	if not active then
		return
	end

	crafting[player] = nil
	Loader.InventoryService:RefundMaterials(player, active.recipe.Required)
	Loader.InventoryService:RestoreItems(player, active.spentItems)
	if player.Parent then
		reject(player, active.recipeId, reason)
		push(player)
	end
end

function CraftingService:IsCrafting(player: Player): boolean
	return crafting[player] ~= nil
end

function CraftingService:_complete(player: Player)
	local active = crafting[player]
	if not active then
		return
	end
	crafting[player] = nil

	local InventoryService = Loader.InventoryService
	if not InventoryService:AddItem(player, active.recipeId, active.recipe.Charges) then
		-- The player filled their item slots while the craft was running; the cost goes back
		-- rather than vanishing with the item.
		InventoryService:RefundMaterials(player, active.recipe.Required)
		InventoryService:RestoreItems(player, active.spentItems)
		reject(player, active.recipeId, "NoItemSpace")
		push(player)
		return
	end

	markDiscovered(player, active.recipeId)
	CraftResult:FireClient(player, { recipeId = active.recipeId, ok = true })
	push(player)

	raiseCraftNoise(player, active.position)
	GameEvents.ObjectCrafted:Fire(player, active.recipeId)
	log:Debug("%s crafted %s", player.Name, active.recipeId)
end

function CraftingService:Begin(player: Player, recipeId: string): boolean
	local RoundService = Loader.RoundService
	if not RoundService or not RoundService:IsInRound(player) then
		reject(player, recipeId, "NotInRound")
		return false
	end
	if crafting[player] then
		reject(player, recipeId, "AlreadyCrafting")
		return false
	end

	local recipe = CraftingConfig.GetRecipe(recipeId)
	if not recipe then
		reject(player, recipeId, "UnknownRecipe")
		return false
	end
	if not isDiscovered(player, recipe) then
		reject(player, recipeId, "NotDiscovered")
		return false
	end

	local requiredItems = recipe.RequiredItems or {}
	local itemsSpent = 0
	for _, amount in requiredItems do
		itemsSpent += amount
	end

	local InventoryService = Loader.InventoryService
	-- A recipe that eats carried items frees its own slots, so the space check runs against
	-- what the pack will hold once the cost is paid.
	if InventoryService:ItemCount(player) - itemsSpent >= CraftingConfig.Carry.ItemCapacity then
		reject(player, recipeId, "NoItemSpace")
		return false
	end
	if not InventoryService:HasItems(player, requiredItems) then
		reject(player, recipeId, "MissingItems")
		return false
	end
	if not InventoryService:SpendMaterials(player, recipe.Required) then
		reject(player, recipeId, "MissingMaterials")
		return false
	end
	local spentItems = InventoryService:SpendItems(player, requiredItems)
	if not spentItems then
		InventoryService:RefundMaterials(player, recipe.Required)
		reject(player, recipeId, "MissingItems")
		return false
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local position = if root and root:IsA("BasePart") then root.Position else Vector3.zero

	crafting[player] = {
		recipeId = recipeId,
		recipe = recipe,
		timer = TimerKit.Start(recipe.CraftSeconds / math.max(Loader.ClassService:Perk(player, "CraftSpeedMul"), 0.1)),
		position = position,
		spentItems = spentItems,
	}
	push(player)
	raiseCraftNoise(player, position)
	return true
end

function CraftingService:_tick()
	for player, active in crafting do
		if not player.Parent then
			crafting[player] = nil
			continue
		end
		if TimerKit.IsDone(active.timer) then
			self:_complete(player)
		end
	end
end

function CraftingService:Init() end

function CraftingService:Start()
	for _, problem in CraftingConfig.Validate() do
		log:Warn("CraftingConfig: %s", problem)
	end

	PacketGuard.connect(RequestCrafting, "RequestCrafting", 1, function(player)
		push(player)
	end)

	CraftItem.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.recipeId) ~= "string" then
			return
		end
		self:Begin(player, data.recipeId)
	end)

	GameEvents.PlayerCaught:Connect(function(player)
		self:Cancel(player, "Caught")
	end)

	GameEvents.PlayerGrabbed:Connect(function(player)
		self:Cancel(player, "Caught")
	end)

	GameEvents.PlayerDowned:Connect(function(player)
		self:Cancel(player, "Downed")
	end)

	GameEvents.RoundEnded:Connect(function()
		for player in crafting do
			self:Cancel(player, "RoundEnded")
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		crafting[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(0.25)
			local ok, err = pcall(function()
				self:_tick()
			end)
			if not ok then
				log:Error("tick failed: %s", tostring(err))
			end
		end
	end)
end

return CraftingService
