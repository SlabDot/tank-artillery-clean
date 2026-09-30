--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Signal = require(ReplicatedStorage.Packages.Signal)
local CraftingConfig = require(ReplicatedStorage.Shared.Config.CraftingConfig)
local HudKit = require(ReplicatedStorage.Shared.Util.HudKit)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local UIAnim = require(script.Parent:WaitForChild("UIAnim"))

local CarrySnapshot = Packet("CarrySnapshot")
local UseItem = Packet("UseItem")

local SLOT_COUNT = 5
local NUMBER_KEYS: { Enum.KeyCode } = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
}

local SELECT_TWEEN = TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local LIFT_TWEEN = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local SELECTED_SCALE = 1.16
local SELECTED_LIFT = 0.08
local SELECTED_SHINE_COLOR = Color3.fromRGB(255, 214, 92)
local SELECTED_SHINE_TRANSPARENCY = 0
-- Same period as the decor driver's sunbursts, so a held slot drifts at the kit's pace.
local GLINT_TWEEN = TweenInfo.new(6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1)

type Slot = {
	frame: Frame,
	icon: ImageLabel?,
	iconHome: UDim2?,
	amount: TextLabel?,
	bar: Frame?,
	filler: Frame?,
	shine: ImageLabel?,
	glint: Tween?,
	shineColor: Color3,
	shineTransparency: number,
	selected: boolean,
}

type Entry = {
	name: string,
	icon: string,
	charges: number,
	maxCharges: number,
	itemId: string?,
	tool: Tool?,
}

local HotbarController = {}

HotbarController.ItemsChanged = Signal.new()

local log = Log.new("HotbarController")
local slots: { Slot } = {}
local crafted: { { itemId: string, charges: number } } = {}
local entries: { Entry } = {}
local selectedItemId: string? = nil
local lastCount = -1
local strip: Frame? = nil

local function clearSlot(slot: Slot)
	if slot.icon then
		slot.icon.Image = ""
	end
	if slot.amount then
		slot.amount.Visible = false
	end
	if slot.bar then
		slot.bar.Visible = false
	end
end

local function fillSlot(slot: Slot, entry: Entry)
	if slot.icon then
		slot.icon.Image = entry.icon
	end
	-- Icons are content that may not exist yet, so a slot with no image falls back to the
	-- name rather than rendering as an empty square.
	if slot.amount then
		if entry.charges > 1 then
			slot.amount.Visible = true
			slot.amount.Text = `x{entry.charges}`
		elseif entry.icon == "" then
			slot.amount.Visible = true
			slot.amount.Text = entry.name
		else
			slot.amount.Visible = false
		end
	end
	if slot.bar then
		slot.bar.Visible = entry.maxCharges > 1
	end
	if entry.maxCharges > 1 then
		HudKit.SetFill(slot.filler, entry.charges / entry.maxCharges)
	end
end

local function setSelected(slot: Slot, selected: boolean)
	if slot.selected == selected then
		return
	end
	slot.selected = selected

	UIAnim.Hold(slot.frame, selected, SELECTED_SCALE)

	local icon, home = slot.icon, slot.iconHome
	if icon and home then
		TweenService:Create(icon, LIFT_TWEEN, {
			Position = if selected then home - UDim2.fromScale(0, SELECTED_LIFT) else home,
		}):Play()
	end

	local shine = slot.shine
	if shine then
		TweenService:Create(shine, SELECT_TWEEN, {
			ImageColor3 = if selected then SELECTED_SHINE_COLOR else slot.shineColor,
			ImageTransparency = if selected then SELECTED_SHINE_TRANSPARENCY else slot.shineTransparency,
		}):Play()

		if slot.glint then
			slot.glint:Cancel()
			slot.glint = nil
			shine.Rotation = 0
		end
		if selected then
			local glint = TweenService:Create(shine, GLINT_TWEEN, { Rotation = 360 })
			slot.glint = glint
			glint:Play()
		end
	end
end

local function selectedIndexNow(): number?
	local player = Players.LocalPlayer
	local character = player and player.Character

	for index, entry in entries do
		if entry.tool and entry.tool.Parent == character then
			return index
		end
	end
	if selectedItemId then
		for index, entry in entries do
			if entry.itemId == selectedItemId then
				return index
			end
		end
	end
	return nil
end

local function applySelection()
	local selected = selectedIndexNow()
	for index, slot in slots do
		setSelected(slot, entries[index] ~= nil and index == selected)
	end
end

local function carriedTools(): { Tool }
	local player = Players.LocalPlayer
	local tools: { Tool } = {}
	local backpack = player and player:FindFirstChildOfClass("Backpack")
	if backpack then
		for _, child in backpack:GetChildren() do
			if child:IsA("Tool") then
				table.insert(tools, child)
			end
		end
	end
	local character = player and player.Character
	if character then
		for _, child in character:GetChildren() do
			if child:IsA("Tool") then
				table.insert(tools, child)
			end
		end
	end
	table.sort(tools, function(a, b)
		return a.Name < b.Name
	end)
	return tools
end

local function rebuild()
	table.clear(entries)

	for _, item in crafted do
		local recipe = CraftingConfig.GetRecipe(item.itemId)
		table.insert(entries, {
			name = if recipe then recipe.Name else item.itemId,
			icon = if recipe then recipe.Icon else "",
			charges = item.charges,
			maxCharges = if recipe then recipe.Charges else 1,
			itemId = item.itemId,
			tool = nil,
		})
	end

	for _, tool in carriedTools() do
		if #entries >= SLOT_COUNT then
			break
		end
		table.insert(entries, {
			name = tool.Name,
			icon = tool.TextureId,
			charges = 1,
			maxCharges = 1,
			itemId = nil,
			tool = tool,
		})
	end

	for index, slot in slots do
		local entry = entries[index]
		if entry then
			fillSlot(slot, entry)
		else
			clearSlot(slot)
		end
		slot.frame.Visible = entry ~= nil
	end

	applySelection()

	if #entries ~= lastCount then
		lastCount = #entries
		HotbarController.ItemsChanged:Fire(#entries)
	end
end

function HotbarController:HasItems(): boolean
	return #entries > 0
end

-- The dead cannot use what they were carrying: SpectateController tucks the strip away rather
-- than leaving five live buttons under a spectator camera.
function HotbarController:SetHidden(hidden: boolean)
	if not strip then
		return
	end
	if hidden then
		UIAnim.Hide(strip)
	else
		UIAnim.Show(strip)
	end
end

function HotbarController:Use(index: number)
	local entry = entries[index]
	if not entry then
		return
	end

	local tool = entry.tool
	if tool then
		local player = Players.LocalPlayer
		local character = player and player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return
		end
		selectedItemId = nil
		if tool.Parent == character then
			humanoid:UnequipTools()
		else
			humanoid:EquipTool(tool)
		end
		applySelection()
		return
	end

	if entry.itemId then
		selectedItemId = entry.itemId
		applySelection()
		local slot = slots[index]
		UIAnim.Pulse(slot and slot.icon)
		UseItem:Fire({ itemId = entry.itemId })
	end
end

function HotbarController:Init() end

function HotbarController:Start()
	local hotbar = HudKit.Panel("Hotbar")
	if not hotbar then
		log:Warn("Main.Hotbar not found; controller idle")
		return
	end
	strip = hotbar

	for index = 1, SLOT_COUNT do
		local frame = hotbar:FindFirstChild(tostring(index))
		if not frame or not frame:IsA("Frame") then
			continue
		end

		local icon = frame:FindFirstChild("Icon")
		local amount = frame:FindFirstChild("Amount")
		local bar = frame:FindFirstChild("Bar")
		local filler = bar and bar:FindFirstChild("Filler")
		local shine = frame:FindFirstChild("Shine")
		local shineLabel = if shine and shine:IsA("ImageLabel") then shine else nil
		local slot: Slot = {
			frame = frame,
			icon = if icon and icon:IsA("ImageLabel") then icon else nil,
			iconHome = if icon and icon:IsA("ImageLabel") then icon.Position else nil,
			amount = if amount and amount:IsA("TextLabel") then amount else nil,
			bar = if bar and bar:IsA("Frame") then bar else nil,
			filler = if filler and filler:IsA("Frame") then filler else nil,
			shine = shineLabel,
			glint = nil,
			shineColor = if shineLabel then shineLabel.ImageColor3 else Color3.new(1, 1, 1),
			shineTransparency = if shineLabel then shineLabel.ImageTransparency else 0,
			selected = false,
		}
		slots[index] = slot
		clearSlot(slot)
		frame.Visible = false

		HudKit.Button(frame, function()
			self:Use(index)
		end)
	end

	if #slots == 0 then
		log:Warn("Main.Hotbar has no slots named 1-%d; controller idle", SLOT_COUNT)
		return
	end

	-- Main.Hotbar replaces the Roblox backpack bar, so both must never be on screen at once.
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)

	CarrySnapshot.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.items) ~= "table" then
			return
		end
		crafted = data.items
		rebuild()
	end)

	local player = Players.LocalPlayer
	local function watch(container: Instance)
		container.ChildAdded:Connect(rebuild)
		container.ChildRemoved:Connect(rebuild)
	end

	local backpack = player:WaitForChild("Backpack", 30)
	if backpack then
		watch(backpack)
	end
	if player.Character then
		watch(player.Character)
	end
	player.CharacterAdded:Connect(function(character)
		watch(character)
		rebuild()
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		local index = table.find(NUMBER_KEYS, input.KeyCode)
		if index then
			self:Use(index)
		end
	end)

	rebuild()
end

return HotbarController
