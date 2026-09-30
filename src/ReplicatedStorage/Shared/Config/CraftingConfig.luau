--!strict
--[[
	The crafting registry. Materials and recipes are one ModuleScript each, under
	`Shared/Config/Crafting/Materials` and `Shared/Config/Crafting/Recipes`, collected here by
	file name. The file name is the id.

	ADDING AN ITEM IS ONE FILE. Drop `Recipes/Book.luau` in and it is in the game:

		--!strict
		local ReplicatedStorage = game:GetService("ReplicatedStorage")

		local Enums = require(ReplicatedStorage.Shared.Config.Enums)

		return {
			Name = "Book",
			Icon = "rbxassetid://0",
			Description = "Something to read.",
			Required = { Wood = 3, Metal = 2 },
			Level = 3,
			CraftSeconds = 6,
			Use = Enums.ItemUse.Reveal,
			Target = Enums.ItemTarget.Self,
			Charges = 1,
			Cooldown = 0,
		}

	Nothing else changes: no list to append to, no id to keep in sync. A material file is the
	same idea with the Material fields below.

	`Level` is the recipe tier from docs/BALANCE.md §Crafting (1 is craftable in the first
	ninety seconds, 4 is objective-critical). It is not a player level.

	Both folders carry the `noload` attribute so ModuleLoader leaves them to this file — they
	are plain data, and caching them by name would let an item shadow a real module.

	`Validate()` returns every problem in the whole set; CraftingService logs them at boot.
--]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enums = require(ReplicatedStorage.Shared.Config.Enums)

export type Material = {
	Name: string,
	Icon: string,
	Description: string,
	Rarity: Enums.Rarity,
	Kind: Enums.MaterialKind,
	StackSize: number,
	Model: string,
	Noise: Enums.NoiseKind,
}

export type Recipe = {
	Name: string,
	Icon: string,
	Description: string,
	Required: { [string]: number },
	Level: number,
	CraftSeconds: number,
	Use: Enums.ItemUse,
	Target: Enums.ItemTarget,
	Charges: number,
	Cooldown: number,
	-- Hidden until the player has crafted one of these. Omit for a recipe known from the start.
	RevealedBy: { string }?,
	-- Carried items this recipe consumes alongside Required materials, by item id.
	RequiredItems: { [string]: number }?,
	-- Hunger restored per charge. Required for Use = Eat and ignored for everything else.
	Nutrition: number?,
	-- True for an item picked up in the house rather than crafted. A found row needs no
	-- Required and never appears in the craft menu.
	Found: boolean?,
}

local CraftingConfig = {}

-- Collected at require time, before anything reads them, so the registry is never half-built.
local loadProblems: { string } = {}

local function collect(folderName: string): { [string]: any }
	local rows: { [string]: any } = {}

	local root = ReplicatedStorage.Shared.Config:FindFirstChild("Crafting")
	local folder = root and root:FindFirstChild(folderName)
	if not folder then
		table.insert(loadProblems, `missing folder Shared.Config.Crafting.{folderName}`)
		return rows
	end

	for _, module in folder:GetChildren() do
		if not module:IsA("ModuleScript") then
			continue
		end
		local ok, result = pcall(require, module)
		if not ok then
			table.insert(loadProblems, `{folderName}.{module.Name} failed to load: {tostring(result)}`)
			continue
		end
		if type(result) ~= "table" then
			table.insert(loadProblems, `{folderName}.{module.Name} must return a table`)
			continue
		end
		rows[module.Name] = result
	end

	return rows
end

-- A player carries this many material units total, and this many crafted items.
CraftingConfig.Carry = {
	MaterialCapacity = 12,
	ItemCapacity = 5,
	-- Dropping half the stack on being downed is what makes a down cost the team something.
	DropFractionOnDown = 0.5,
}

-- Ready-made tools lying around the house, placed on tagged JoeItemSpawn points by ItemSpawnService.
-- The progression tools (Crowbar, FuseCoupler, Cutters) are never found: they have to be crafted.
CraftingConfig.ItemSpawning = {
	-- Items placed per round, each on a different random point.
	Count = 4,
	Weights = {
		Lockpick = 4,
		NoiseMaker = 3,
		SmokeCan = 2,
		Medkit = 2,
		Tracker = 1,
	} :: { [string]: number },
}

-- Spawn nodes are tagged in the map; MaterialService fills them at round start by rarity weight.
-- Counts are per round for a 4-player house.
CraftingConfig.Spawning = {
	TotalNodes = 70,
	RarityWeights = {
		Common = 55,
		Uncommon = 28,
		Rare = 13,
		Secret = 4,
	},
	-- Rare and Secret nodes are forced into rooms the room graph flags as deep, so the good
	-- materials are never in the entry hall.
	DeepRoomOnly = { Enums.Rarity.Rare, Enums.Rarity.Secret },
	-- Materials do not respawn inside a match; scarcity is what makes exploration mandatory.
	RespawnSeconds = 0,
	MaxRefillsPerNode = 0,
	-- Guaranteed minimum of each rarity regardless of the weighted roll, so a round is never
	-- uncraftable.
	Guaranteed = { Common = 24, Uncommon = 14, Rare = 7, Secret = 3 },
}

CraftingConfig.Materials = collect("Materials") :: { [string]: Material }
CraftingConfig.Recipes = collect("Recipes") :: { [string]: Recipe }

function CraftingConfig.GetMaterial(materialId: string): Material?
	return CraftingConfig.Materials[materialId]
end

function CraftingConfig.GetRecipe(recipeId: string): Recipe?
	return CraftingConfig.Recipes[recipeId]
end

function CraftingConfig.MaterialsOfRarity(rarity: Enums.Rarity, kind: Enums.MaterialKind?): { string }
	local ids = {}
	for id, material in CraftingConfig.Materials do
		if material.Rarity == rarity and (kind == nil or material.Kind == kind) then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

-- Recipe ids in a stable display order: by Level, then alphabetically.
function CraftingConfig.RecipeIds(): { string }
	local ids = {}
	for id in CraftingConfig.Recipes do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		local ra, rb = CraftingConfig.Recipes[a], CraftingConfig.Recipes[b]
		if ra.Level ~= rb.Level then
			return ra.Level < rb.Level
		end
		return a < b
	end)
	return ids
end

-- Recipes the craft menu offers: everything that is not simply found in the house.
function CraftingConfig.CraftableIds(): { string }
	local ids = {}
	for _, id in CraftingConfig.RecipeIds() do
		if not CraftingConfig.Recipes[id].Found then
			table.insert(ids, id)
		end
	end
	return ids
end

local MATERIAL_FIELDS = { "Name", "Icon", "Description", "Rarity", "Kind", "StackSize", "Model", "Noise" }
local RECIPE_FIELDS =
	{ "Name", "Icon", "Description", "Required", "Level", "CraftSeconds", "Use", "Target", "Charges", "Cooldown" }

local function missingFields(row: any, fields: { string }, label: string, problems: { string })
	for _, field in fields do
		if row[field] == nil then
			table.insert(problems, `{label} is missing required field {field}`)
		end
	end
end

-- Every problem code can detect: a file that failed to load, a missing field, a bad enum
-- value, a cost naming a material that does not exist, or a reveal that can never happen.
function CraftingConfig.Validate(): { string }
	local problems: { string } = table.clone(loadProblems)

	if not next(CraftingConfig.Materials) then
		table.insert(problems, "no material modules found")
	end
	if not next(CraftingConfig.Recipes) then
		table.insert(problems, "no recipe modules found")
	end

	for id, material in CraftingConfig.Materials do
		missingFields(material, MATERIAL_FIELDS, `material '{id}'`, problems)

		local rarityProblem = Enums.Problem(Enums.Rarity, material.Rarity, `material '{id}' Rarity`)
		if rarityProblem then
			table.insert(problems, rarityProblem)
		end
		local kindProblem = Enums.Problem(Enums.MaterialKind, material.Kind, `material '{id}' Kind`)
		if kindProblem then
			table.insert(problems, kindProblem)
		end
		local noiseProblem = Enums.Problem(Enums.NoiseKind, material.Noise, `material '{id}' Noise`)
		if noiseProblem then
			table.insert(problems, noiseProblem)
		end
		if type(material.StackSize) == "number" and material.StackSize < 1 then
			table.insert(problems, `material '{id}' has StackSize {material.StackSize}`)
		end
	end

	for id, recipe in CraftingConfig.Recipes do
		missingFields(recipe, RECIPE_FIELDS, `recipe '{id}'`, problems)

		local useProblem = Enums.Problem(Enums.ItemUse, recipe.Use, `recipe '{id}' Use`)
		if useProblem then
			table.insert(problems, useProblem)
		end
		local targetProblem = Enums.Problem(Enums.ItemTarget, recipe.Target, `recipe '{id}' Target`)
		if targetProblem then
			table.insert(problems, targetProblem)
		end

		local requiredItems: { [string]: number } = recipe.RequiredItems or {}
		if type(recipe.Required) ~= "table" then
			table.insert(problems, `recipe '{id}' has no Required table`)
		elseif not next(recipe.Required) and not next(requiredItems) and not recipe.Found then
			table.insert(problems, `recipe '{id}' has no Required materials and no RequiredItems`)
		else
			for materialId, amount in recipe.Required do
				if not CraftingConfig.Materials[materialId] then
					table.insert(problems, `recipe '{id}' requires unknown material '{materialId}'`)
				elseif amount < 1 then
					table.insert(problems, `recipe '{id}' requires {amount} of '{materialId}'`)
				elseif amount > CraftingConfig.Carry.MaterialCapacity then
					table.insert(
						problems,
						`recipe '{id}' requires {amount} '{materialId}', over the carry capacity of {CraftingConfig.Carry.MaterialCapacity}`
					)
				end
			end
		end

		for itemId, amount in requiredItems do
			if not CraftingConfig.Recipes[itemId] then
				table.insert(problems, `recipe '{id}' requires unknown item '{itemId}'`)
			elseif itemId == id then
				table.insert(problems, `recipe '{id}' requires itself`)
			elseif amount < 1 then
				table.insert(problems, `recipe '{id}' requires {amount} of item '{itemId}'`)
			elseif amount > CraftingConfig.Carry.ItemCapacity then
				table.insert(
					problems,
					`recipe '{id}' requires {amount} '{itemId}', over the item capacity of {CraftingConfig.Carry.ItemCapacity}`
				)
			end
		end

		if recipe.Use == Enums.ItemUse.Eat and not (type(recipe.Nutrition) == "number" and recipe.Nutrition > 0) then
			table.insert(problems, `recipe '{id}' is eaten but has Nutrition {tostring(recipe.Nutrition)}`)
		end

		if type(recipe.Charges) == "number" and recipe.Charges < 1 then
			table.insert(problems, `recipe '{id}' has Charges {recipe.Charges}`)
		end

		local revealedBy: { string } = recipe.RevealedBy or {}
		for _, requiredId in revealedBy do
			if not CraftingConfig.Recipes[requiredId] then
				table.insert(problems, `recipe '{id}' is revealed by unknown recipe '{requiredId}'`)
			elseif requiredId == id then
				table.insert(problems, `recipe '{id}' reveals itself and can never be crafted`)
			end
		end
	end

	return problems
end

return CraftingConfig
