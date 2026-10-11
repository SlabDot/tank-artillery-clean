--!strict
-- The first match's hints. Round 1 teaches aiming: a gold ring marks an aim that hits the Rookie Bot this turn
-- (wind included), the player drags to it and fires. Round 2 (the rematch the lobby guide sends them to) first has
-- them pick the weapon they just won. After the lesson every turn keeps the ring, and each shot gets a HIT! or a
-- SO CLOSE!. The battlefield is only dimmed for the HUD buttons, never while aiming.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local FirstMatchConfig = require(ReplicatedStorage.Shared.Config.FirstMatchConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local GuideHand = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("GuideHand"))
local InputMode = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("InputMode"))
local GuidePointer = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("GuidePointer"))
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local AimCoach = require(script.Parent:WaitForChild("View"):WaitForChild("AimCoach"))
local AimGuide = require(script.Parent:WaitForChild("View"):WaitForChild("AimGuide"))
local ArenaContext = require(script.Parent:WaitForChild("View"):WaitForChild("ArenaContext"))
local HudWeapons = require(script.Parent:WaitForChild("Hud"):WaitForChild("HudWeapons"))

local RoundState = Packet("RoundState")
local TutorialStep = Packet("TutorialStep")

local GUI_NAME = "MatchTutorial"
local ROOT_NAME = "Hint"
local RING_NAME = "aim_target"
local HUD_GUI = "MatchHud"
local GRID_GUI = "MatchWeaponGrid"
local BATTLE_HUD = { "HUD_1", "Container_Bottom", "Battle_HUD" }
local FIRST_STEPS = { "Goal", "Aim", "Fire" }
local REMATCH_STEPS = { "Rematch", "Pick", "Aim", "Fire" }
local ROUND_ATTRIBUTE = "FirstMatchRound"
-- Taught controls get a STEP n/total line and a PERFECT! beat once done.
local COUNTED: { [string]: boolean } = { Pick = true, Aim = true, Fire = true }
-- What the onboarding funnel calls each finished hint (the shot itself is counted on the server).
local REPORTED: { [string]: string } = { Pick = "Weapon", Aim = "Aim" }
local FIRE_BUTTON = "fire_plate/fire_button"
local WEAPON_BUTTON = "weapon_button"
-- Only the HUD buttons get the dimmed spotlight; aiming needs the whole battlefield in view.
local DIMMED: { [string]: boolean } = { Pick = true, Fire = true }
-- Seconds between checks of whether the player's aim would hit, each of which flies a whole shot.
local ON_TARGET_SECONDS = 0.1
local RING_OFF = Color3.fromRGB(255, 255, 255)
local RING_ON = Color3.fromRGB(90, 230, 110)
-- The ring breathes by this share of its size until the aim matches it.
local RING_THROB = 0.08
local RING_SPEED = 5
-- Lets the weapon roll take the screen first, so the hints wait for it rather than slipping in ahead.
local SETTLE_SECONDS = 0.6

type Parts = {
	root: GuiObject,
	title: TextLabel,
	keys: TextLabel,
	step: TextLabel?,
	ring: GuiObject?,
	ringText: TextLabel?,
	ringDot: GuiObject?,
	ringScale: UIScale?,
}

local FirstMatchController = {}

local parts: Parts? = nil
local pointer: GuidePointer.Pointer? = nil
local hand: GuideHand.Hand? = nil
local battleHud: Instance? = nil
local lesson = Janitor.new()
local matchId: number? = nil
local steps = FIRST_STEPS
local step = 0
local coaching = false
local stepStarted = 0
local niceUntil = 0
local resultUntil = 0
local result: string? = nil
local healthAtShot: number? = nil
local shown: string? = nil
local shownTarget: GuiObject? = nil
-- HUD buttons by path, found once: show() runs every frame and a recursive search each time adds up.
local buttons: { [string]: GuiObject } = {}
local aimFrom: { angle: number, power: number }? = nil
local onTarget = false
local checkedAt = 0

local function hintText(hint: FirstMatchConfig.Hint): string
	local mode = InputMode.Get()
	local text = if mode == "Gamepad" then hint.pad elseif mode == "Touch" then hint.touch else nil
	return text or hint.keys or ""
end

local function hudButton(path: string): GuiObject?
	local cached = buttons[path]
	if cached and battleHud and cached:IsDescendantOf(battleHud) then
		return cached
	end
	local node: Instance? = battleHud
	for part in string.gmatch(path, "[^/]+") do
		node = node and node:FindFirstChild(part, true)
	end
	if node and node:IsA("GuiObject") then
		buttons[path] = node
		return node
	end
	return nil
end

-- The won weapon's tile while the weapon grid is open, else the button that opens it.
local function pickTarget(): GuiObject?
	if HudWeapons.IsOpen() then
		local grid = ArenaContext.player.PlayerGui:FindFirstChild(GRID_GUI)
		local tile = grid and grid:FindFirstChild(FirstMatchConfig.CrateWeapon, true)
		if tile and tile:IsA("GuiObject") then
			return tile
		end
	end
	return hudButton(WEAPON_BUTTON)
end

local function solution()
	return if ArenaContext.CanAim() then AimCoach.Solve(ArenaContext.weaponId) else nil
end

local function ringPoint(): Vector2?
	local aim = solution()
	return if aim then AimCoach.DragPoint(aim) else nil
end

-- The demo drag starts on the aim's own point, which is what a drag moves.
local function dragStart(): Vector2?
	return AimGuide.HandleOnScreen(ArenaContext.angle, ArenaContext.power)
end

local function stepNumber(name: string): (number?, number)
	local number, total = nil, 0
	for _, each in steps do
		if COUNTED[each] then
			total += 1
			if each == name then
				number = total
			end
		end
	end
	return number, total
end

-- Acts the hint out: drag onto the ring to aim, tap a button. A gamepad has its hint text instead.
local function gesture(name: string?, target: GuiObject?)
	local view = hand
	if not view then
		return
	end
	if InputMode.IsGamepad() or name == nil then
		GuideHand.Stop(view)
	elseif name == "Aim" then
		GuideHand.Drag(view, dragStart, ringPoint)
	elseif target then
		GuideHand.Tap(view, target)
	else
		GuideHand.Stop(view)
	end
end

-- Writes a hint label and its `<name>_shadow` copy (the headline drop shadow, docs/UI_STYLE.md) together.
local function setText(label: TextLabel, text: string, visible: boolean)
	label.Text = text
	label.Visible = visible
	local shadow = label.Parent and label.Parent:FindFirstChild(`{label.Name}_shadow`)
	if shadow and shadow:IsA("TextLabel") then
		shadow.Text = text
		shadow.Visible = visible
	end
end

local function show(name: string?)
	local view = parts
	local target = if name == "Pick" then pickTarget() elseif name == "Fire" then hudButton(FIRE_BUTTON) else nil
	if not view or (name == shown and target == shownTarget) then
		return
	end
	local fresh = shown ~= name
	shown, shownTarget = name, target
	local hint = if name then FirstMatchConfig.Hints[name] else nil
	if pointer then
		GuidePointer.Show(pointer, if hint then target else nil, name ~= nil and DIMMED[name] == true)
	end
	gesture(if hint then name else nil, target)
	if not hint or not name then
		view.root.Visible = false
		return
	end
	setText(view.title, hint.title, true)
	local keys = hintText(hint)
	setText(view.keys, keys, keys ~= "")
	local number, total = stepNumber(name)
	if view.step then
		setText(view.step, if number then `STEP {number}/{total}` else "", number ~= nil and not coaching)
	end
	view.root.Visible = true
	if not fresh then
		return
	end
	UiMotion.Pop(view.root, if name == "Nice" or name == "Hit" then 1.4 else 1.2)
	if name == "Nice" or name == "Hit" then
		Sfx.Play("Success", 0.6)
	else
		Sfx.Play("UI_Pop", 0.7, 1.1)
	end
end

-- The gold ring at the aim that hits, green once the player's own aim would hit too.
local function paintRing(visible: boolean)
	local view = parts
	local ring = view and view.ring
	if not view or not ring then
		return
	end
	local aim = if visible then solution() else nil
	local at = if aim then AimCoach.DragPoint(aim) else nil
	ring.Visible = at ~= nil
	if not aim or not at then
		return
	end
	ring.Position = UDim2.fromOffset(at.X, at.Y)
	local color = if onTarget then RING_ON else RING_OFF
	ring.BackgroundColor3 = color
	local stroke = ring:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = color
	end
	if view.ringDot then
		view.ringDot.BackgroundColor3 = color
	end
	if view.ringScale then
		view.ringScale.Scale = if onTarget then 1 else 1 + RING_THROB * math.sin(os.clock() * RING_SPEED)
	end
	if view.ringText then
		view.ringText.Text = `{aim.power}  ·  {aim.angle}°`
		view.ringText.TextColor3 = color
	end
end

local function goTo(index: number)
	step = index
	stepStarted = os.clock()
	aimFrom = nil
end

local function stop()
	lesson:Cleanup()
	step, coaching = 0, false
	niceUntil, resultUntil, result, healthAtShot = 0, 0, nil, nil
	AimCoach.Reset()
	show(nil)
	paintRing(false)
end

-- Moves on to the next hint; a taught control gets its PERFECT! first. The lesson's end starts the coaching.
local function advance()
	local name = steps[step]
	local report = if name then REPORTED[name] else nil
	if report then
		TutorialStep:Fire({ step = report })
	end
	if name and COUNTED[name] and name ~= "Fire" then
		niceUntil = os.clock() + FirstMatchConfig.NiceSeconds
	end
	goTo(step + 1)
	coaching = step > #steps
end

local function checkOnTarget()
	local now = os.clock()
	if now - checkedAt >= ON_TARGET_SECONDS then
		checkedAt = now
		onTarget = ArenaContext.CanAim() and AimCoach.OnTarget()
	end
end

-- HIT! or SO CLOSE! once a shot has played out, from how much health the bot lost.
local function watchShot(shooting: boolean)
	if shooting and healthAtShot == nil and ArenaContext.turn and ArenaContext.turn.userId == ArenaContext.player.UserId then
		healthAtShot = AimCoach.OpponentHealth()
		coaching = true
		step = #steps + 1
	elseif not shooting and healthAtShot ~= nil then
		local after = AimCoach.OpponentHealth() or 0
		result = if after < healthAtShot then "Hit" else "Miss"
		resultUntil = os.clock() + FirstMatchConfig.ResultSeconds
		healthAtShot = nil
	end
end

local function lessonStep(name: string)
	local elapsed = os.clock() - stepStarted
	if name == "Goal" or name == "Rematch" then
		show(name)
		if elapsed >= FirstMatchConfig.GoalSeconds then
			advance()
		end
		return
	end
	if not ArenaContext.CanAim() then
		show(nil)
		return
	end
	if name == "Pick" then
		show(name)
		local held = ArenaContext.weaponId == FirstMatchConfig.CrateWeapon
		if held or not HudWeapons.HasAmmo(FirstMatchConfig.CrateWeapon) then
			advance()
		end
	elseif name == "Aim" then
		show(name)
		if solution() == nil then
			-- No aim hits this turn (a hill in the way): any aim counts, as long as they try it.
			local from = aimFrom or { angle = ArenaContext.angle, power = ArenaContext.power }
			aimFrom = from
			local change = math.max(math.abs(ArenaContext.angle - from.angle), math.abs(ArenaContext.power - from.power))
			if change >= FirstMatchConfig.AimChange then
				advance()
			end
		elseif onTarget then
			advance()
		end
	else
		show(name)
	end
end

-- Whose turn it is is the match header's job; the coaching only speaks on the player's own turns.
local function coach()
	show(if ArenaContext.CanAim() then "YourTurn" else nil)
end

local function update()
	local name = steps[step]
	local mine = ArenaContext.MyTank()
	if not ArenaContext.inArena or not mine or not mine.alive or (not coaching and not name) then
		stop()
		return
	end
	watchShot(ArenaContext.waitingForShot or ArenaContext.shotActive)
	checkOnTarget()
	local aiming = ArenaContext.CanAim() and (coaching or name == "Aim" or name == "Fire")
	if UiFocus.IsFocused() then
		show(nil)
		paintRing(false)
		return
	end
	paintRing(aiming)
	local now = os.clock()
	if now < resultUntil and result then
		show(result)
	elseif now < niceUntil then
		show("Nice")
		stepStarted = now
	elseif coaching then
		coach()
	elseif name then
		lessonStep(name)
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
				coaching = false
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
	local title = root and root:FindFirstChild("title_text", true)
	local keys = root and root:FindFirstChild("keys_text", true)
	if not root or not root:IsA("GuiObject") or not title or not title:IsA("TextLabel") or not keys or not keys:IsA("TextLabel") then
		warn(`[FirstMatchController] {GUI_NAME}/{ROOT_NAME} with title_text and keys_text is missing`)
		return
	end
	local stepLabel = root:FindFirstChild("step_text", true)
	local ring = gui:FindFirstChild(RING_NAME)
	local ringText = ring and ring:FindFirstChild("aim_text", true)
	local ringDot = ring and ring:FindFirstChild("dot", true)
	local ringScale = ring and ring:FindFirstChildOfClass("UIScale")
	if not ring or not ring:IsA("GuiObject") then
		warn(`[FirstMatchController] {GUI_NAME}/{RING_NAME} is missing, so there is no aim ring`)
	end
	root.Visible = false
	if ring and ring:IsA("GuiObject") then
		ring.Visible = false
	end
	parts = {
		root = root,
		title = title,
		keys = keys,
		step = if stepLabel and stepLabel:IsA("TextLabel") then stepLabel else nil,
		ring = if ring and ring:IsA("GuiObject") then ring else nil,
		ringText = if ringText and ringText:IsA("TextLabel") then ringText else nil,
		ringDot = if ringDot and ringDot:IsA("GuiObject") then ringDot else nil,
		ringScale = ringScale,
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
