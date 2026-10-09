-- LoadingHandler (ReplicatedFirst)
-- Holds the loading screen until the join is genuinely usable, then reveals.
--
-- Milestones, each awaited event-driven (parked threads, no polling):
--   1. game.Loaded                          — instances replicated
--   2. ReplicatedStorage "ServerFrameworkReady" — services ignited (ServerLoader)
--   3. Player "DataLoaded"                  — profile + PlayerData mirror (DataManager)
-- A slow save fails CLOSED: it shows a status line rather than revealing a
-- dataless session. The only fail-open is the 90s failsafe, so a silently
-- unresolved milestone can never trap a player on the screen.

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

pcall(function() ReplicatedFirst:RemoveDefaultLoadingScreen() end)

local template = ReplicatedFirst:WaitForChild("Loading", 10)
if not template then
	-- No loading UI to show — mark "done" right away so anything gated on the loading
	-- screen (e.g. the first-visit tutorial) doesn't sit out its full fallback timeout.
	player:SetAttribute("LoadingRevealSeconds", time())
	player:SetAttribute("LoadingScreenDone", true)
	return
end

-- A sub-second flash reads as a glitch, so the happy path always waits this out.
-- Failure paths and the failsafe ignore it.
local MIN_SHOW_SECONDS = 3.0

local loadingGui = template:Clone()
loadingGui.Enabled = true
loadingGui.ResetOnSpawn = false
loadingGui.DisplayOrder = 1000
loadingGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
loadingGui.Parent = playerGui
local shownAt = os.clock()

-- The blurred world is the background, so drop any Backdrop the template carries.
do
	local existingBackdrop = loadingGui:FindFirstChild("Backdrop")
	if existingBackdrop then existingBackdrop:Destroy() end
end

-- Preload instances, not content-id strings, and never gate on it.
task.spawn(function()
	pcall(function() ContentProvider:PreloadAsync({ loadingGui }) end)
end)

local blur = Instance.new("BlurEffect")
blur.Name = "LoadingBlur"
blur.Size = 0
blur.Parent = Lighting
pcall(function()
	TweenService:Create(blur, TweenInfo.new(1), { Size = 18 }):Play()
end)

-- A slow, high orbit over the lobby tank, falling back to a sky-aim until the
-- lobby streams in. At reveal the camera is handed back as Custom and
-- LobbyCameraController glides it down from wherever the orbit left it.
local DRIFT_FOCUS_AHEAD = 26
local DRIFT_RADIUS = 70
local DRIFT_HEIGHT = 32
local DRIFT_START_YAW = math.rad(-35)
local DRIFT_YAW_SPEED = math.rad(3)

local loadingDone = false
task.spawn(function()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	cam.CameraType = Enum.CameraType.Scriptable

	local skyDir = Vector3.new(0, 0.9, -0.45).Unit
	local startedAt = os.clock()

	while not loadingDone do
		local cur = Workspace.CurrentCamera
		if cur then
			cur.CameraType = Enum.CameraType.Scriptable
			local lobby = Workspace:FindFirstChild("Lobby")
			local view = lobby and lobby:FindFirstChild("CameraView")
			if view and view:IsA("BasePart") then
				local focus = view.Position + view.CFrame.LookVector * DRIFT_FOCUS_AHEAD
				local yaw = DRIFT_START_YAW + (os.clock() - startedAt) * DRIFT_YAW_SPEED
				local back = -view.CFrame.LookVector * Vector3.new(1, 0, 1)
				local away = CFrame.Angles(0, yaw, 0) * (if back.Magnitude > 0 then back.Unit else Vector3.zAxis)
				cur.CFrame = CFrame.lookAt(focus + away * DRIFT_RADIUS + Vector3.yAxis * DRIFT_HEIGHT, focus)
			else
				local pos = cur.CFrame.Position
				cur.CFrame = CFrame.lookAt(pos, pos + skyDir)
			end
		end
		RunService.RenderStepped:Wait()
	end
end)

-- Keep every other PlayerGui ScreenGui (HUD, shops, etc.) hidden until we're done —
-- StarterGui clones its ScreenGuis into PlayerGui as soon as the character/gui is
-- ready, which can land mid-loading-screen and flash the HUD through.
local hiddenGuis: { ScreenGui } = {}

local function hideIfOther(inst: Instance)
	if inst == loadingGui then return end
	if inst:IsA("ScreenGui") and inst.Enabled then
		inst.Enabled = false
		table.insert(hiddenGuis, inst)
	end
end

for _, child in ipairs(playerGui:GetChildren()) do
	hideIfOther(child)
end
local guiAddedConn = playerGui.ChildAdded:Connect(hideIfOther)

local function revealHiddenGuis()
	guiAddedConn:Disconnect()
	for _, gui in ipairs(hiddenGuis) do
		if gui.Parent then gui.Enabled = true end
	end
end

local bar = loadingGui:FindFirstChild("Bar")
local barFill = bar and bar:FindFirstChild("BarItself")
local loadingText = loadingGui:FindFirstChild("Loading")
local tipsLabel = loadingGui:FindFirstChild("Tips")

if barFill and barFill:IsA("GuiObject") then
	local y = barFill.Size.Y
	barFill.Size = UDim2.new(0, 0, y.Scale, y.Offset)
end

-- The logo sways so the screen never reads as hung while the bar sits between
-- milestones. Rotation rather than a UIScale pulse: GFX is under a
-- UIAspectRatioConstraint, so anything touching Size fights the constraint every
-- frame. Seeded at -SWAY so the rock is symmetrical about upright.
do
	local gfx = loadingGui:FindFirstChild("GFX")
	if gfx and gfx:IsA("GuiObject") then
		local SWAY = 3.5   -- degrees either side of upright
		local SWEEP = 1.6  -- seconds for one -SWAY -> +SWAY pass (3.2s round trip)

		gfx.Rotation = -SWAY
		pcall(function()
			TweenService:Create(
				gfx,
				TweenInfo.new(SWEEP, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ Rotation = SWAY }
			):Play()
		end)
	end
end

-- Pop in, breathe while waiting, punch out on reveal. A UIScale leaves Size alone, so
-- the aspect constraint has nothing to fight.
local LOGO_POP_FROM = 0.6
local LOGO_BREATHE = 1.04
local LOGO_EXIT = 1.18
local logoScale: UIScale? = nil
do
	local gfx = loadingGui:FindFirstChild("GFX")
	if gfx and gfx:IsA("ImageLabel") then
		local scale = Instance.new("UIScale")
		scale.Scale = LOGO_POP_FROM
		scale.Parent = gfx
		logoScale = scale
		gfx.ImageTransparency = 1
		pcall(function()
			TweenService:Create(gfx, TweenInfo.new(0.35), { ImageTransparency = 0 }):Play()
			local pop = TweenService:Create(scale, TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
			pop.Completed:Connect(function(state)
				if state == Enum.PlaybackState.Completed then
					TweenService:Create(
						scale,
						TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
						{ Scale = LOGO_BREATHE }
					):Play()
				end
			end)
			pop:Play()
		end)
	end
end

-- `stuckMessage` overrides the tip rotation so a stalled stage explains itself
-- instead of showing trivia over a frozen bar.
local stuckMessage: string? = nil

local TIPS = {
	"Check the wind arrow before every shot. It bends the shell the whole way.",
	"A crater is cover, a trench and a trap. Dig deliberately.",
	"Steeper angles fly higher and land softer. Flatter angles arrive faster.",
	"Fuel is per turn. Spend it to get out of a rival's line, not just to get closer.",
	"A blast hurts most at its centre. Near misses still count.",
	"Bubble Trouble floats on the wind. Let it drift into a rival.",
	"Hit a tank directly for the most damage. Every weapon rewards a perfect shot.",
	"Low on health? Put a hill between you and your enemies.",
}
do
	local i = 0
	local function nextTip()
		i += 1
		if i > #TIPS then i = 1 end
		if tipsLabel and tipsLabel:IsA("TextLabel") then
			tipsLabel.Text = stuckMessage or TIPS[i]
		end
	end
	nextTip()
	task.spawn(function()
		while loadingGui.Parent do
			task.wait(2.5)
			nextTip()
		end
	end)
end

-- Each stage owns a [base, cap] band. While a stage is in flight the fill creeps
-- asymptotically toward its cap, so the bar always moves without ever lying or
-- going backwards.
local stageBase = 0
local stageCap = 0.25
local stageAt = os.clock()
local shownProgress = 0
local progressLoopActive = true

local function setStage(base: number, cap: number)
	stageBase = math.max(stageBase, base)
	stageCap = cap
	stageAt = os.clock()
end

task.spawn(function()
	while progressLoopActive do
		local elapsed = os.clock() - stageAt
		local creep = 1 - math.exp(-elapsed / 3) -- asymptotic: fast at first, never arrives
		local target = stageBase + (stageCap - stageBase) * 0.9 * creep
		if target > shownProgress then shownProgress = target end
		if barFill and barFill:IsA("GuiObject") then
			local y = barFill.Size.Y
			barFill.Size = UDim2.new(shownProgress, 0, y.Scale, y.Offset)
		end
		if loadingText and loadingText:IsA("TextLabel") then
			loadingText.Text = ("Loading %d%%"):format(math.floor(shownProgress * 100))
		end
		RunService.RenderStepped:Wait()
	end
end)

local function finishProgressBar()
	progressLoopActive = false
	if barFill and barFill:IsA("GuiObject") then
		local y = barFill.Size.Y
		pcall(function()
			TweenService:Create(barFill, TweenInfo.new(0.35), {
				Size = UDim2.new(1, 0, y.Scale, y.Offset),
			}):Play()
		end)
	end
	if loadingText and loadingText:IsA("TextLabel") then
		loadingText.Text = "Loading 100%"
	end
end

-- Attribute and instance replication have no cross-channel ordering guarantee,
-- so every milestone is checked independently.
local function waitAttr(attr: string, pred: (any) -> boolean)
	while true do
		local v = player:GetAttribute(attr)
		if pred(v) then return v end
		player:GetAttributeChangedSignal(attr):Wait()
	end
end

local sideThreads: { thread } = {}
local function sideThread(fn: () -> ())
	table.insert(sideThreads, task.spawn(fn))
end

-- Idempotent: reached by the normal path or by the failsafe.
local revealed = false
local function reveal()
	if revealed then return end
	revealed = true

	for _, t in ipairs(sideThreads) do
		pcall(task.cancel, t)
	end

	finishProgressBar()

	-- Reveal the real UI and start fading everything out together, right now.
	revealHiddenGuis()

	-- Stop the orbit and hand the camera back; LobbyCameraController takes it from Custom.
	loadingDone = true
	do
		local cam = Workspace.CurrentCamera
		if cam then
			cam.CameraType = Enum.CameraType.Custom
		end
	end

	local FADE_OUT_TIME = 0.4
	pcall(function()
		TweenService:Create(blur, TweenInfo.new(FADE_OUT_TIME), { Size = 0 }):Play()
		if logoScale then
			TweenService:Create(logoScale, TweenInfo.new(FADE_OUT_TIME, Enum.EasingStyle.Quad), { Scale = LOGO_EXIT }):Play()
		end
	end)
	for _, d in ipairs(loadingGui:GetDescendants()) do
		if d:IsA("GuiObject") then
			pcall(function() TweenService:Create(d, TweenInfo.new(FADE_OUT_TIME), { BackgroundTransparency = 1 }):Play() end)
		end
		if d:IsA("ImageLabel") or d:IsA("ImageButton") then
			pcall(function() TweenService:Create(d, TweenInfo.new(FADE_OUT_TIME), { ImageTransparency = 1 }):Play() end)
		end
		if d:IsA("TextLabel") or d:IsA("TextButton") then
			pcall(function() TweenService:Create(d, TweenInfo.new(FADE_OUT_TIME), { TextTransparency = 1 }):Play() end)
		end
	end
	task.wait(FADE_OUT_TIME + 0.1)
	blur:Destroy()
	loadingGui:Destroy()

	-- The loading screen has fully handed off. `LoadingRevealSeconds` (client-local,
	-- read by JoinTelemetryController -> server join funnel) records how long the
	-- join FELT; `LoadingScreenDone` gates flows like the first-visit tutorial.
	player:SetAttribute("LoadingRevealSeconds", time())
	player:SetAttribute("LoadingScreenDone", true)
end

-- Absolute failsafe: if some milestone silently never resolves, don't trap the
-- player on the screen forever.
local FAILSAFE_SECONDS = 45
task.delay(FAILSAFE_SECONDS, function()
	if not revealed then
		warn(("[LoadingHandler] %ds failsafe hit — revealing without full readiness.")
			:format(FAILSAFE_SECONDS))
		reveal()
	end
end)

task.spawn(function()
	setStage(0, 0.2)
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end

	-- ServerLoader sets this once every service has Init'd, so controllers and
	-- their packets are live from here on.
	setStage(0.2, 0.45)
	sideThread(function()
		task.wait(20)
		if not ReplicatedStorage:GetAttribute("ServerFrameworkReady") then
			stuckMessage = "Waking the server up — hang tight..."
		end
	end)
	while not ReplicatedStorage:GetAttribute("ServerFrameworkReady") do
		ReplicatedStorage:GetAttributeChangedSignal("ServerFrameworkReady"):Wait()
	end
	stuckMessage = nil

	-- DataManager always resolves this attribute (true, or false right before it
	-- kicks), so the wait is unbounded but safe. Fail closed: a slow save gets a
	-- status line, never a dataless reveal.
	setStage(0.45, 0.75)
	sideThread(function()
		task.wait(20)
		if player:GetAttribute("DataLoaded") == nil then
			stuckMessage = "Still loading your save — hang tight..."
		end
	end)
	waitAttr("DataLoaded", function(v) return v ~= nil end)
	if player:GetAttribute("DataLoaded") ~= true then
		-- DataManager is kicking us; the kick dialog takes over from here.
		stuckMessage = "Couldn't load your save — please rejoin."
		return
	end
	stuckMessage = nil

	setStage(0.75, 1)

	-- Everything's ready, but don't blink the screen away.
	local remaining = MIN_SHOW_SECONDS - (os.clock() - shownAt)
	if remaining > 0 then
		task.wait(remaining)
	end

	reveal()
end)
