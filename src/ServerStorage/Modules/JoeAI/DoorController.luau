--!strict
--!optimize 2

-- // Imports

local Config = require(script.Parent.Config)

-- // Types

type DoorData = {
	hitbox: BasePart,
	inside: boolean,
}

type GeneralModule = {
	DoorSetHolder: (doorModel: Model, holderKey: any, shouldHold: boolean, fromPosition: Vector3?) -> (),
}

type DoorController = {
	rootPart: BasePart,
	general: GeneralModule,
	doors: {[Model]: DoorData},
	accumulator: number,
	Update: (self: DoorController, deltaTime: number) -> (),
	Destroy: (self: DoorController) -> (),
}

-- // Main

local DoorController = {}
DoorController.__index = DoorController

-- // Public Methods

function DoorController.new(rootPart: BasePart, doorsFolder: Folder, general: GeneralModule): DoorController
	local doors: {[Model]: DoorData} = {}

	for _, child in doorsFolder:GetChildren() do
		if child:IsA("Model") then
			local hitbox = child:FindFirstChild("hitbox")
			local hinge = child:FindFirstChild("HingeConstraint")
			local openValue = child:FindFirstChild("Open")
			if hitbox and hitbox:IsA("BasePart") and hinge and openValue then
				doors[child] = {
					hitbox = hitbox,
					inside = false,
				}
			end
		end
	end

	return setmetatable({
		rootPart = rootPart,
		general = general,
		doors = doors,
		accumulator = 0,
	}, DoorController) :: any
end

function DoorController.Update(self: DoorController, deltaTime: number)
	if not self.rootPart.Parent then
		self:Destroy()
		return
	end
	self.accumulator += deltaTime
	if self.accumulator < Config.DoorCheckInterval then
		return
	end
	self.accumulator %= Config.DoorCheckInterval

	for door, data in self.doors do
		if not door.Parent or not data.hitbox.Parent then
			if data.inside and door.Parent then
				self.general.DoorSetHolder(door, "npc", false, self.rootPart.Position)
			end
			self.doors[door] = nil
			continue
		end

		local localPosition = data.hitbox.CFrame:PointToObjectSpace(self.rootPart.Position)
		local halfSize = data.hitbox.Size * 0.5
		local isInside = math.abs(localPosition.X) <= halfSize.X
			and math.abs(localPosition.Y) <= halfSize.Y
			and math.abs(localPosition.Z) <= halfSize.Z
		local range = Config.DoorInteractionRange + (if data.inside then Config.AgentParameters.AgentRadius else 0)
		local offset = data.hitbox.Position - self.rootPart.Position
		local sameFloor = math.abs(offset.Y) <= halfSize.Y + Config.AgentParameters.AgentHeight
		local isNearby = sameFloor and offset.Magnitude <= range
		local shouldHold = isInside or isNearby

		if shouldHold ~= data.inside then
			data.inside = shouldHold
			self.general.DoorSetHolder(door, "npc", shouldHold, self.rootPart.Position)
		end
	end
end

function DoorController.Destroy(self: DoorController)
	for door, data in self.doors do
		if data.inside and door.Parent then
			self.general.DoorSetHolder(door, "npc", false, self.rootPart.Position)
		end
	end
	table.clear(self.doors)
end

return DoorController
