--!strict
-- Shared fill-in for the authored card grids (inventory, customize): clone a hidden card template,
-- set its texts, its action button and its colour swatch.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ExplosionConfig = require(ReplicatedStorage.Shared.Config.ExplosionConfig)
local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)

export type Janitor = { Add: (self: any, item: any, method: any?) -> any }
export type CosmeticKind = "Skin" | "Explosion"
export type CosmeticLook = { name: string, tier: string, tierColor: Color3, outer: Color3, inner: Color3 }

local DIM = 0.45
local FALLBACK = Color3.fromRGB(165, 174, 194)

local CardKit = {}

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
	card.Name = "card"
	card.LayoutOrder = order
	card.Visible = true
	card.Parent = parent
	janitor:Add(card, "Destroy")
	return card
end

-- An inactive button takes the template's `InactiveColor` attribute, or is dimmed when it has none.
function CardKit.SetButton(card: Instance, text: string, active: boolean, onClick: () -> (), janitor: Janitor)
	local button = card:FindFirstChild("action_button")
	if not button or not button:IsA("GuiButton") then
		return
	end
	CardKit.SetText(button, "button_text", text)
	button.Active = active
	button.AutoButtonColor = active
	local inactiveColor = button:GetAttribute("InactiveColor")
	if not active and typeof(inactiveColor) == "Color3" then
		button.BackgroundColor3 = inactiveColor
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

function CardKit.CosmeticLook(kind: CosmeticKind, id: string): CosmeticLook?
	if kind == "Skin" then
		local skin = SkinConfig.Get(id)
		if not skin then
			return nil
		end
		return {
			name = skin.name,
			tier = skin.tier,
			tierColor = SkinConfig.TierColors[skin.tier] or FALLBACK,
			outer = skin.scheme.hull,
			inner = skin.scheme.turret,
		}
	end
	local blast = ExplosionConfig.Get(id)
	if not blast then
		return nil
	end
	local tierColor = SkinConfig.TierColors[blast.tier] or FALLBACK
	local palette = blast.palette
	local outer = if palette then palette.fireball else blast.glyphColors[1] or tierColor
	return {
		name = blast.name,
		tier = blast.tier,
		tierColor = tierColor,
		outer = outer,
		inner = if palette then palette.ring else blast.glyphColors[2] or outer,
	}
end

function CardKit.PaintSwatch(card: Instance, outer: Color3, inner: Color3)
	local swatch = card:FindFirstChild("swatch", true)
	if not swatch or not swatch:IsA("GuiObject") then
		return
	end
	swatch.BackgroundColor3 = outer
	local core = swatch:FindFirstChild("inner")
	if core and core:IsA("GuiObject") then
		core.BackgroundColor3 = inner
	end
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
