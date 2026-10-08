--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Maps = require(ReplicatedStorage.Shared.Util.Maps)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)
local TankPaint = require(script.Parent.Parent:WaitForChild("Arena"):WaitForChild("View"):WaitForChild("TankPaint"))

local ROLE_ATTRIBUTE = "PaintRole"
local SKIN_ATTRIBUTE = "SkinId"
local ROLES = {
	hull = true,
	turret = true,
	tread = true,
	wheel = true,
	spoke = true,
	barrel = true,
	muzzle = true,
	accent = true,
	brow = true,
}

local LobbyTankController = {}

local janitor = Janitor.new()
local tank: Model? = nil
local previewId: string? = nil

local function equippedSkin(): string
	local id = Players.LocalPlayer:GetAttribute(SKIN_ATTRIBUTE)
	return if SkinConfig.Exists(id) then id :: string else SkinConfig.Default
end

local function shownSkin(): string
	return previewId or equippedSkin()
end

-- The authored tank carries baked textures; a skin is flat colour per part, as tanks look in a match.
local function paintPart(part: BasePart, scheme: TankPaint.Scheme)
	local role = part:GetAttribute(ROLE_ATTRIBUTE)
	if type(role) ~= "string" or not ROLES[role] then
		return
	end
	for _, child in part:GetChildren() do
		if child:IsA("SurfaceAppearance") then
			child:Destroy()
		end
	end
	part.Color = TankPaint.RoleColor(scheme, role :: TankPaint.Role)
	part.Material = TankPaint.RoleMaterial(scheme, role :: TankPaint.Role)
end

local function paint()
	local model = tank
	if not model then
		return
	end
	local scheme = TankPaint.SchemeOf(shownSkin())
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			paintPart(part, scheme)
		end
	end
end

-- Shows `skinId` on the lobby tank without equipping it; nil goes back to the equipped skin.
function LobbyTankController:Preview(skinId: string?)
	previewId = if skinId and SkinConfig.Exists(skinId) then skinId else nil
	paint()
end

local function awaitTank(): Model
	local found = Maps.LobbyPlayerTank()
	while not found do
		Workspace.DescendantAdded:Wait()
		found = Maps.LobbyPlayerTank()
	end
	return found
end

function LobbyTankController:Init() end

function LobbyTankController:Start()
	local model = awaitTank()
	tank = model
	janitor:Add(model.DescendantAdded:Connect(function(part: Instance)
		if part:IsA("BasePart") then
			paintPart(part, TankPaint.SchemeOf(shownSkin()))
		end
	end), "Disconnect")
	janitor:Add(Players.LocalPlayer:GetAttributeChangedSignal(SKIN_ATTRIBUTE):Connect(paint), "Disconnect")
	paint()
end

return LobbyTankController
