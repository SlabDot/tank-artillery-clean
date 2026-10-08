--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local ImagesConfig = require(ReplicatedStorage.Shared.Config.ImagesConfig)
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))

local ClassSnapshot = Packet("ClassSnapshot")
local RequestClasses = Packet("RequestClasses")
local EquipClass = Packet("EquipClass")
local UnlockClass = Packet("UnlockClass")
local ClassResult = Packet("ClassResult")

local PANEL_NAME = "Customize"
local GUI_NAME = "LobbyTanks"
local ROOT_NAME = "Tanks"
local ICON_NAME = "tank_icon"
local SCALE_NAME = "Pick"
local EQUIPPED_SCALE = 1.12
local HOVER_SCALE = 1.06
local TWEEN_SECONDS = 0.15
local CONFIRM_SECONDS = 3
local OWNED_COLOR = Color3.new(1, 1, 1)
local BUYABLE_COLOR = Color3.fromRGB(170, 170, 170)
local LOCKED_COLOR = Color3.fromRGB(80, 80, 80)

type Icon = { label: ImageLabel, classId: string, scale: UIScale }

local CustomizeController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local icons: { Icon } = {}
local hovered: Icon? = nil
local classes: { [string]: any }? = nil
local pendingBuy: { classId: string, at: number }? = nil

local function notify(text: string, kind: string?)
	local notifications = Loader.NotificationController
	if notifications then
		notifications:Show(text, kind)
	end
end

local function classOfImage(image: string): string?
	for classId, art in ImagesConfig.Tanks do
		if art == image then
			return classId
		end
	end
	return nil
end

local function rowOf(classId: string): { [string]: any }?
	local list = if classes and type(classes.classes) == "table" then classes.classes else {}
	for _, row in list do
		if type(row) == "table" and row.id == classId then
			return row
		end
	end
	return nil
end

local function paint()
	local equipped = if classes then classes.equipped else nil
	for _, icon in icons do
		local row = rowOf(icon.classId)
		local owned = row ~= nil and row.owned == true
		local locked = row ~= nil and not owned and row.locked == true
		icon.label.ImageColor3 = if owned then OWNED_COLOR elseif locked then LOCKED_COLOR else BUYABLE_COLOR
		local target = if icon.classId == equipped then EQUIPPED_SCALE elseif icon == hovered then HOVER_SCALE else 1
		TweenService:Create(icon.scale, TweenInfo.new(TWEEN_SECONDS), { Scale = target }):Play()
	end
end

-- Buying takes a second click, since the panel has no price text to read before spending.
local function choose(icon: Icon)
	local row = rowOf(icon.classId)
	if not row or not classes then
		return
	end
	local name = string.upper(tostring(row.name or icon.classId))
	if classes.equipped == icon.classId then
		notify(`{name} IS EQUIPPED`)
	elseif row.owned == true then
		EquipClass:Fire({ classId = icon.classId })
	elseif row.locked == true then
		notify(`{name}: {string.upper(tostring(row.requirement or "LOCKED"))}`, "error")
	else
		local pending = pendingBuy
		if pending and pending.classId == icon.classId and os.clock() - pending.at < CONFIRM_SECONDS then
			pendingBuy = nil
			UnlockClass:Fire({ classId = icon.classId })
		else
			pendingBuy = { classId = icon.classId, at = os.clock() }
			notify(`CLICK AGAIN TO UNLOCK {name} FOR {Format.Comma(tonumber(row.price) or 0)} MEDALS`)
		end
	end
end

local function bindIcon(label: ImageLabel)
	local classId = classOfImage(label.Image)
	if not classId then
		label.Visible = false
		return
	end
	local scale = label:FindFirstChild(SCALE_NAME) :: UIScale?
	if not scale then
		local created = Instance.new("UIScale")
		created.Name = SCALE_NAME
		created.Parent = label
		scale = created
	end
	local icon: Icon = { label = label, classId = classId, scale = scale :: UIScale }
	table.insert(icons, icon)
	label.Active = true
	janitor:Add(label.MouseEnter:Connect(function()
		hovered = icon
		paint()
	end), "Disconnect")
	janitor:Add(label.MouseLeave:Connect(function()
		if hovered == icon then
			hovered = nil
			paint()
		end
	end), "Disconnect")
	janitor:Add(label.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			choose(icon)
		end
	end), "Disconnect")
end

local function open()
	if not root then
		return
	end
	root.Visible = true
	pendingBuy = nil
	RequestClasses:Fire({})
	paint()
end

local function close()
	hovered = nil
	if root then
		root.Visible = false
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui:FindFirstChild(ROOT_NAME)
	if not frame or not frame:IsA("GuiObject") then
		warn(`[CustomizeController] {GUI_NAME}/{ROOT_NAME} is missing`)
		return false
	end
	frame.Visible = false
	root = frame
	for _, label in frame:GetDescendants() do
		if label.Name == ICON_NAME and label:IsA("ImageLabel") then
			bindIcon(label)
		end
	end
	return true
end

-- The lobby tank has no button of its own, so a click on it in the world opens the panel.
local function onWorldClick(input: InputObject, processed: boolean)
	local kind = input.UserInputType
	if processed or (kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch) then
		return
	end
	local lobbyTank = Loader.LobbyTankController
	if lobbyTank and lobbyTank:HitTest(Vector2.new(input.Position.X, input.Position.Y)) then
		LobbyPanels.Toggle(PANEL_NAME)
	end
end

function CustomizeController:Init() end

function CustomizeController:Start()
	if not bind() then
		return
	end
	janitor:Add(ClassSnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		classes = data
		paint()
	end), "Disconnect")
	janitor:Add(ClassResult.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or data.ok == true then
			return
		end
		notify(tostring(data.reason or "That didn't work"), "error")
	end), "Disconnect")
	janitor:Add(UserInputService.InputEnded:Connect(onWorldClick), "Disconnect")
	LobbyPanels.Register(PANEL_NAME, {
		open = open,
		close = close,
		root = function()
			return root
		end,
	})
	RequestClasses:Fire({})
end

return CustomizeController
