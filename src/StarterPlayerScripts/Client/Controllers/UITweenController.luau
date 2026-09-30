--[[
	Global button feel (hover grow/tilt, icon hop, press pop), the decorative layer
	(sunburst spin, glow breathe, star twinkle), icon idle life, and the HUD side-rail
	slide. Panel open/close motion and the blur belong to UIAnim; :OpenFrame/:CloseFrame
	forward there.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

local controllers = script.Parent
local UIAnim = require(controllers:WaitForChild("UIAnim"))
local parts = controllers:WaitForChild("UITweenParts")
local GuiTree = require(parts:WaitForChild("GuiTree"))
local Hover = require(parts:WaitForChild("Hover"))
local Decor = require(parts:WaitForChild("Decor"))
local IconLife = require(parts:WaitForChild("IconLife"))
local SideRails = require(parts:WaitForChild("SideRails"))

local SHOP_FRAMES = {
	Store = true,
	PremiumShop = true,
}

local CURRENCY_ICON_PATH = { "Currencys", "Bananas", "Icon" }
local ICON_RAILS = { "LeftButtons", "TopButtons", "ButtonDoubles" }

-- Keep "Settings" in step with HUDController's PANEL_NAMES; the rest are non-panel
-- ScreenGuis the player clicks ("Main" is the in-match kit).
local HOOKED_GUIS = { "Settings", "Main", "TutorialGui", "AdminPanel" }

local UITweenController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local SFXController

local openFrame = nil
local tutorialLock = false
local hookedCloseFrames = {}

local function findCloseButton(frame: Frame): GuiButton?
	for _, desc in ipairs(frame:GetDescendants()) do
		if desc:IsA("GuiButton") and desc.Name == "Close" then
			return desc
		end
	end
	return nil
end

-- Every header puts the panel's own icon on a shared plate one ZIndex below it, so the
-- icon is the highest-ZIndex ImageLabel carrying an image (ButtonExit and friends are
-- ImageButtons and never match).
local function registerHeaderIcon(gui: Instance)
	local frame = gui:FindFirstChild("Frame")
	local header = frame and frame:FindFirstChild("Header")
	if not header then return end

	local best: ImageLabel? = nil
	for _, c in ipairs(header:GetChildren()) do
		if c:IsA("ImageLabel") and c.Image ~= "" and c.Name:lower() ~= "pattern" then
			if best == nil or c.ZIndex > (best :: ImageLabel).ZIndex then
				best = c
			end
		end
	end
	IconLife.Register(best)
end

-- Curated rather than blanket: these are the icons a player looks at all session.
local function decorateHud(hud: Instance)
	Decor.AddShine(GuiTree.Resolve(hud, CURRENCY_ICON_PATH))

	for _, railName in ipairs(ICON_RAILS) do
		local rail = hud:FindFirstChild(railName)
		if rail then
			for _, btn in ipairs(rail:GetChildren()) do
				if btn:IsA("GuiButton") then
					IconLife.Register(Hover.IconOf(btn))
				end
			end
		end
	end
	IconLife.Register(GuiTree.Resolve(hud, CURRENCY_ICON_PATH))
end

local function hookPanelGuis()
	local wanted: { [string]: boolean } = {}
	local hookedGuis: { [Instance]: boolean } = {}

	local function hookBoth(gui: Instance)
		if hookedGuis[gui] then return end
		hookedGuis[gui] = true
		Hover.HookAll(gui)
		Decor.HookAll(gui)
		registerHeaderIcon(gui)
	end

	-- Never disconnected: a ScreenGui re-created on respawn is a new instance and must
	-- be hooked again, or its buttons play the click sound without moving.
	playerGui.ChildAdded:Connect(function(child)
		if wanted[child.Name] then
			hookBoth(child)
		end
	end)

	for _, name in ipairs(HOOKED_GUIS) do
		wanted[name] = true
		local gui = playerGui:FindFirstChild(name)
		if gui then
			hookBoth(gui)
		end
	end
end

function UITweenController:PopIcon(icon: Instance?)
	if not icon then return end
	IconLife.Pop(icon)
end

function UITweenController:OpenFrame(frame: Frame)
	if not frame then return end
	if openFrame == frame then return end

	if not hookedCloseFrames[frame] then
		hookedCloseFrames[frame] = true
		local closeBtn = findCloseButton(frame)
		if closeBtn then
			closeBtn.MouseButton1Click:Connect(function()
				UITweenController:CloseFrame()
			end)
		end
	end

	-- Open before closing the outgoing frame: UIAnim drops the backdrop as soon as
	-- nothing is open.
	local previous = openFrame
	openFrame = frame

	UIAnim.Open(frame)

	if previous then
		UIAnim.Close(previous)
	end

	if SHOP_FRAMES[frame.Name] and SFXController then
		SFXController:Play("ShopOpenSfx")
	end
end

function UITweenController:CloseFrame(force)
	if not openFrame then return end
	if tutorialLock and not force then return end

	local frame = openFrame
	openFrame = nil

	if SFXController then SFXController:Play("CloseSfx") end

	UIAnim.Close(frame)
end

function UITweenController:SetTutorialLock(locked)
	tutorialLock = locked
end

function UITweenController:Init()
	SFXController = Loader.SFXController
end

function UITweenController:Start()
	local hud = playerGui:WaitForChild("HUD", 10)
	if not hud then warn("[UITweenController]: HUD not found") return end

	local leftButtons = hud:WaitForChild("LeftButtons", 10)

	-- Currencys deliberately stays: a player checks the balance while a shop is open.
	SideRails.Register(hud:FindFirstChild("TopButtons"), "up")
	SideRails.Register(leftButtons, "left")
	SideRails.Register(hud:FindFirstChild("ButtonDoubles"), "right")
	SideRails.Register(hud:FindFirstChild("Quests"), "right")
	SideRails.Register(hud:FindFirstChild("Boosts"), "right")

	-- Park before subscribing: the subscription fires immediately, and "nothing is open"
	-- means "show the rails".
	SideRails.PlayEntrance(hud)

	UIAnim.OnPanelsOpenChanged(function(open)
		if open then
			SideRails.Hide()
		else
			SideRails.Show()
		end
	end)

	Hover.HookAll(hud)
	Decor.HookAll(hud)
	decorateHud(hud)
	hookPanelGuis()
end

return UITweenController
