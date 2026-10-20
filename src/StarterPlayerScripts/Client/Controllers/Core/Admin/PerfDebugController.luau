--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")

local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local player = Players.LocalPlayer

local PerfDebugController = {}

local log = Log.new("PerfDebugController")

local TOGGLE_KEY = Enum.KeyCode.F8

type Changed = { Instance }

local FX_CLASSES = { "ParticleEmitter", "Trail", "Beam", "Fire", "Smoke", "Sparkles" }

local function disableEnabled(root: Instance, classes: { string }): Changed
	local changed: Changed = {}
	for _, d in ipairs(root:GetDescendants()) do
		for _, cls in ipairs(classes) do
			if d:IsA(cls) and (d :: any).Enabled == true then
				(d :: any).Enabled = false
				table.insert(changed, d)
				break
			end
		end
	end
	return changed
end

local function restoreEnabled(changed: Changed)
	for _, d in ipairs(changed) do
		if d.Parent then (d :: any).Enabled = true end
	end
end

type Toggle = { label: string, on: () -> (), off: () -> (), active: boolean, button: TextButton? }

local fxChanged: Changed = {}
local billboardChanged: Changed = {}
local viewportChanged: { ViewportFrame } = {}
local postFxChanged: Changed = {}
local worldHidden: { BasePart } = {}
local humFrozen: { { any } } = {} -- {humanoid, prevEvaluateStateMachine}
local uiHidden: { ScreenGui } = {}
local hudHidden: { ScreenGui } = {}
local OVERLAY_NAME = "PerfDebugOverlay"

local function playerGui(): Instance?
	return player:FindFirstChild("PlayerGui")
end

local toggles: { Toggle } = {
	{
		label = "UI · HUD", active = false,
		on = function()
			hudHidden = {}
			local pg = playerGui()
			local hud = pg and pg:FindFirstChild("HUD")
			if hud and hud:IsA("ScreenGui") and hud.Enabled then
				hud.Enabled = false
				table.insert(hudHidden, hud)
			end
		end,
		off = function()
			for _, g in ipairs(hudHidden) do if g.Parent then g.Enabled = true end end
			hudHidden = {}
		end,
	},
	{
		label = "UI · all ScreenGuis", active = false,
		on = function()
			uiHidden = {}
			local pg = playerGui()
			if not pg then return end
			for _, d in ipairs(pg:GetChildren()) do
				if d:IsA("ScreenGui") and d.Enabled and d.Name ~= OVERLAY_NAME then
					d.Enabled = false
					table.insert(uiHidden, d)
				end
			end
		end,
		off = function()
			for _, g in ipairs(uiHidden) do if g.Parent then g.Enabled = true end end
			uiHidden = {}
		end,
	},
	{
		label = "Humanoids · freeze", active = false,
		on = function()
			humFrozen = {}
			for _, d in ipairs(Workspace:GetDescendants()) do
				if d:IsA("Humanoid") then
					table.insert(humFrozen, { d, d.EvaluateStateMachine })
					d.EvaluateStateMachine = false
				end
			end
		end,
		off = function()
			for _, e in ipairs(humFrozen) do
				local h = e[1]
				if h.Parent then h.EvaluateStateMachine = e[2] end
			end
			humFrozen = {}
		end,
	},
	{
		label = "Particles / FX", active = false,
		on = function() fxChanged = disableEnabled(Workspace, FX_CLASSES) end,
		off = function() restoreEnabled(fxChanged) fxChanged = {} end,
	},
	{
		label = "Billboards", active = false,
		on = function() billboardChanged = disableEnabled(Workspace, { "BillboardGui" }) end,
		off = function() restoreEnabled(billboardChanged) billboardChanged = {} end,
	},
	{
		label = "Viewports", active = false,
		on = function()
			viewportChanged = {}
			local pg = player:FindFirstChild("PlayerGui")
			if not pg then return end
			for _, d in ipairs(pg:GetDescendants()) do
				if d:IsA("ViewportFrame") and d.Visible then
					d.Visible = false
					table.insert(viewportChanged, d)
				end
			end
		end,
		off = function()
			for _, vp in ipairs(viewportChanged) do if vp.Parent then vp.Visible = true end end
			viewportChanged = {}
		end,
	},
	{
		label = "Shadows", active = false,
		on = function() Lighting.GlobalShadows = false end,
		off = function() Lighting.GlobalShadows = true end,
	},
	{
		label = "Post FX", active = false,
		on = function()
			-- Only PostEffect classes expose .Enabled. Atmosphere/Clouds don't (reading it
			-- errors), so they're intentionally left out of this profiling toggle.
			postFxChanged = disableEnabled(Lighting, {
				"BloomEffect", "BlurEffect", "DepthOfFieldEffect", "ColorCorrectionEffect", "SunRaysEffect",
			})
		end,
		off = function() restoreEnabled(postFxChanged) postFxChanged = {} end,
	},
	{
		-- If ms plummets with the world hidden the client is render-bound; if it barely moves, CPU-bound.
		label = "Hide world (GPU test)", active = false,
		on = function()
			worldHidden = {}
			local char = player.Character
			for _, d in ipairs(Workspace:GetDescendants()) do
				if d:IsA("BasePart") and d.LocalTransparencyModifier < 1
					and not (char and d:IsDescendantOf(char)) then
					d.LocalTransparencyModifier = 1
					table.insert(worldHidden, d)
				end
			end
		end,
		off = function()
			for _, p in ipairs(worldHidden) do if p.Parent then p.LocalTransparencyModifier = 0 end end
			worldHidden = {}
		end,
	},
}

type Action = { label: string, run: () -> string }

local actions: { Action } = {
	{
		label = "⨯ Delete Humanoids (non-player)",
		run = function()
			local char = player.Character
			local n = 0
			for _, d in ipairs(Workspace:GetDescendants()) do
				if d:IsA("Humanoid") and not (char and d:IsDescendantOf(char)) then
					d:Destroy() n += 1
				end
			end
			return "deleted " .. n .. " humanoids"
		end,
	},
	{
		label = "⨯ Delete all UI",
		run = function()
			local pg = playerGui()
			if not pg then return "no PlayerGui" end
			local n = 0
			for _, d in ipairs(pg:GetChildren()) do
				if d:IsA("ScreenGui") and d.Name ~= OVERLAY_NAME then d:Destroy() n += 1 end
			end
			return "deleted " .. n .. " ScreenGuis"
		end,
	},
}

local sampleConn: RBXScriptConnection? = nil
local accum = 0
local frames = 0
local worst = 0
local sinceUpdate = 0
local avgMs, maxMs, fps = 0, 0, 0

local gui: ScreenGui? = nil
local statLabel: TextLabel? = nil
local visible = false

local BG = Color3.fromRGB(20, 22, 28)
local ON_COLOR = Color3.fromRGB(196, 64, 64)   -- red = subsystem currently DISABLED
local OFF_COLOR = Color3.fromRGB(46, 50, 60)   -- neutral = running normally

local function styleButton(btn: TextButton, t: Toggle)
	btn.BackgroundColor3 = t.active and ON_COLOR or OFF_COLOR
	btn.Text = (t.active and "☒  " or "☐  ") .. t.label .. (t.active and "  (off)" or "")
end

local function applyToggle(t: Toggle)
	t.active = not t.active
	local fn = t.active and t.on or t.off
	local ok, err = pcall(fn)
	if not ok then
		log:Error("perf toggle '%s' threw: %s; it stays as it was", t.label, tostring(err))
		t.active = not t.active
	end
	if t.button then styleButton(t.button, t) end
end

local function buildGui()
	if gui then return end
	local screen = Instance.new("ScreenGui")
	screen.Name = "PerfDebugOverlay"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.DisplayOrder = 9999
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.Enabled = false

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0, 0)
	panel.Position = UDim2.new(0, 12, 0, 12)
	panel.Size = UDim2.new(0, 236, 0, 0)
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.BackgroundColor3 = BG
	panel.BackgroundTransparency = 0.1
	panel.BorderSizePixel = 0
	panel.Parent = screen
	local corner = Instance.new("UICorner") corner.CornerRadius = UDim.new(0, 8) corner.Parent = panel
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8) pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 8) pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = panel
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 4)
	list.Parent = panel

	local title = Instance.new("TextLabel")
	title.LayoutOrder = 0
	title.Size = UDim2.new(1, 0, 0, 18)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextSize = 13
	title.TextColor3 = Color3.fromRGB(120, 200, 255)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "PERF DEBUG  (F8)"
	title.Parent = panel

	local stat = Instance.new("TextLabel")
	stat.Name = "Stats"
	stat.LayoutOrder = 1
	stat.Size = UDim2.new(1, 0, 0, 48)
	stat.BackgroundColor3 = Color3.fromRGB(12, 13, 16)
	stat.BackgroundTransparency = 0.3
	stat.Font = Enum.Font.Code
	stat.TextSize = 13
	stat.TextColor3 = Color3.fromRGB(235, 235, 235)
	stat.TextXAlignment = Enum.TextXAlignment.Left
	stat.TextYAlignment = Enum.TextYAlignment.Center
	stat.Text = "…"
	local statCorner = Instance.new("UICorner") statCorner.CornerRadius = UDim.new(0, 6) statCorner.Parent = stat
	local statPad = Instance.new("UIPadding") statPad.PaddingLeft = UDim.new(0, 6) statPad.Parent = stat
	stat.Parent = panel
	statLabel = stat

	local hint = Instance.new("TextLabel")
	hint.LayoutOrder = 2
	hint.Size = UDim2.new(1, 0, 0, 14)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.Gotham
	hint.TextSize = 10
	hint.TextColor3 = Color3.fromRGB(140, 145, 155)
	hint.TextXAlignment = Enum.TextXAlignment.Left
	hint.Text = "toggle a row off → watch ms drop"
	hint.Parent = panel

	for i, t in ipairs(toggles) do
		local btn = Instance.new("TextButton")
		btn.LayoutOrder = 2 + i
		btn.Size = UDim2.new(1, 0, 0, 26)
		btn.AutoButtonColor = true
		btn.BorderSizePixel = 0
		btn.Font = Enum.Font.GothamMedium
		btn.TextSize = 12
		btn.TextColor3 = Color3.fromRGB(240, 240, 240)
		btn.TextXAlignment = Enum.TextXAlignment.Left
		local bc = Instance.new("UICorner") bc.CornerRadius = UDim.new(0, 6) bc.Parent = btn
		local bp = Instance.new("UIPadding") bp.PaddingLeft = UDim.new(0, 8) bp.Parent = btn
		t.button = btn
		styleButton(btn, t)
		btn.Activated:Connect(function() applyToggle(t) end)
		btn.Parent = panel
	end

	local actionStatus: TextLabel? = nil
	for i, a in ipairs(actions) do
		local btn = Instance.new("TextButton")
		btn.LayoutOrder = 100 + i
		btn.Size = UDim2.new(1, 0, 0, 24)
		btn.AutoButtonColor = true
		btn.BorderSizePixel = 0
		btn.BackgroundColor3 = Color3.fromRGB(120, 40, 40)
		btn.Font = Enum.Font.GothamMedium
		btn.TextSize = 12
		btn.TextColor3 = Color3.fromRGB(255, 230, 230)
		btn.TextXAlignment = Enum.TextXAlignment.Left
		btn.Text = a.label
		local bc = Instance.new("UICorner") bc.CornerRadius = UDim.new(0, 6) bc.Parent = btn
		local bp = Instance.new("UIPadding") bp.PaddingLeft = UDim.new(0, 8) bp.Parent = btn
		btn.Activated:Connect(function()
			local ok, res = pcall(a.run)
			if actionStatus then actionStatus.Text = ok and ("✓ " .. tostring(res)) or ("err: " .. tostring(res)) end
		end)
		btn.Parent = panel
	end

	local status = Instance.new("TextLabel")
	status.LayoutOrder = 200
	status.Size = UDim2.new(1, 0, 0, 14)
	status.BackgroundTransparency = 1
	status.Font = Enum.Font.Code
	status.TextSize = 11
	status.TextColor3 = Color3.fromRGB(150, 220, 150)
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.Text = ""
	status.Parent = panel
	actionStatus = status

	screen.Parent = player:WaitForChild("PlayerGui")
	gui = screen
end

local function updateStats()
	if not statLabel then return end
	statLabel.Text = string.format("FPS %3d   avg %5.2f ms\nworst %5.2f ms", fps, avgMs, maxMs)
end

local function startSampling()
	if sampleConn then return end
	accum, frames, worst, sinceUpdate = 0, 0, 0, 0
	sampleConn = RunService.RenderStepped:Connect(function(dt)
		accum += dt
		frames += 1
		if dt > worst then worst = dt end
		sinceUpdate += dt
		if sinceUpdate >= 0.25 then
			avgMs = (accum / frames) * 1000
			maxMs = worst * 1000
			fps = math.floor(frames / accum + 0.5)
			accum, frames, worst, sinceUpdate = 0, 0, 0, 0
			updateStats()
		end
	end)
end

local function stopSampling()
	if sampleConn then sampleConn:Disconnect() sampleConn = nil end
end

local function setVisible(v: boolean)
	visible = v
	buildGui()
	if gui then gui.Enabled = v end
	if v then startSampling() else stopSampling() end
end

function PerfDebugController:Init() end

function PerfDebugController:Start()
	if not RunService:IsStudio() then return end

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then return end
		if input.KeyCode == TOGGLE_KEY then
			setVisible(not visible)
		end
	end)
end

return PerfDebugController
