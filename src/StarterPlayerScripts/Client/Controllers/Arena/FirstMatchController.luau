--!strict
-- The first match's hints: the goal, then one control at a time (drive, aim, pick a weapon, fire) with a NICE! beat
-- after each, then the bot's turn and the player's next one. Each hint names what to do, counts its step, and rings
-- what to use; the battlefield is only dimmed for the HUD buttons, never while driving or aiming. The rematch the
-- lobby guide sends them to only shows what winning it pays.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local FirstMatchConfig = require(ReplicatedStorage.Shared.Config.FirstMatchConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local GuideHand = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("GuideHand"))
local InputMode = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("InputMode"))
local GuidePointer = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("GuidePointer"))
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local AimGuide = require(script.Parent:WaitForChild("View"):WaitForChild("AimGuide"))
local ArenaContext = require(script.Parent:WaitForChild("View"):WaitForChild("ArenaContext"))

local RoundState = Packet("RoundState")
local TutorialStep = Packet("TutorialStep")

local GUI_NAME = "MatchTutorial"
local ROOT_NAME = "Hint"
local HUD_GUI = "MatchHud"
local BATTLE_HUD = { "HUD_1", "Container_Bottom", "Battle_HUD" }
local FIRST_STEPS = { "Goal", "Drive", "Aim", "Weapon", "Fire", "BotTurn", "YourTurn" }
local REMATCH_STEPS = { "Rematch" }
local ROUND_ATTRIBUTE = "FirstMatchRound"
-- The controls taught, numbered for the STEP n/4 line; each is followed by NICE!.
local COUNTED: { [string]: number } = { Drive = 1, Aim = 2, Weapon = 3, Fire = 4 }
local COUNTED_TOTAL = 4
-- Hints whose completion the onboarding funnel counts (the shot itself is counted on the server).
local REPORTED: { [string]: boolean } = { Drive = true, Aim = true, Weapon = true }
-- What each hint rings: a control in MatchHud's Battle_HUD, or "Tank" for the player's own tank.
local POINT_AT: { [string]: string } = {
	Drive = "Tank",
	Aim = "Tank",
	Weapon = "weapon_button",
	Fire = "fire_plate/fire_button",
}
-- Touch has no keys to drive with, so its drive hint taps the on-screen arrow instead.
local TOUCH_DRIVE = "drive_right"
-- The aim demo presses this far out from the tank and drags this far, in aim radii, up toward the enemy's side.
local AIM_DRAG_FROM, AIM_DRAG_TO = 0.15, 0.85
-- Only the HUD buttons get the dimmed spotlight; driving and aiming need the whole battlefield in view.
local DIMMED: { [string]: boolean } = { Weapon = true, Fire = true }
-- Lets the weapon roll take the screen first, so the hints wait for it rather than slipping in ahead.
local SETTLE_SECONDS = 0.6

type Parts = { root: GuiObject, title: TextLabel, keys: TextLabel, step: TextLabel? }

local FirstMatchController = {}

local parts: Parts? = nil
local pointer: GuidePointer.Pointer? = nil
local hand: GuideHand.Hand? = nil
local battleHud: Instance? = nil
local lesson = Janitor.new()
local matchId: number? = nil
local steps = FIRST_STEPS
local step = 0
local stepStarted = 0
local niceUntil = 0
local shown: string? = nil
local driveFrom: number? = nil
local aimFrom: { angle: number, power: number }? = nil
local weaponFrom: string? = nil

local function hintText(hint: FirstMatchConfig.Hint): string
	local mode = InputMode.Get()
	local text = if mode == "Gamepad" then hint.pad elseif mode == "Touch" then hint.touch else nil
	return text or hint.keys or ""
end

local function touchOnly(): boolean
	return InputMode.IsTouch()
end

-- The player's own tank on screen, where aiming and driving start.
local function myTankOnScreen(): Vector2?
	local mine = ArenaContext.MyTank()
	local camera = Workspace.CurrentCamera
	if not mine or not camera then
		return nil
	end
	local point, visible = camera:WorldToViewportPoint(
		ArenaContext.WorldPosition(mine.displayX, mine.displayY + TankConfig.BodySize.Y)
	)
	return if visible then Vector2.new(point.X, point.Y) else nil
end

local function targetFor(name: string?): GuidePointer.Target?
	local path = if name then POINT_AT[name] else nil
	if path == "Tank" then
		return myTankOnScreen
	end
	local node: Instance? = if path then battleHud else nil
	for part in string.gmatch(path or "", "[^/]+") do
		node = node and node:FindFirstChild(part)
	end
	return if node and node:IsA("GuiObject") then node else nil
end

-- A point along the aim drag: `reach` aim radii out from the tank, up and toward the screen's far side.
local function aimPoint(reach: number): () -> Vector2?
	return function()
		local pivot, radius = AimGuide.PivotOnScreen()
		local camera = Workspace.CurrentCamera
		if not pivot or not camera or radius <= 0 then
			return nil
		end
		local toward = if pivot.X < camera.ViewportSize.X / 2 then 1 else -1
		return pivot + Vector2.new(toward, -1).Unit * radius * reach
	end
end

local function hudButton(path: string): GuiObject?
	local node: Instance? = battleHud
	for part in string.gmatch(path, "[^/]+") do
		node = node and node:FindFirstChild(part, true)
	end
	return if node and node:IsA("GuiObject") then node else nil
end

-- Acts the hint out: drag to aim, tap a button (or, on touch, the drive arrow); driving by keys needs no hand, and
-- a gamepad has its hint text instead.
local function gesture(name: string?)
	local view = hand
	if not view then
		return
	end
	if InputMode.IsGamepad() then
		GuideHand.Stop(view)
		return
	end
	local target = if name == "Drive" and touchOnly() then hudButton(TOUCH_DRIVE)
		elseif name == "Drive" or name == "Aim" then nil
		else targetFor(name)
	if name == "Aim" then
		GuideHand.Drag(view, aimPoint(AIM_DRAG_FROM), aimPoint(AIM_DRAG_TO))
	elseif target then
		GuideHand.Tap(view, target)
	else
		GuideHand.Stop(view)
	end
end

local function show(name: string?)
	local view = parts
	if not view or shown == name then
		return
	end
	shown = name
	local hint = if name then FirstMatchConfig.Hints[name] else nil
	if pointer then
		GuidePointer.Show(pointer, if hint then targetFor(name) else nil, name ~= nil and DIMMED[name] == true)
	end
	gesture(if hint then name else nil)
	if not hint or not name then
		view.root.Visible = false
		return
	end
	view.title.Text = hint.title
	view.keys.Text = hintText(hint)
	view.keys.Visible = view.keys.Text ~= ""
	local number = COUNTED[name]
	if view.step then
		view.step.Visible = number ~= nil
		view.step.Text = if number then `STEP {number}/{COUNTED_TOTAL}` else ""
	end
	view.root.Visible = true
	UiMotion.Pop(view.root, if name == "Nice" then 1.4 else 1.2)
	if name == "Nice" then
		Sfx.Play("Success", 0.6)
	else
		Sfx.Play("UI_Pop", 0.7, 1.1)
	end
end

local function goTo(index: number)
	step = index
	stepStarted = os.clock()
	driveFrom, aimFrom, weaponFrom = nil, nil, nil
end

local function stop()
	lesson:Cleanup()
	step = 0
	niceUntil = 0
	show(nil)
end

-- Moves on to the next hint; a taught control gets its NICE! first.
local function advance()
	local name = steps[step]
	if name and REPORTED[name] then
		TutorialStep:Fire({ step = name })
	end
	if name and COUNTED[name] then
		niceUntil = os.clock() + FirstMatchConfig.NiceSeconds
	end
	goTo(step + 1)
end

local function update()
	local name = steps[step]
	local mine = ArenaContext.MyTank()
	if not name or not ArenaContext.inArena or not mine or not mine.alive then
		stop()
		return
	end
	local shooting = ArenaContext.waitingForShot or ArenaContext.shotActive
	-- Firing early covers whatever controls the hints had not reached yet.
	local fireStep = table.find(steps, "Fire")
	if shooting and fireStep and step < fireStep then
		goTo(fireStep)
	end
	if shooting and steps[step] == "Fire" then
		advance()
		name = steps[step]
	end
	if os.clock() < niceUntil then
		show("Nice")
		stepStarted = os.clock()
		return
	end
	local elapsed = os.clock() - stepStarted
	if name == "Goal" or name == "Rematch" then
		show(name)
		if elapsed >= FirstMatchConfig.GoalSeconds then
			advance()
		end
	elseif name == "Drive" then
		if not ArenaContext.CanMove() then
			show(nil)
			return
		end
		local from = driveFrom or mine.x
		driveFrom = from
		show(name)
		if math.abs(mine.x - from) >= FirstMatchConfig.DriveDistance then
			advance()
		end
	elseif name == "BotTurn" then
		local turn = ArenaContext.turn
		if ArenaContext.IsMyTurn() and not shooting then
			goTo(step + 1)
		elseif turn and not turn.pregame and turn.userId ~= ArenaContext.player.UserId then
			show(name)
		else
			show(nil)
		end
	elseif name == "YourTurn" then
		show(name)
		if shooting or elapsed >= FirstMatchConfig.YourTurnSeconds then
			stop()
		end
	elseif not ArenaContext.CanAim() then
		show(nil)
	elseif name == "Aim" then
		local from = aimFrom or { angle = ArenaContext.angle, power = ArenaContext.power }
		aimFrom = from
		show(name)
		local change = math.max(math.abs(ArenaContext.angle - from.angle), math.abs(ArenaContext.power - from.power))
		if change >= FirstMatchConfig.AimChange then
			advance()
		end
	elseif name == "Weapon" then
		local from = weaponFrom or ArenaContext.weaponId
		weaponFrom = from
		show(name)
		if ArenaContext.weaponId ~= from or elapsed >= FirstMatchConfig.WeaponSkipSeconds then
			advance()
		end
	else
		show(name)
	end
end

-- Starts once the first turn's pre-game is under way (the starter rolls have been claimed) and the weapon roll
-- and map title are out of the way.
local function begin()
	local forMatch = matchId
	lesson:Add(task.spawn(function()
		while ArenaContext.inArena and ArenaContext.turn == nil do
			task.wait(0.2)
		end
		task.wait(SETTLE_SECONDS)
		UiFocus.WhenClear(function()
			if matchId ~= forMatch then
				return
			end
			steps = if ArenaContext.player:GetAttribute(ROUND_ATTRIBUTE) == 2 then REMATCH_STEPS else FIRST_STEPS
			lesson:Add(task.delay(FirstMatchConfig.HintStartDelay, function()
				goTo(1)
				lesson:Add(RunService.Heartbeat:Connect(update), "Disconnect")
			end), true)
		end)
	end), true)
end

local function onRoundState(data: any)
	if type(data) ~= "table" then
		return
	end
	if data.phase ~= "Active" or data.practice ~= "First" then
		if data.phase ~= "Active" then
			matchId = nil
			stop()
		end
		return
	end
	if matchId == data.matchId then
		return
	end
	matchId = data.matchId
	stop()
	begin()
end

local function bind()
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local root = gui:FindFirstChild(ROOT_NAME)
	local title = root and root:FindFirstChild("title_text")
	local keys = root and root:FindFirstChild("keys_text")
	if not root or not root:IsA("GuiObject") or not title or not title:IsA("TextLabel") or not keys or not keys:IsA("TextLabel") then
		warn(`[FirstMatchController] {GUI_NAME}/{ROOT_NAME} with title_text and keys_text is missing`)
		return
	end
	local stepLabel = root:FindFirstChild("step_text")
	root.Visible = false
	parts = {
		root = root,
		title = title,
		keys = keys,
		step = if stepLabel and stepLabel:IsA("TextLabel") then stepLabel else nil,
	}
	pointer = if gui:IsA("ScreenGui") then GuidePointer.Bind(gui) else nil
	hand = if gui:IsA("ScreenGui") then GuideHand.Bind(gui) else nil
	task.spawn(function()
		local node: Instance? = ClientReady.WaitForGui(HUD_GUI)
		for _, part in BATTLE_HUD do
			node = node and node:WaitForChild(part, 10)
		end
		battleHud = node
	end)
end

function FirstMatchController:Init() end

function FirstMatchController:Start()
	bind()
	RoundState.OnClientEvent:Connect(onRoundState)
end

return FirstMatchController
