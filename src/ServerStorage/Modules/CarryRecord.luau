--!strict
--!optimize 2
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.SharedModules.InteractionConfig)

export type PartState = {
	part: BasePart,
	anchored: boolean,
	collide: boolean,
	touch: boolean,
	query: boolean,
	massless: boolean,
	group: string,
}

export type CarryRecord = {
	model: Model,
	root: BasePart,
	parts: { PartState },
	prompt: ProximityPrompt,
	homeParent: Instance,
	homePivot: CFrame,
	boundsToPivot: CFrame,
	rotation: CFrame,
	size: Vector3,
	weight: number,
	noise: number,
	owner: Player?,
	tool: Tool?,
	toolConnection: RBXScriptConnection?,
	impacts: { RBXScriptConnection },
	revision: number,
	availableAt: number,
	returnAt: number?,
}

local CarryRecord = {}

local function capturePart(part: BasePart): PartState
	return {
		part = part,
		anchored = part.Anchored,
		collide = part.CanCollide,
		touch = part.CanTouch,
		query = part.CanQuery,
		massless = part.Massless,
		group = part.CollisionGroup,
	}
end

local function makePrompt(model: Model, root: BasePart): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "WorldPickup"
	prompt.ActionText = "Pick up"
	prompt.ObjectText = model:GetAttribute("InteractionName") or model.Name
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.MaxActivationDistance = Config.InteractionRange
	prompt.RequiresLineOfSight = true
	prompt.HoldDuration = 0.15
	prompt.Parent = root
	return prompt
end

-- Returns nil for anything that isn't a small, script-free prop. On success the model is welded to its
-- largest part and given a pickup prompt.
function CarryRecord.FromModel(model: Model): CarryRecord?
	local parts: { PartState } = {}
	local root: BasePart? = nil
	for _, child in model:GetDescendants() do
		if child:IsA("BaseScript") or child:IsA("Humanoid") then
			return nil
		end
		if child:IsA("BasePart") then
			table.insert(parts, capturePart(child))
			if not root or child.Size.Magnitude > root.Size.Magnitude then
				root = child
			end
		end
	end
	if not root or #parts > Config.MaximumPartCount then
		return nil
	end
	local bounds, size = model:GetBoundingBox()
	if math.max(size.X, size.Y, size.Z) > Config.MaximumObjectSize then
		return nil
	end
	model.PrimaryPart = root
	for _, state in parts do
		if state.part ~= root then
			local weld = Instance.new("WeldConstraint")
			weld.Name = "WorldCarryWeld"
			weld.Part0, weld.Part1 = root, state.part
			weld.Parent = state.part
		end
	end
	local prompt = makePrompt(model, root)
	local pivot = model:GetPivot()
	return {
		model = model,
		root = root,
		parts = parts,
		prompt = prompt,
		homeParent = model.Parent :: Instance,
		homePivot = pivot,
		boundsToPivot = bounds:ToObjectSpace(pivot),
		rotation = bounds.Rotation,
		size = size,
		weight = math.clamp(model:GetAttribute("CarryWeight") or 1, 0.5, 4),
		noise = math.clamp(model:GetAttribute("ImpactNoise") or 0.8, 0.1, 1),
		owner = nil,
		tool = nil,
		toolConnection = nil,
		impacts = {},
		revision = 0,
		availableAt = 0,
		returnAt = nil,
	}
end

function CarryRecord.MakeTool(record: CarryRecord): Tool
	local tool = Instance.new("Tool")
	tool.Name = record.prompt.ObjectText
	tool.CanBeDropped = false
	tool:SetAttribute("WorldCarry", true)
	tool:SetAttribute("CarrySize", record.size)
	tool:SetAttribute("CarryRotation", record.rotation)
	tool.ToolTip = "Q: aim / click: throw / G: drop"
	local model = record.model:Clone()
	CollectionService:RemoveTag(model, Config.CarryTag)
	local root = model.PrimaryPart :: BasePart
	for _, instance in model:GetDescendants() do
		if instance:IsA("ProximityPrompt") or instance:IsA("NoCollisionConstraint") then
			instance:Destroy()
		elseif instance:IsA("BasePart") then
			instance.Anchored = false
			instance.CanCollide = false
			instance.CanTouch = false
			instance.CanQuery = false
			instance.Massless = true
		end
	end
	root.Name = "Handle"
	root.Parent = tool
	model.Parent = tool
	local weight = Instance.new("NumberValue")
	weight.Name = "Weight"
	weight.Value = record.weight
	weight.Parent = tool
	return tool
end

-- Where a released or returning prop goes: its original parent, unless that has left the world.
function CarryRecord.WorldParent(record: CarryRecord): Instance
	return record.homeParent:IsDescendantOf(Workspace) and record.homeParent or Workspace
end

return CarryRecord
