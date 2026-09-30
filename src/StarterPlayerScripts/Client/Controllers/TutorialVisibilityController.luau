--!strict
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer

local TutorialVisibilityController = {}

local Icon: any = nil

-- HUD frames hidden during the tutorial. This is EVERY clickable top-level HUD
-- element — a first-timer poking a random button mid-flow derails the script, so until
-- the reveal the only interactive thing on screen is what the tutorial points at.
-- Deliberately NOT hidden:
--   * TopButtons — the tutorial itself points at buttons up there;
--   * Currencys — the currency readout is info-only;
--   * Center — the tutorial's own panels live under it;
--   * OfflineText — NotificationController owns its visibility, so the reveal here
--     can't desync it.
local HUD_ELEMENT_NAMES = {
	"LeftButtons",
	"Boosts",
	"ButtonDoubles",
	"Quests",
}

local currentVisible = false
local connections: { RBXScriptConnection } = {}
local hudTargets: { GuiObject } = {}
local enforceConns: { [Instance]: RBXScriptConnection } = {}

local function applyIcons(visible: boolean)
	if not Icon then return end
	pcall(function()
		for _, icon in pairs(Icon.getIcons()) do
			pcall(function() icon:setEnabled(visible) end)
		end
	end)
end

local function clearEnforcement()
	for _, conn in pairs(enforceConns) do
		conn:Disconnect()
	end
	enforceConns = {}
end

-- Non-blocking: called on EVERY apply (see below), so it must never yield.
local function resolveHudTargets()
	hudTargets = {}
	local playerGui = LocalPlayer:FindFirstChild("PlayerGui")
	local hud = playerGui and playerGui:FindFirstChild("HUD")
	if not hud then return end
	for _, name in ipairs(HUD_ELEMENT_NAMES) do
		local inst = hud:FindFirstChild(name)
		if inst and inst:IsA("GuiObject") then
			table.insert(hudTargets, inst)
		end
	end
end

local function applyHudTargets(visible: boolean)
	-- Re-resolve on every apply: the HUD replicates in asynchronously (a one-shot
	-- resolve at Start could catch NOTHING on a slow join, leaving the reveal with
	-- stale/no targets), and it can be recreated on respawn.
	resolveHudTargets()
	clearEnforcement()
	for _, inst in ipairs(hudTargets) do
		if inst and inst.Parent then
			if not visible then
				pcall(function() inst.Visible = false end)
				enforceConns[inst] = inst:GetPropertyChangedSignal("Visible"):Connect(function()
					if inst.Visible then
						pcall(function() inst.Visible = false end)
					end
				end)
			else
				pcall(function() inst.Visible = true end)
			end
		end
	end
end

local function apply(visible: boolean)
	currentVisible = visible
	applyIcons(visible)
	applyHudTargets(visible)
end

local function applyFromAttribute()
	-- Visible once the tutorial is done, OR once TutorialHudRevealed goes true.
	-- TutorialController sets that flag when it hands the game over — at the end of a
	-- completed walk AND on every abort path (finishTutorial), so a player the tutorial
	-- gave up on doesn't spend the session with half the HUD pinned invisible.
	apply(LocalPlayer:GetAttribute("TutorialCompleted") == true
		or LocalPlayer:GetAttribute("TutorialHudRevealed") == true)
end

function TutorialVisibilityController:Init()
	local ok, mod = pcall(function()
		local packages = ReplicatedStorage:FindFirstChild("Packages")
		local topbar = packages and packages:FindFirstChild("TopbarPlus")
		return topbar and require(topbar)
	end)
	if ok then Icon = mod end
end

function TutorialVisibilityController:Start()
	apply(false)

	-- The HUD replicates in asynchronously and can be recreated on respawn —
	-- re-apply the CURRENT visibility whenever it (re)appears, so the reveal
	-- never targets a HUD that wasn't there yet when we first looked.
	task.spawn(function()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		connections[#connections + 1] = playerGui.ChildAdded:Connect(function(child)
			if child.Name == "HUD" then
				task.defer(apply, currentVisible)
			end
		end)
		local hud = playerGui:WaitForChild("HUD", 60)
		if hud then apply(currentVisible) end
	end)

	if Icon then
		pcall(function()
			connections[#connections + 1] = Icon.iconAdded:Connect(function(icon)
				pcall(function() icon:setEnabled(currentVisible) end)
			end)
		end)
	end

	connections[#connections + 1] =
		LocalPlayer:GetAttributeChangedSignal("TutorialCompleted"):Connect(applyFromAttribute)
	connections[#connections + 1] =
		LocalPlayer:GetAttributeChangedSignal("TutorialHudRevealed"):Connect(applyFromAttribute)

	task.spawn(function()
		local start = os.clock()
		while LocalPlayer:GetAttribute("TutorialCompleted") == nil do
			if os.clock() - start > 30 then
				-- Fail open: reveal UI so it's never permanently hidden.
				apply(true)
				return
			end
			task.wait(0.1)
		end
		applyFromAttribute()
	end)
end

return TutorialVisibilityController
