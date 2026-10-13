--!strict
-- Shared fill-in for the authored card grids (inventory, customize, weapons, shop): clone a hidden card template,
-- set its texts and its action button, and show a blast's glyphs or a skin's tank.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")

export type Janitor = { Add: (self: any, item: any, method: any?) -> any }
export type CosmeticKind = "Skin" | "Explosion"

local DIM = 0.45
local MAX_GLYPHS = 2
-- The card font has no glyph for these blast symbols, so cards show an emoji that renders instead.
local CARD_GLYPHS: { [string]: string } = {
	["✦"] = "✨",
	["○"] = "⚪",
	["●"] = "🟢",
	["❄"] = "❄️",
	["✿"] = "🌸",
	["❀"] = "🌼",
}
local ASSETS = "Assets"
local TANK_MODELS = "TankModels"
local SHOWN_ATTRIBUTE = "ShownSkin"
local VIEW_FOV = 30
local TANK_YAW = math.rad(-30)
local TANK_LIFT = 0.3

local CardKit = {}

local authoredColors: { [GuiButton]: Color3 } = setmetatable({} :: any, { __mode = "k" })

function CardKit.Text(parent: Instance, name: string): TextLabel?
	local found = parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

function CardKit.SetText(parent: Instance, name: string, text: string, color: Color3?)
	local label = CardKit.Text(parent, name)
	if not label then
		return
	end
	label.Text = text
	if color then
		label.TextColor3 = color
	end
end

function CardKit.Clone(template: GuiObject, parent: Instance, order: number, janitor: Janitor): GuiObject
	local card = template:Clone()
	-- The panel's hover binding may already sit on the template; a clone carrying its marker and UIScale would be
	-- skipped by UiMotion and never react to the mouse.
	card:SetAttribute("UiMotion", nil)
	local press = card:FindFirstChild("Press")
	if press and press:IsA("UIScale") then
		press:Destroy()
	end
	card.Name = "card"
	card.LayoutOrder = order
	card.Visible = true
	card.Parent = parent
	janitor:Add(card, "Destroy")
	return card
end

-- An inactive button takes the template's `InactiveColor` attribute (its art is tinted, or its fill recoloured when
-- it has no art), or is dimmed when it has none.
function CardKit.SetButton(card: Instance, text: string, active: boolean, onClick: () -> (), janitor: Janitor)
	local button = card:FindFirstChild("action_button")
	if not button or not button:IsA("GuiButton") then
		return
	end
	CardKit.SetText(button, "button_text", text)
	button.Active = active
	-- UiMotion gives the hover and press feedback; the engine's tint on top washes the colour out and edges it.
	button.AutoButtonColor = false
	local art: ImageButton? = if button:IsA("ImageButton") and button.Image ~= "" then button else nil
	local authored = authoredColors[button] or if art then art.ImageColor3 else button.BackgroundColor3
	authoredColors[button] = authored
	local inactiveColor = button:GetAttribute("InactiveColor")
	if typeof(inactiveColor) == "Color3" then
		local color = if active then authored else inactiveColor
		if art then
			art.ImageColor3 = color
		else
			button.BackgroundColor3 = color
		end
	elseif button:IsA("ImageButton") then
		button.ImageTransparency = if active then 0 else DIM
	end
	janitor:Add(button.Activated:Connect(function()
		if active then
			onClick()
		end
	end), "Disconnect")
end

-- An empty `image` keeps the template's own art.
function CardKit.SetImage(card: Instance, name: string, image: string, dimmed: boolean?)
	local icon = card:FindFirstChild(name, true)
	if icon and icon:IsA("ImageLabel") then
		if image ~= "" then
			icon.Image = image
		end
		icon.ImageTransparency = if dimmed then DIM else 0
	end
end

function CardKit.Show(card: Instance, name: string, visible: boolean)
	local item = card:FindFirstChild(name, true)
	if item and item:IsA("GuiObject") then
		item.Visible = visible
	end
end

-- Clicks on the card body that are not on its action button.
function CardKit.OnClick(card: GuiObject, onClick: () -> (), janitor: Janitor)
	janitor:Add(card.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			onClick()
		end
	end), "Disconnect")
end

-- A blast's first glyphs as card text, and the colour they are drawn in.
function CardKit.BlastGlyphs(id: string): (string, Color3?)
	local blast = ExplosionConfig.Get(id)
	if not blast then
		return "", nil
	end
	local shown = {}
	for index = 1, math.min(#blast.glyphs, MAX_GLYPHS) do
		local symbol = blast.glyphs[index]
		shown[index] = CARD_GLYPHS[symbol] or symbol
	end
	return table.concat(shown, " "), blast.glyphColors[1]
end

-- Puts `image` on `icon` (an authored ImageLabel) and returns true; hides the icon and returns false when the card
-- has no icon or there is no image, so the caller falls back to its 3D view.
function CardKit.Picture(icon: Instance?, image: string): boolean
	if not icon or not icon:IsA("ImageLabel") then
		return false
	end
	icon.Visible = image ~= ""
	if image ~= "" then
		IconArt.Apply(icon, image)
	end
	return image ~= ""
end

function CardKit.SkinIcon(icon: Instance?, skinId: string?): boolean
	return CardKit.Picture(icon, if skinId then ImagesConfig.Skin(skinId) else "")
end

-- A view that already shows the skin is left alone, so repainting a card never rebuilds its model.
function CardKit.ShowTank(view: ViewportFrame, skinId: string, distance: number): boolean
	if view:GetAttribute(SHOWN_ATTRIBUTE) == skinId then
		return true
	end
	view:SetAttribute(SHOWN_ATTRIBUTE, nil)
	for _, item in view:GetChildren() do
		if item:IsA("Model") or item:IsA("Camera") then
			item:Destroy()
		end
	end
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local models = assets and assets:FindFirstChild(TANK_MODELS)
	local source = models and models:FindFirstChild(skinId)
	if not source or not source:IsA("Model") then
		return false
	end
	local model = source:Clone()
	model:PivotTo(CFrame.Angles(0, TANK_YAW, 0))
	model.Parent = view
	local box, size = model:GetBoundingBox()
	local reach = math.max(size.X, size.Y, size.Z)
	local camera = Instance.new("Camera")
	camera.FieldOfView = VIEW_FOV
	camera.CFrame = CFrame.lookAt(box.Position + Vector3.new(0, reach * TANK_LIFT, reach * distance), box.Position)
	camera.Parent = view
	view.CurrentCamera = camera
	view:SetAttribute(SHOWN_ATTRIBUTE, skinId)
	return true
end

function CardKit.Cards(scroll: Instance): { GuiObject }
	local cards = {}
	for _, child in scroll:GetChildren() do
		if child.Name == "card" and child:IsA("GuiObject") then
			table.insert(cards, child)
		end
	end
	table.sort(cards, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	return cards
end

return CardKit
