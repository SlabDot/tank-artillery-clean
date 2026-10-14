--!strict
-- The Weapons panel's card strip, a weapon's authored model shown in a ViewportFrame, and its stats at a
-- level as bar fractions.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")

export type Stat = { label: string, value: string, fraction: number }
export type Strip = { scroller: ScrollingFrame, card: GuiObject }

local ASSETS = "Assets"
local WEAPON_MODELS = "WeaponModels"
local VIEW_FOV = 30
local SPIN_SPEED = 0.9
local BOB_HEIGHT = 0.06
local BOB_SPEED = 2
-- Set in Studio on 9-sliced panel art: the width its slices were drawn for, as on the garage.
local SLICE_WIDTH_ATTRIBUTE = "SliceWidth"
local SCROLL = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local WeaponView = {}

local scrollTweens: { [ScrollingFrame]: Tween } = setmetatable({}, { __mode = "k" }) :: any

local maxDamage, maxRadius, maxAmmo = 1, 1, 1
for _, weapon in WeaponConfig.Weapons do
	local damageMul, blastMul = WeaponLevel.Multipliers(weapon.id, WeaponUpgradeConfig.MaxLevel)
	maxDamage = math.max(maxDamage, weapon.maxDamage * damageMul)
	maxRadius = math.max(maxRadius, weapon.radius * blastMul)
	maxAmmo = math.max(maxAmmo, weapon.ammo or 0)
end

local function clearModels(view: Instance)
	for _, item in view:GetChildren() do
		if item:IsA("Model") or item:IsA("Camera") then
			item:Destroy()
		end
	end
end

-- Takes the strip's first card (the child holding `marker`) as the template, without its sample models, and
-- clears the authored samples. The template stays out of the panel, so UiMotion binds each clone afresh.
function WeaponView.CaptureStrip(scroller: ScrollingFrame, marker: string): Strip?
	local template: GuiObject? = nil
	for _, item in scroller:GetChildren() do
		if item:IsA("GuiObject") and item:FindFirstChild(marker) then
			if not template or item.LayoutOrder < template.LayoutOrder then
				template = item
			end
		end
	end
	if not template then
		return nil
	end
	local card = template:Clone()
	for _, item in scroller:GetChildren() do
		if item:IsA("GuiObject") and item:FindFirstChild(marker) then
			item:Destroy()
		end
	end
	for _, item in card:GetDescendants() do
		if item:IsA("ViewportFrame") then
			clearModels(item)
		end
	end
	return { scroller = scroller, card = card }
end

-- Cards are sized from the strip's height, which the automatic canvas size does not follow, so the canvas width
-- is set from the laid-out cards instead.
function WeaponView.FitCanvas(scroller: ScrollingFrame): RBXScriptConnection?
	local layout = scroller:FindFirstChildOfClass("UIListLayout")
	if not layout then
		return nil
	end
	local padding = scroller:FindFirstChildOfClass("UIPadding")
	local function fit()
		local edges = if padding then padding.PaddingLeft.Offset + padding.PaddingRight.Offset else 0
		scroller.CanvasSize = UDim2.fromOffset(layout.AbsoluteContentSize.X + edges, 0)
	end
	fit()
	return layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fit)
end

-- Glides the strip so `card` is in view, centred when it has to move.
function WeaponView.ScrollTo(scroller: ScrollingFrame, card: GuiObject?)
	if not card then
		return
	end
	local left = card.AbsolutePosition.X - scroller.AbsolutePosition.X
	local right = left + card.AbsoluteSize.X
	local window = scroller.AbsoluteWindowSize.X
	if left >= 0 and right <= window then
		return
	end
	local target = scroller.CanvasPosition.X + left - (window - card.AbsoluteSize.X) / 2
	local limit = math.max(0, scroller.AbsoluteCanvasSize.X - window)
	local previous = scrollTweens[scroller]
	if previous then
		previous:Cancel()
	end
	local glide = TweenService:Create(scroller, SCROLL, { CanvasPosition = Vector2.new(math.clamp(target, 0, limit), 0) })
	scrollTweens[scroller] = glide
	glide:Play()
end

-- Back to the start for a new list. A glide still running from the old list, or a touch fling still coasting, would
-- otherwise carry on over the new cards, so both are stopped first.
function WeaponView.ScrollHome(scroller: ScrollingFrame)
	local glide = scrollTweens[scroller]
	if glide then
		glide:Cancel()
		scrollTweens[scroller] = nil
	end
	scroller.ScrollingEnabled = false
	scroller.CanvasPosition = Vector2.zero
	task.defer(function()
		scroller.ScrollingEnabled = true
	end)
end

-- Freshly cloned cards are laid out on the next frame and the canvas is fitted to them on the one after, so a scroll
-- right after a rebuild waits for both.
function WeaponView.ScrollSoon(scroller: ScrollingFrame, card: () -> GuiObject?)
	task.spawn(function()
		RunService.Heartbeat:Wait()
		RunService.Heartbeat:Wait()
		WeaponView.ScrollTo(scroller, card())
	end)
end

-- Scales the slices of every 9-sliced art under `root` that carries `SliceWidth`, so corners and headers keep
-- their proportions at any screen size.
function WeaponView.FitSlices(root: Instance): { RBXScriptConnection }
	local connections = {}
	for _, art in root:GetDescendants() do
		local width = art:GetAttribute(SLICE_WIDTH_ATTRIBUTE)
		if not art:IsA("ImageLabel") or type(width) ~= "number" or width <= 0 then
			continue
		end
		local function fit()
			if art.AbsoluteSize.X > 0 then
				art.SliceScale = art.AbsoluteSize.X / width
			end
		end
		fit()
		table.insert(connections, art:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit))
	end
	return connections
end

-- Puts the weapon's model in `view`, framed by its size; nil (or a weapon without a model) clears it. With a
-- `level`, only the parts up to that upgrade level show; without one, the fully upgraded look does.
function WeaponView.Fill(view: ViewportFrame, weaponId: string?, distance: number, yaw: number, level: number?): Model?
	clearModels(view)
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local models = assets and assets:FindFirstChild(WEAPON_MODELS)
	local source = if weaponId and models then models:FindFirstChild(weaponId) else nil
	if not source or not source:IsA("Model") then
		return nil
	end
	local model = source:Clone()
	if level then
		WeaponLevel.ShowParts(model, level)
	end
	model:PivotTo(CFrame.Angles(0, yaw, 0))
	model.Parent = view
	local camera = Instance.new("Camera")
	camera.FieldOfView = VIEW_FOV
	local extents = model:GetExtentsSize()
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 0, math.max(extents.X, extents.Y, extents.Z) * distance), Vector3.zero)
	camera.Parent = view
	view.CurrentCamera = camera
	return model
end

-- Spins and bobs `model` until the returned connection is disconnected.
function WeaponView.Spin(model: Model): RBXScriptConnection
	local started = os.clock()
	local bob = BOB_HEIGHT * model:GetExtentsSize().Y
	return RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		model:PivotTo(CFrame.new(0, math.sin(t * BOB_SPEED) * bob, 0) * CFrame.Angles(0, t * SPIN_SPEED, 0))
	end)
end

-- Shots that land several blasts, each dealing `share` of the damage; nil for one blast.
local function hitCount(weapon: WeaponConfig.Weapon): number?
	local tune = weapon.tune
	local count = if weapon.behavior == "Waves"
		then (tune.waves or 1) * (tune.perWave or 1)
		elseif weapon.behavior == "Drops" or weapon.behavior == "Zipper" then tune.count
		else nil
	return if count and count > 1 and tune.share then count else nil
end

function WeaponView.Stats(weapon: WeaponConfig.Weapon, level: number): { Stat }
	local damageMul, blastMul = WeaponLevel.Multipliers(weapon.id, level)
	local damage = math.floor(weapon.maxDamage * damageMul + 0.5)
	local radius = math.floor(weapon.radius * blastMul + 0.5)
	local ammo = weapon.ammo
	-- A multi-hit weapon's maxDamage is never dealt by one blast, so the card shows each hit and how many there are.
	local hits = hitCount(weapon)
	local damageText = if hits
		then string.format("%d x%d", math.floor(damage * weapon.tune.share + 0.5), hits)
		else tostring(damage)
	return {
		{ label = "DAMAGE", value = damageText, fraction = damage / maxDamage },
		{ label = "RADIUS", value = tostring(radius), fraction = radius / maxRadius },
		{
			label = "AMMO",
			value = if ammo then tostring(ammo) else "INF",
			fraction = if ammo then ammo / maxAmmo else 1,
		},
	}
end

return WeaponView
