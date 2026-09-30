--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local CraftingConfig = require(ReplicatedStorage.Shared.Config.CraftingConfig)
local HudKit = require(ReplicatedStorage.Shared.Util.HudKit)
local Log = require(ReplicatedStorage.Shared.Util.Log)

local CarrySnapshot = Packet("CarrySnapshot")

local SLOT_NAME = "Slot"
local PANEL_NAME = "Inventory"

local InventoryController = {}

local log = Log.new("InventoryController")
local list: ScrollingFrame? = nil
local slotTemplate: Frame? = nil
local emptyLabel: TextLabel? = nil

local function render(materials: { [string]: number })
	local scroller, template = list, slotTemplate
	if not scroller or not template then
		return
	end
	HudKit.ClearNamed(scroller, SLOT_NAME)

	local ids = HudKit.SortedKeys(materials)
	for order, materialId in ids do
		local material = CraftingConfig.GetMaterial(materialId)
		local slot = template:Clone()
		slot.Name = SLOT_NAME
		slot.LayoutOrder = order
		slot.Visible = true
		HudKit.SetIcon(slot, "Icon", if material then material.Icon else "")
		HudKit.SetLabel(slot, "Amount", `x{materials[materialId]}`)
		slot.Parent = scroller
	end

	if emptyLabel then
		emptyLabel.Visible = #ids == 0
	end
end

-- HUDController owns panel visibility: it holds the exclusivity rule, the motion and the
-- Close/opener wiring for every panel. This controller only fills the one it is handed.
function InventoryController:IsOpen(): boolean
	return Loader.HUDController:IsPanelOpen(PANEL_NAME)
end

function InventoryController:SetOpen(open: boolean)
	if open then
		Loader.HUDController:OpenPanel(PANEL_NAME)
	else
		Loader.HUDController:ClosePanel(PANEL_NAME)
	end
end

function InventoryController:Toggle()
	Loader.HUDController:TogglePanel(PANEL_NAME)
end

function InventoryController:Init() end

function InventoryController:Start()
	local inventory = HudKit.Panel("Inventory")
	if not inventory then
		log:Warn("Main.Inventory not found; controller idle")
		return
	end

	local scroller = inventory:FindFirstChild("ScrollingFrame")
	if not scroller or not scroller:IsA("ScrollingFrame") then
		log:Warn("Main.Inventory.ScrollingFrame not found; controller idle")
		return
	end
	list = scroller

	slotTemplate = HudKit.TakeTemplate(scroller, SLOT_NAME)
	if not slotTemplate then
		log:Warn("no '%s' template in Main.Inventory.ScrollingFrame; controller idle", SLOT_NAME)
		return
	end

	local empty = inventory:FindFirstChild("Empty")
	if empty and empty:IsA("TextLabel") then
		empty.Visible = true
		emptyLabel = empty
	end

	CarrySnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.materials) ~= "table" then
			return
		end
		render(data.materials)
	end)
end

return InventoryController
