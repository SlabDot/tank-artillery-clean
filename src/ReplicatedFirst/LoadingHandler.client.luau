-- Holds the loading screen until the join is usable: game loaded, server framework ready, profile loaded and
-- the lobby HUD art preloaded (in a match: the arena drawn and the match screens' art). A slow server or save fails
-- closed with a status line asking for a rejoin, never a reveal onto unbound screens; only the arena and art waits
-- give up and open anyway.

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

pcall(function() ReplicatedFirst:RemoveDefaultLoadingScreen() end)
-- The game has no Roblox tools: the backpack hotbar (and its ` key) only gets in the way.
pcall(function() StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false) end)

local template = ReplicatedFirst:WaitForChild("Loading", 10)
if not template then
	-- No loading UI to show — mark "done" right away so anything gated on the loading
	-- screen (e.g. the first-visit tutorial) doesn't sit out its full fallback timeout.
	player:SetAttribute("LoadingRevealSeconds", time())
	player:SetAttribute("LoadingScreenDone", true)
	return
end

-- Long enough for the logo and a tip to land; failure paths and the failsafe ignore it.
local MIN_SHOW_SECONDS = 3.0
-- Arriving by teleport (to a match, or back to a lobby) the player already sat through the doors on the way, so the
-- screen they teleported with stays up and the doors open as soon as the join is usable: no second loading show.
local ARRIVE_MIN_SECONDS = 0.4
-- The logo, bar and tip wait this long at most for their own images before animating in over the shut doors.
local ART_WAIT_SECONDS = 3
-- Only what shows as the doors open is preloaded (about 47 images). The other ScreenGuis load when first opened,
-- and the lobby itself loads behind the doors as the camera orbits it.
local REVEAL_GUIS = { LobbyHud = true, LobbyParty = true }
-- Full-screen match covers, shown only while staged: joining a match server, the doors open straight onto the
-- Versus splash rather than flashing the bare arena before it.
local COVER_GUIS = { MatchTransition = true, MatchVersus = true, MatchDeathmatch = true }
-- The reveal waits this long at most for them.
local ASSET_WAIT_SECONDS = 4
-- The lobby world's meshes and textures load from the moment the game has loaded, alongside the server and save
-- waits, so the doors open on a finished lobby rather than one popping in; the reveal waits this long at most for it.
local LOBBY_WAIT_SECONDS = 8
-- Past this, once the save has loaded, a TAP TO SKIP line lets the player open the doors without waiting out the art.
local SKIP_AFTER_SECONDS = 8
local SKIP_FADE_SECONDS = 0.3
local SKIP_TEXT = { Touch = "TAP TO SKIP", Gamepad = "PRESS A TO SKIP" }
local SKIP_TEXT_DEFAULT = "CLICK TO SKIP"
-- Joining a match server, the screen stays up until ArenaController has drawn the arena (its ground, scenery and
-- tanks loaded), at most this long, then loads the match screens' art: no bare sky or half-drawn HUD on arrival.
local MATCH_SERVER_ATTRIBUTE = "MatchServer"
local ARENA_DRAWN_ATTRIBUTE = "ArenaDrawn"
local ARENA_WAIT_SECONDS = 20
local ARENA_STUCK_SECONDS = 8
-- A new player (no XP yet) is sent into their first match on the lobby server a moment after their save loads, so
-- the screen waits this long for InMatch and then for the arena too, rather than opening onto the empty lobby.
local IN_MATCH_ATTRIBUTE = "InMatch"
local FIRST_MATCH_WAIT_SECONDS = 3
-- ClientLoader sets this once every controller is loaded; opening before it shows screens nothing has bound.
local CLIENT_READY_ATTRIBUTE = "ClientFrameworkReady"
local STAGE_ATTRIBUTE = "LoadingStage"
local STAGE_TIMES_ATTRIBUTE = "LoadingStageTimes"
-- LobbyReveal plays the first match's starter rolls and their YOU GOT 5 WEAPONS! cards moments after the doors open.
local MATCH_GUIS =
	{ MatchHud = true, MatchVersus = true, MatchMapTitle = true, MatchWeaponRoll = true, LobbyReveal = true }
-- The match's weapon roll and the first match's starter rolls spin through every weapon's icon, set by code, so the
-- icons are fetched too: no blank tiles flicking past. Every account holds the starter weapons, so their models,
-- effects and sounds are fetched as well: no first shot waiting on its shell.

local function weaponIcons(): { string }
	local icons = {}
	pcall(function()
		local shared = ReplicatedStorage:WaitForChild("Shared")
		local ImagesConfig = require(shared.Config.Ui.ImagesConfig)
		local WeaponConfig = require(shared.Config.Weapons.WeaponConfig)
		local IconArt = require(shared.Util.Ui.IconArt)
		local seen = {}
		for _, weaponId in WeaponConfig.Order do
			local image = IconArt.Image(ImagesConfig.Weapon(weaponId))
			if image ~= "" and not seen[image] then
				seen[image] = true
				table.insert(icons, image)
			end
		end
	end)
	return icons
end

local function starterWeaponArt(): { Instance }
	local art = {}
	pcall(function()
		local shared = ReplicatedStorage:WaitForChild("Shared")
		local CrateConfig = require(shared.Config.Economy.CrateConfig)
		local WeaponArt = require(shared.Util.Match.WeaponArt)
		for _, weaponId in CrateConfig.Starter.weapons do
			for _, item in WeaponArt.List(weaponId) do
				table.insert(art, item)
			end
		end
	end)
	return art
end
local TIP_SECONDS = 4.5
local TIP_FADE_SECONDS = 0.25
local TIP_RISE = UDim2.fromScale(0, 0.012)
local RAYS_TURN_SECONDS = 40
local RAYS_FADE_SECONDS = 0.8
local TANK_ROCK_DEGREES = 2.5
local TANK_ROCK_SPEED = 9
local TANK_HOP_SECONDS = 0.35
local TANK_HOP = 0.45
local STAGE_POP = 1.15
local ENTER_FROM = UDim2.fromScale(0, 0.18)
local ENTER_SECONDS = 0.55
local ENTER_STAGGER = 0.08
local LOGO_DROP_FROM = 1.6
local LOGO_DROP_SECONDS = 0.7
local READY_HOLD_SECONDS = 0.45
local CONTENT_OUT_SECONDS = 0.3
local CONTENT_OUT_SCALE = 1.08
-- The doors open like the match transition's (TransitionConfig.Seconds, ScreenWipe).
local DOORS_OPEN_SECONDS = 0.85
-- The lobby HUD and tank start their entrances this far into the doors opening, so they arrive as the lobby shows.
local HUD_DELAY_SECONDS = 0.2
local LEFT_OPEN = UDim2.fromScale(0, 0)
local RIGHT_OPEN = UDim2.fromScale(1, 0)

local loadingGui = template:Clone()
loadingGui.Enabled = true
loadingGui.ResetOnSpawn = false
loadingGui.DisplayOrder = 1000
loadingGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
loadingGui.Parent = playerGui
local shownAt = os.clock()
local arrivingGui: ScreenGui? = nil
pcall(function()
	local gui = TeleportService:GetArrivingTeleportGui()
	if gui and gui:IsA("ScreenGui") then
		gui.DisplayOrder = loadingGui.DisplayOrder + 1
		gui.Parent = playerGui
		arrivingGui = gui
	end
end)

local function find(name: string): Instance?
	return loadingGui:FindFirstChild(name, true)
end

local content = find("content")
local leftDoor = find("left_door")
local rightDoor = find("right_door")
local rays = find("rays")
local gfx = find("GFX")
local bar = find("Bar")
local barFill = bar and bar:FindFirstChild("BarItself")
local tank = bar and bar:FindFirstChild("Tank")
local loadingText = find("Loading")
local tipsLabel = find("Tips")
local skipLabel = find("skip")

local function tween(target: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?)
	pcall(function()
		local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
		TweenService:Create(target, info, props):Play()
	end)
end

-- Parks the caller until the assets under `instances` (instances or content ids) have loaded, or `seconds` pass,
-- whichever is first.
local function preloadWithin(instances: { any }, seconds: number)
	local thread = coroutine.running()
	local resumed = false
	local function finish()
		if not resumed then
			resumed = true
			task.spawn(thread)
		end
	end
	task.spawn(function()
		pcall(function() ContentProvider:PreloadAsync(instances) end)
		finish()
	end)
	task.delay(seconds, finish)
	coroutine.yield()
end

-- The shut doors cover the screen; the blur only shows as they open, easing into the lobby.
local blur = Instance.new("BlurEffect")
blur.Name = "LoadingBlur"
blur.Size = 18
blur.Parent = Lighting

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
-- The screens the doors open on start loading their art as soon as they arrive, alongside the server and save waits.
local revealFound: { Instance } = {}
local revealCount = 0
for _ in REVEAL_GUIS do
	revealCount += 1
end
local revealArtLoaded = false

local function hideIfOther(inst: Instance)
	if inst == loadingGui then return end
	if inst:IsA("ScreenGui") and inst.Enabled then
		inst.Enabled = false
		table.insert(hiddenGuis, inst)
		if REVEAL_GUIS[inst.Name] then
			table.insert(revealFound, inst)
			if #revealFound == revealCount then
				task.spawn(function()
					pcall(function() ContentProvider:PreloadAsync(revealFound) end)
					revealArtLoaded = true
				end)
			end
		end
	end
end

for _, child in ipairs(playerGui:GetChildren()) do
	hideIfOther(child)
end
local guiAddedConn = playerGui.ChildAdded:Connect(hideIfOther)

local function revealCoverGuis()
	for _, gui in ipairs(hiddenGuis) do
		if gui.Parent and COVER_GUIS[gui.Name] then
			gui.Enabled = true
		end
	end
end

local function revealHiddenGuis()
	guiAddedConn:Disconnect()
	for _, gui in ipairs(hiddenGuis) do
		if gui.Parent then gui.Enabled = true end
	end
end

local function playSound(name: string)
	pcall(function()
		require(ReplicatedStorage.Shared.Util.Ui.Sfx).Play(name)
	end)
end

if barFill and barFill:IsA("GuiObject") then
	local y = barFill.Size.Y
	barFill.Size = UDim2.new(0, 0, y.Scale, y.Offset)
end

-- `stuckMessage` overrides the tip rotation so a stalled stage explains itself
-- instead of showing trivia over a frozen bar.
local stuckMessage: string? = nil

local TIP_PREFIX = '<font color="#FFD23F">TIP</font>   '
local TIPS = {
	"Check the wind arrow before every shot. It bends the shell the whole way.",
	"A crater is cover, a trench and a trap. Dig deliberately.",
	"Steeper angles fly higher and land softer. Flatter angles arrive faster.",
	"Fuel is per turn. Spend it to get out of a rival's line, not just to get closer.",
	"A blast hurts most at its centre. Near misses still count.",
	"Bubble Trouble floats on the wind. Let it drift into a rival.",
	"Hit a tank directly for the most damage. Every weapon rewards a perfect shot.",
	"Low on health? Put a hill between you and your enemies.",
	"Armor soaks up damage before health does. Break it first, then go for the finish.",
	"Donut Dash rolls after it lands, and hits harder going downhill. Land it above a rival.",
	"Every match starts with a weapon roll, so no two fights play the same.",
	"Weapons level up from the damage they deal. Upgrade them in the Weapons panel.",
	"Explosion styles change how your blasts look. Equip one in the Weapons panel.",
	"Show off a new skin from the Garage.",
	"Crates hold skins, weapons and explosion styles. Open them from your Inventory.",
	"Practise your aim against a dummy in the Training Camp.",
	"Invite friends to your party to queue into the same match.",
	"Win in a row to build a streak and climb the leaderboards.",
	"Quests and daily rewards refresh every day. Check in for free medals.",
	"Send an emote from the sticker button to taunt your rivals mid-match.",
}
local tipIndex = math.random(#TIPS)
local tipStroke = tipsLabel and tipsLabel:FindFirstChildOfClass("UIStroke")
local tipHome = if tipsLabel and tipsLabel:IsA("GuiObject") then tipsLabel.Position else nil

local function tipText(): string
	return if stuckMessage then stuckMessage else TIP_PREFIX .. TIPS[tipIndex]
end

-- Set once the reveal starts, so a tip swap mid-fade cannot bring the text back.
local leaving = false

local function swapTip()
	if leaving or not tipsLabel or not tipsLabel:IsA("TextLabel") or not tipHome then return end
	tween(tipsLabel, TIP_FADE_SECONDS, { TextTransparency = 1 })
	if tipStroke then tween(tipStroke, TIP_FADE_SECONDS, { Transparency = 1 }) end
	task.delay(TIP_FADE_SECONDS, function()
		if leaving then return end
		tipsLabel.Text = tipText()
		tipsLabel.Position = tipHome + TIP_RISE
		tween(tipsLabel, TIP_FADE_SECONDS, { TextTransparency = 0, Position = tipHome })
		if tipStroke then tween(tipStroke, TIP_FADE_SECONDS, { Transparency = 0 }) end
	end)
end

if tipsLabel and tipsLabel:IsA("TextLabel") then
	tipsLabel.RichText = true
	tipsLabel.Text = tipText()
end

local showContent: () -> ()

local function setStuck(message: string?)
	if stuckMessage == message then return end
	stuckMessage = message
	-- The teleport's own cover hides this screen's status line, so a stall drops it to show what is wrong.
	if message and arrivingGui then
		arrivingGui:Destroy()
		arrivingGui = nil
		showContent()
	end
	swapTip()
end

-- The logo, rays, bar, status and tip stay hidden over the shut doors until their art has loaded, then animate in
-- one after another, so nothing pops in half-drawn.
local function enterFromBelow(item: Instance?, delay: number)
	if not item or not item:IsA("GuiObject") then return end
	local home = item.Position
	item.Position = home + ENTER_FROM
	task.delay(delay, function()
		tween(item, ENTER_SECONDS, { Position = home }, Enum.EasingStyle.Back)
	end)
end

local function startIdle()
	if rays and rays:IsA("GuiObject") then
		pcall(function()
			TweenService:Create(
				rays,
				TweenInfo.new(RAYS_TURN_SECONDS, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
				{ Rotation = 360 }
			):Play()
		end)
	end
	-- The logo sways so the screen never reads as hung while the bar sits between milestones. Rotation rather than
	-- Size: GFX is under a UIAspectRatioConstraint, so anything touching Size fights the constraint every frame.
	if gfx and gfx:IsA("GuiObject") then
		local SWAY = 3.5
		local SWEEP = 1.6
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

local LOGO_BREATHE = 1.04
local function enterContent()
	if content and content:IsA("GuiObject") then
		content.Visible = true
	end
	if rays and rays:IsA("ImageLabel") then
		local shown = rays.ImageTransparency
		rays.ImageTransparency = 1
		tween(rays, RAYS_FADE_SECONDS, { ImageTransparency = shown })
	end
	-- The logo drops in from big and bounces, then breathes. A UIScale leaves Size alone, so the aspect constraint
	-- has nothing to fight.
	if gfx and gfx:IsA("ImageLabel") then
		local scale = Instance.new("UIScale")
		scale.Scale = LOGO_DROP_FROM
		scale.Parent = gfx
		gfx.ImageTransparency = 1
		tween(gfx, LOGO_DROP_SECONDS * 0.4, { ImageTransparency = 0 })
		pcall(function()
			local drop = TweenService:Create(
				scale,
				TweenInfo.new(LOGO_DROP_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
				{ Scale = 1 }
			)
			drop.Completed:Connect(function(state)
				if state == Enum.PlaybackState.Completed then
					TweenService:Create(
						scale,
						TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
						{ Scale = LOGO_BREATHE }
					):Play()
				end
			end)
			drop:Play()
		end)
	end
	enterFromBelow(bar, LOGO_DROP_SECONDS * 0.5)
	enterFromBelow(loadingText, LOGO_DROP_SECONDS * 0.5 + ENTER_STAGGER)
	enterFromBelow(tipsLabel, LOGO_DROP_SECONDS * 0.5 + ENTER_STAGGER * 2)
	startIdle()
end

if content and content:IsA("GuiObject") then
	content.Visible = false
end
local contentShown = false
function showContent()
	if contentShown then
		return
	end
	contentShown = true
	task.spawn(function()
		preloadWithin({ loadingGui }, ART_WAIT_SECONDS)
		enterContent()
		while loadingGui.Parent and not leaving do
			task.wait(TIP_SECONDS)
			if not stuckMessage then
				tipIndex = tipIndex % #TIPS + 1
				swapTip()
			end
		end
	end)
end
if not arrivingGui then
	showContent()
end

local function pop(item: Instance?, amount: number)
	if not item or not item:IsA("GuiObject") then return end
	local scale = item:FindFirstChild("Pop")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Name = "Pop"
		scale.Parent = item
	end
	(scale :: UIScale).Scale = amount
	tween(scale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
end

-- Each stage owns a [base, cap] band. While a stage is in flight the fill creeps
-- asymptotically toward its cap, so the bar always moves without ever lying or
-- going backwards.
local stageBase = 0
local stageCap = 0.25
local stageAt = os.clock()
local stageLabel = "LOADING THE GAME"
local shownProgress = 0
local progressLoopActive = true
local hopAt = -math.huge

local function setStage(base: number, cap: number, label: string)
	stageBase = math.max(stageBase, base)
	stageCap = cap
	stageAt = os.clock()
	if label ~= stageLabel then
		stageLabel = label
		hopAt = os.clock()
		pop(loadingText, STAGE_POP)
	end
end

-- JoinTelemetryController reports these to the server's join log: where a stuck join sits, and how long each took.
local stageName: string? = nil
local stageStartedAt = os.clock()
local stageTimes: { string } = {}
local function enterStage(name: string)
	if name == stageName then
		return
	end
	if stageName then
		table.insert(stageTimes, `{stageName}={math.round(os.clock() - stageStartedAt)}`)
		player:SetAttribute(STAGE_TIMES_ATTRIBUTE, table.concat(stageTimes, " "))
	end
	stageName = name
	stageStartedAt = os.clock()
	player:SetAttribute(STAGE_ATTRIBUTE, name)
end

local tankY = if tank and tank:IsA("GuiObject") then tank.Position.Y else UDim.new()

local function placeTank(progress: number)
	if not tank or not tank:IsA("GuiObject") then return end
	local t = (os.clock() - hopAt) / TANK_HOP_SECONDS
	local hop = if t < 1 then math.sin(t * math.pi) * TANK_HOP else 0
	tank.Position = UDim2.new(progress, 0, tankY.Scale - hop, tankY.Offset)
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
		placeTank(shownProgress)
		if tank and tank:IsA("GuiObject") then
			tank.Rotation = math.sin(os.clock() * TANK_ROCK_SPEED) * TANK_ROCK_DEGREES
		end
		if loadingText and loadingText:IsA("TextLabel") then
			loadingText.Text = ("%s... %d%%"):format(stageLabel, math.floor(shownProgress * 100))
		end
		RunService.RenderStepped:Wait()
	end
end)

local function finishProgressBar()
	progressLoopActive = false
	if barFill and barFill:IsA("GuiObject") then
		local y = barFill.Size.Y
		tween(barFill, 0.35, { Size = UDim2.new(1, 0, y.Scale, y.Offset) })
	end
	if tank and tank:IsA("GuiObject") then
		tween(tank, 0.35, { Position = UDim2.new(1, 0, tankY.Scale, tankY.Offset), Rotation = 0 })
	end
	if loadingText and loadingText:IsA("TextLabel") then
		loadingText.Text = "READY!"
		pop(loadingText, STAGE_POP)
	end
end

local function fadeOut(root: Instance, seconds: number)
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("GuiObject") then
			tween(d, seconds, { BackgroundTransparency = 1 })
		end
		if d:IsA("ImageLabel") or d:IsA("ImageButton") then
			tween(d, seconds, { ImageTransparency = 1 })
		end
		if d:IsA("TextLabel") or d:IsA("TextButton") then
			tween(d, seconds, { TextTransparency = 1 })
		end
		if d:IsA("UIStroke") then
			tween(d, seconds, { Transparency = 1 })
		end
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

-- Idempotent: reached by the normal path, the skip line or the failsafe.
local revealed = false
local skipConn: RBXScriptConnection? = nil
local function reveal()
	if revealed then return end
	revealed = true
	enterStage("Done")
	leaving = true

	for _, t in ipairs(sideThreads) do
		pcall(task.cancel, t)
	end
	if skipConn then
		skipConn:Disconnect()
		skipConn = nil
	end

	finishProgressBar()
	if arrivingGui then
		-- The loading screen's own shut doors are under it: they open from here as usual.
		arrivingGui:Destroy()
		arrivingGui = nil
	else
		task.wait(READY_HOLD_SECONDS)
	end

	if content and content:IsA("GuiObject") then
		-- A UIScale grows from the AnchorPoint, so centre it (keeping the frame in place) to grow outward evenly.
		local anchor, size = content.AnchorPoint, content.Size
		content.Position += UDim2.new(
			size.X.Scale * (0.5 - anchor.X),
			size.X.Offset * (0.5 - anchor.X),
			size.Y.Scale * (0.5 - anchor.Y),
			size.Y.Offset * (0.5 - anchor.Y)
		)
		content.AnchorPoint = Vector2.new(0.5, 0.5)
		local scale = Instance.new("UIScale")
		scale.Parent = content
		tween(scale, CONTENT_OUT_SECONDS, { Scale = CONTENT_OUT_SCALE })
		fadeOut(content, CONTENT_OUT_SECONDS)
	end
	task.wait(CONTENT_OUT_SECONDS)
	if content and content:IsA("GuiObject") then
		content.Visible = false
	end

	-- Stop the orbit and hand the camera back; LobbyCameraController glides it down while the doors open. It only
	-- glides while LoadingScreenDone is unset, so this comes first.
	loadingDone = true
	do
		local cam = Workspace.CurrentCamera
		if cam then
			cam.CameraType = Enum.CameraType.Custom
		end
	end

	-- The seam stays hidden while the doors are shut, so the screen reads as one background; their edges show as
	-- they part.
	for _, door in { leftDoor, rightDoor } do
		for _, name in { "edge", "rim" } do
			local line = door and door:FindFirstChild(name)
			if line and line:IsA("GuiObject") then
				line.Visible = true
			end
		end
	end
	revealCoverGuis()
	playSound("Transition_Open")
	tween(blur, DOORS_OPEN_SECONDS, { Size = 0 })
	if leftDoor then tween(leftDoor, DOORS_OPEN_SECONDS, { Position = LEFT_OPEN }) end
	if rightDoor then tween(rightDoor, DOORS_OPEN_SECONDS, { Position = RIGHT_OPEN }) end
	if not (leftDoor and rightDoor) then
		fadeOut(loadingGui, DOORS_OPEN_SECONDS)
	end
	task.wait(HUD_DELAY_SECONDS)

	-- `LoadingRevealSeconds` (client-local, read by JoinTelemetryController -> server join funnel) records how long
	-- the join FELT; `LoadingScreenDone` starts the lobby HUD's slide-in and the lobby tank's drive-in, and gates
	-- flows like the first-visit tutorial.
	player:SetAttribute("LoadingRevealSeconds", time())
	player:SetAttribute("LoadingScreenDone", true)
	-- One frame later the HUD has moved its parts off-screen, so showing it now never flashes it in place first.
	task.wait()
	revealHiddenGuis()

	task.wait(math.max(0, DOORS_OPEN_SECONDS - HUD_DELAY_SECONDS) + 0.05)
	blur:Destroy()
	loadingGui:Destroy()
end

local SKIP_INPUTS = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.Touch] = true,
}
local SKIP_KEYS = { [Enum.KeyCode.ButtonA] = true, [Enum.KeyCode.Space] = true, [Enum.KeyCode.Return] = true }

local function skipText(): string
	local ok, preferred = pcall(function()
		return UserInputService.PreferredInput.Name
	end)
	return if ok and SKIP_TEXT[preferred] then SKIP_TEXT[preferred] else SKIP_TEXT_DEFAULT
end

-- Offered only once the screen is just preloading art: skipping the server, save, controllers or arena would open
-- onto screens nothing has bound, an empty lobby before the first match, or a half-drawn battlefield.
local function offerSkip()
	local wait = SKIP_AFTER_SECONDS - (os.clock() - shownAt)
	if wait > 0 then
		task.wait(wait)
	end
	if revealed or not skipLabel or not skipLabel:IsA("TextLabel") then
		return
	end
	skipLabel.Text = skipText()
	skipLabel.TextTransparency = 1
	skipLabel.Visible = true
	tween(skipLabel, SKIP_FADE_SECONDS, { TextTransparency = 0 })
	local stroke = skipLabel:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Transparency = 1
		tween(stroke, SKIP_FADE_SECONDS, { Transparency = 0 })
	end
	skipConn = UserInputService.InputBegan:Connect(function(input)
		if SKIP_INPUTS[input.UserInputType] or SKIP_KEYS[input.KeyCode] then
			task.spawn(reveal)
		end
	end)
end

-- Past this the screen stops waiting on the arena and art; with no server framework or save it asks for a rejoin
-- instead, since opening would show screens no controller has bound.
local FAILSAFE_SECONDS = 45
-- A stage that hangs this long says so instead of rotating tips over a frozen bar; past SLOW_SECONDS in all, the
-- screen warns that a rejoin may help, before the failsafe opens it anyway.
local STUCK_SECONDS = 15
local SLOW_SECONDS = 30
task.delay(SLOW_SECONDS, function()
	if not revealed then
		setStuck("This is taking longer than usual. If it doesn't load soon, try rejoining.")
	end
end)
task.delay(FAILSAFE_SECONDS, function()
	if revealed then
		return
	end
	if
		ReplicatedStorage:GetAttribute("ServerFrameworkReady")
		and player:GetAttribute("DataLoaded") == true
		and player:GetAttribute(CLIENT_READY_ATTRIBUTE) == true
	then
		warn(("[LoadingHandler] %ds failsafe hit: revealing before the arena or art finished"):format(FAILSAFE_SECONDS))
		reveal()
	else
		warn(("[LoadingHandler] %ds failsafe hit: no server or save yet, asking for a rejoin"):format(FAILSAFE_SECONDS))
		setStuck("Something went wrong loading the game. Please leave and rejoin.")
	end
end)

task.spawn(function()
	setStage(0, 0.2, "LOADING THE GAME")
	enterStage("Download")
	sideThread(function()
		task.wait(STUCK_SECONDS)
		if not game:IsLoaded() then
			setStuck("Still downloading the game. A slow connection can take a while...")
		end
	end)
	if not game:IsLoaded() then
		game.Loaded:Wait()
	end
	setStuck(nil)
	local lobbyArtLoaded = true
	local lobby = Workspace:FindFirstChild("Lobby")
	if lobby and Workspace:GetAttribute(MATCH_SERVER_ATTRIBUTE) ~= true then
		lobbyArtLoaded = false
		task.spawn(function()
			pcall(function() ContentProvider:PreloadAsync({ lobby }) end)
			lobbyArtLoaded = true
		end)
	end
	-- ServerLoader sets this once every service has Init'd, so controllers and
	-- their packets are live from here on.
	setStage(0.2, 0.45, "WAKING THE SERVER")
	enterStage("Server")
	sideThread(function()
		task.wait(STUCK_SECONDS)
		if not ReplicatedStorage:GetAttribute("ServerFrameworkReady") then
			setStuck("Waking the server up — hang tight...")
		end
	end)
	while not ReplicatedStorage:GetAttribute("ServerFrameworkReady") do
		ReplicatedStorage:GetAttributeChangedSignal("ServerFrameworkReady"):Wait()
	end
	setStuck(nil)

	-- DataManager always resolves this attribute (true, or false right before it
	-- kicks), so the wait is unbounded but safe. Fail closed: a slow save gets a
	-- status line, never a dataless reveal.
	setStage(0.45, 0.7, "LOADING YOUR SAVE")
	enterStage("Save")
	sideThread(function()
		task.wait(STUCK_SECONDS)
		if player:GetAttribute("DataLoaded") == nil then
			setStuck("Still loading your save — hang tight...")
		end
	end)
	waitAttr("DataLoaded", function(v) return v ~= nil end)
	if player:GetAttribute("DataLoaded") ~= true then
		-- DataManager is kicking us; the kick dialog takes over from here.
		setStuck("Couldn't load your save — please rejoin.")
		return
	end
	setStuck(nil)
	enterStage("Controllers")
	waitAttr(CLIENT_READY_ATTRIBUTE, function(v) return v == true end)

	if Workspace:GetAttribute(MATCH_SERVER_ATTRIBUTE) ~= true and player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true then
		enterStage("FirstMatch")
		local data = player:WaitForChild("PlayerData", FIRST_MATCH_WAIT_SECONDS)
		local xp = data and data:WaitForChild("Xp", FIRST_MATCH_WAIT_SECONDS)
		if xp and xp:IsA("NumberValue") and xp.Value <= 0 then
			local giveUp = os.clock() + FIRST_MATCH_WAIT_SECONDS
			while player:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true and os.clock() < giveUp do
				task.wait(0.05)
			end
		end
	end

	if Workspace:GetAttribute(MATCH_SERVER_ATTRIBUTE) == true or player:GetAttribute(IN_MATCH_ATTRIBUTE) == true then
		setStage(0.7, 1, "BUILDING THE BATTLEFIELD")
		enterStage("Arena")
		local giveUp = os.clock() + ARENA_WAIT_SECONDS
		local warnAt = os.clock() + ARENA_STUCK_SECONDS
		while player:GetAttribute(ARENA_DRAWN_ATTRIBUTE) ~= true and os.clock() < giveUp do
			if os.clock() >= warnAt then
				setStuck("Building the battlefield. Almost there...")
			end
			task.wait(0.05)
		end
		setStuck(nil)
		enterStage("Art")
		task.spawn(offerSkip)
		local matchArt: { any } = weaponIcons()
		for _, item in starterWeaponArt() do
			table.insert(matchArt, item)
		end
		for _, gui in ipairs(hiddenGuis) do
			if gui.Parent and MATCH_GUIS[gui.Name] then
				table.insert(matchArt, gui)
			end
		end
		preloadWithin(matchArt, ASSET_WAIT_SECONDS)
	else
		-- The HUD stays hidden behind the doors, so its art would only start loading once it shows; fetch it now.
		setStage(0.7, 1, "PREPARING THE LOBBY")
		enterStage("Lobby")
		task.spawn(offerSkip)
		local hudGiveUp = os.clock() + ASSET_WAIT_SECONDS
		local lobbyGiveUp = os.clock() + LOBBY_WAIT_SECONDS
		while
			(not revealArtLoaded and os.clock() < hudGiveUp) or (not lobbyArtLoaded and os.clock() < lobbyGiveUp)
		do
			task.wait(0.05)
		end
	end

	-- Everything's ready, but don't blink the screen away.
	local remaining = (if arrivingGui then ARRIVE_MIN_SECONDS else MIN_SHOW_SECONDS) - (os.clock() - shownAt)
	if remaining > 0 then
		task.wait(remaining)
	end

	reveal()
end)
