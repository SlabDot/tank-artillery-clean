--!strict
-- The first match's hints. It teaches driving and aiming: a gold ring marks an aim that hits the opponent this turn
-- (the server plans it with the weapon held, wind included), the player drags to it and fires. The first shot flies in
-- still air; if the match has wind (TurnService), it arrives on the second and the ring shows it once more, beside MIND
-- THE WIND! and a ring round the wind gauge. After that the ring goes and the player aims on their own; each shot
-- gets a HIT! or a SO CLOSE!. The battlefield is only dimmed for the HUD buttons, never while aiming. Its hint also carries the match
-- tips of later matches (ShowTip).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local GuideHand = require("../../Core/Guide/GuideHand")
local GuideSkip = require("../../Core/Guide/GuideSkip")
local InputMode = require("../../Core/System/InputMode")
local GuidePointer = require("../../Core/Guide/GuidePointer")
local UiFocus = require("../../Core/Ui/UiFocus")
local UiMotion = require("../../Core/Ui/UiMotion")
local ArenaScale = require("../Fx/ArenaScale")
local AimCoach = require("../View/AimCoach")
local AimGuide = require("../View/AimGuide")
local ArenaContext = require("../View/ArenaContext")
local ArenaInput = require("../View/ArenaInput")
local HudWeapons = require("../Hud/HudWeapons")

local RoundState = Packet("RoundState")
local TutorialStep = Packet("TutorialStep")

local GUI_NAME = "MatchTutorial"
local ROOT_NAME = "Hint"
local RING_NAME = "aim_target"
local HUD_GUI = "MatchHud"
local BATTLE_HUD = { "HUD_1", "Container_Bottom", "Battle_HUD" }
local STEPS = { "Goal", "Move", "Aim", "Fire" }
-- Reported to end the whole tutorial (FirstMatchService).
local SKIP_STEP = "Skip"
-- Taught controls get a STEP n/total line and a PERFECT! beat once done.
local COUNTED: { [string]: boolean } = { Move = true, Aim = true, Fire = true }
-- Hints that stand in for the current step's own (driving away from the flag, no aim that hits) and keep its STEP line.
-- The lesson only ever suggests: driving, aiming and firing all work at any step, and a shot ends the lesson.
local VARIANTS: { [string]: boolean } = { WrongWay = true, KeepGoing = true, AimFree = true }
-- What the onboarding funnel calls each finished hint (the shot itself is counted on the server).
local REPORTED: { [string]: string } = { Move = "Drive", Aim = "Aim" }
local FIRE_BUTTON = "fire_plate/fire_button"
-- Only the HUD buttons get the dimmed spotlight; aiming needs the whole battlefield in view.
local DIMMED: { [string]: boolean } = { Move = true, WrongWay = true, Fire = true }
-- The drive step is done once the tank reaches the flag (FirstMatchConfig.DriveSpot), or its fuel is nearly gone.
local MOVE_FUEL_SHARE = 0.1
-- The flag marking the drive step's spot (ReplicatedStorage.Assets), its pivot set on the ground.
local FLAG_ASSET = "TutorialFlag"
-- No taught step can strand a player: after this much of their own turn time on it, the lesson does it for them
-- (drives to the flag, sets the aim on the ring) and moves on.
local STEP_GIVE_UP: { [string]: number } = { Move = 12, Aim = 40 }
-- Driving away from the flag this long in all has the lesson drive them there instead: a player who found the
-- wrong arrow left rather than work out the other one.
local WRONG_WAY_ASSIST_SECONDS = 3
-- Letting go of the right arrow this briefly still reads as driving, so the hint does not flick back to the tap.
local DRIVE_GRACE_SECONDS = 1.5
-- The AIM step starts the aim this many degrees and power points short of the one that hits, so the lesson is a few
-- taps on each arrow rather than a dozen.
local AIM_HEAD_START_ANGLE = 2
local AIM_HEAD_START_POWER = 2
-- The lesson's own drive to the flag stops trying after this long (something in the way).
local ASSIST_DRIVE_SECONDS = 8
-- A player doing nothing on a taught step this long sees its hint wiggle, and pop again this often while it lasts.
local NUDGE_SECONDS = 6
-- A player doing nothing at all on their own turn this long, once the lesson is at FIRE or done, has the shot taken
-- for them (on the aim that hits, if any): an idle first match still plays out rather than running every turn out.
local AUTO_FIRE_SECONDS = 45
local DRIVE_LEFT, DRIVE_RIGHT = "drive_left", "drive_right"
-- Seconds between checks of whether the player's aim would hit, each of which flies a whole shot.
local ON_TARGET_SECONDS = 0.1
local RING_OFF = Color3.fromRGB(255, 255, 255)
local RING_ON = Color3.fromRGB(90, 230, 110)
-- The ring breathes by this share of its size until the aim matches it.
local RING_THROB = 0.08
-- A finger covers the ring, so on a touch screen it is drawn this much bigger.
local RING_TOUCH_SCALE = 1.5
-- The ring and its numbers are pixel-sized, so they shrink with the screen (ScreenFit), but no smaller than this:
-- on a phone the ring was a fifth of the screen tall and ran into the chat buttons.
local RING_MIN_FIT = 0.6
local RING_SPEED = 5
-- Lets the weapon roll take the screen first, so the hints wait for it rather than slipping in ahead.
local SETTLE_SECONDS = 0.6
-- The hint sits beside the button it rings and otherwise just under the match header, never beside the aim ring:
-- there it covered the very spot the player aims at, and chased the ring round the screen. The gap is in hint heights.
local HEADER_PATH = { "HUD_1", "Container_Up", "match_header" }
-- The wind gauge hangs under the header's timer when there is wind; a hint waits under it too.
local WIND_PATH = { "HUD_1", "Wind_Container", "wind_gauge" }
local HINT_GAP = 0.15
-- On a phone the hint beside a dial covered the opponent and the dial's own label, so on touch it always waits under
-- the header, with the hand alone pointing at the button. It is sized in shares of the screen, so on a phone it already
-- takes as much of it as on a desktop: drawn bigger there (1.25) it covered the battlefield, so it is drawn smaller.
local HINT_TOUCH_SCALE = 0.8
local HEADER_CHECK_SECONDS = 0.5
-- A hint stays up at least this long before another replaces it (hiding is never held), so a burst of key taps
-- doesn't flick the text between WRONG WAY, DRIVE and DRIVE FIRST.
local MIN_HINT_SECONDS = 1.2

type Parts = {
	root: GuiObject,
	rootSize: UDim2,
	title: TextLabel,
	keys: TextLabel,
	step: TextLabel?,
	ring: GuiObject?,
	ringText: TextLabel?,
	ringTextSize: UDim2,
	ringDot: GuiObject?,
	ringScale: UIScale?,
}

local FirstMatchController = {}

local log = Log.new("FirstMatchController")

local parts: Parts? = nil
local pointer: GuidePointer.Pointer? = nil
local hand: GuideHand.Hand? = nil
local skip: GuideSkip.Skip? = nil
-- Set once the player skips: no more hints this match, and the server ends the lobby guide too.
local skipped = false
-- SKIP shows on the match's first step only, so it is offered up front and never sits over the later lessons.
local skipStep: string? = nil
local battleHud: Instance? = nil
local lesson = Janitor.new()
local matchId: number? = nil
local steps = STEPS
local step = 0
local coaching = false
local stepStarted = 0
local niceUntil = 0
local resultUntil = 0
local result: string? = nil
local healthAtShot: number? = nil
-- Shots the player has fired this match.
local shots = 0
local shown: string? = nil
local shownTarget: GuiObject? = nil
local shownMode = InputMode.Get()
local shownKeys = ""
local shownAt = 0
-- HUD buttons by path, found once: show() runs every frame and a recursive search each time adds up.
local buttons: { [string]: GuiObject } = {}
local aimFrom: { angle: number, power: number }? = nil
-- Set once the AIM step has put the aim near the answer, so it does it only once a match.
local aimStarted = false
local aimShownReported = false
local flag: Model? = nil
local flagHeight = 0
-- Seconds of the player's own turn spent on the current step, and when that was last counted.
local stepActive = 0
local lastTick = os.clock()
local header: GuiObject? = nil
local windGauge: GuiObject? = nil
-- The battle HUD keeps to the device's safe area, so its root marks where the hint may go on a notched phone.
local safeArea: GuiObject? = nil
local headerBottom = 0
local headerCheckedAt = 0
local onTarget = false
local checkedAt = 0
-- When the lesson started driving to the flag for the player, and how long they have driven away from it.
local assistStarted: number? = nil
local wrongWayFor = 0
local droveAt = 0
local tickDelta = 0
-- When the player last did anything on their own turn, and what their aim was then.
local lastBusy = os.clock()
local nudgedAt = 0
local lastAim = { angle = 0, power = 0, weaponId = "" }

local function solution()
	return if ArenaContext.CanAim() then AimCoach.Solve(ArenaContext.weaponId) else nil
end

-- `{power}` and `{angle}` in a hint read the aim that hits.
local function hintText(hint: FirstMatchConfig.Hint): string
	local mode = InputMode.Get()
	local text = (if mode == "Gamepad" then hint.pad elseif mode == "Touch" then hint.touch else nil) or hint.keys or ""
	if not string.find(text, "{", 1, true) then
		return text
	end
	local aim = solution()
	if not aim then
		-- No aim hits this turn (a hill in the way), so there are no numbers to give: the title says enough.
		return if string.find(text, "{", 1, true) then "" else text
	end
	return (string.gsub(string.gsub(text, "{power}", tostring(aim.power)), "{angle}", tostring(aim.angle)))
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

local function onGuide(point: Vector2?): Vector2?
	return if point and pointer then GuidePointer.FromViewport(point, pointer.screen) else nil
end

local function ringPoint(): Vector2?
	local aim = solution()
	return if aim then onGuide(AimCoach.DragPoint(aim)) else nil
end

-- The demo drag starts on the tank: a drag from there to the ring is exactly the ring's aim.
-- Where a drag would pick the aim up: its own point for the aim held now (the hand shows the nudge, not a throw).
local function dragStart(): Vector2?
	return onGuide(AimGuide.HandleOnScreen(ArenaContext.angle, ArenaContext.power) or AimGuide.PivotOnScreen())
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

local function towardFlag(mine: ArenaContext.TankView): number
	return if FirstMatchConfig.DriveSpot >= mine.x then 1 else -1
end

-- The drive arrow that rolls the tank toward the opponent; a gamepad drives on its stick instead.
local function driveTarget(): GuiObject?
	if InputMode.IsGamepad() then
		return nil
	end
	local mine, enemy = ArenaContext.MyTank(), nil
	for _, tank in ArenaContext.tankOrder do
		if tank ~= mine and tank.alive then
			enemy = tank
		end
	end
	local goal = if steps[step] == "Move" then FirstMatchConfig.DriveSpot elseif enemy then enemy.x else nil
	local right = mine == nil or goal == nil or goal >= mine.x
	return hudButton(if right then DRIVE_RIGHT else DRIVE_LEFT)
end

local function targetOf(name: string?): GuiObject?
	if name == "Move" or name == "WrongWay" then
		return driveTarget()
	elseif name == "Fire" then
		return hudButton(FIRE_BUTTON)
	end
	return nil
end

local function show(name: string?)
	local view = parts
	local base = if name and VARIANTS[name] then steps[step] or name else name
	local target = targetOf(name)
	local mode = InputMode.Get()
	local hint = if name then FirstMatchConfig.Hints[name] else nil
	local keys = if hint then hintText(hint) else ""
	if not view or (name == shown and target == shownTarget and mode == shownMode and keys == shownKeys) then
		return
	end
	local fresh = shown ~= name
	if fresh and name and shown and view.root.Visible and os.clock() - shownAt < MIN_HINT_SECONDS then
		return
	end
	if fresh then
		shownAt = os.clock()
	end
	shown, shownTarget, shownMode, shownKeys = name, target, mode, keys
	if pointer then
		GuidePointer.Show(pointer, if hint then target else nil, name ~= nil and DIMMED[name] == true)
	end
	gesture(if hint then name else nil, target)
	if hint and not coaching and skipStep == nil then
		skipStep = base
	end
	local number: number?, total = nil, 0
	if base then
		number, total = stepNumber(base)
	end
	if skip then
		-- Also on a counted step that points at nothing (the text alone in the middle), where it is in no one's way.
		local free = number ~= nil and target == nil
		GuideSkip.Show(skip, hint ~= nil and not coaching and (base == skipStep or free))
	end
	if not hint or not name then
		view.root.Visible = false
		return
	end
	setText(view.title, hint.title, true)
	setText(view.keys, keys, keys ~= "")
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
	local at = if aim then ringPoint() else nil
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
	local fit = math.max(ScreenFit.Scale(), RING_MIN_FIT)
	local base = (if InputMode.IsTouch() then RING_TOUCH_SCALE else 1) * fit
	if view.ringScale then
		view.ringScale.Scale = base * (if onTarget then 1 else 1 + RING_THROB * math.sin(os.clock() * RING_SPEED))
	end
	local ringText = view.ringText
	if ringText then
		ringText.Text = `{aim.power}  ·  {aim.angle}°`
		ringText.TextColor3 = color
		-- The ring grows for a finger, but its numbers only shrink to fit the screen.
		local textScale = fit / base
		local authored = view.ringTextSize
		ringText.Size = UDim2.fromOffset(authored.X.Offset * textScale, authored.Y.Offset * textScale)
	end
end

local function goTo(index: number)
	step = index
	stepStarted = os.clock()
	aimFrom = nil
	stepActive = 0
	assistStarted = nil
	wrongWayFor, droveAt = 0, 0
	ArenaContext.moveAssist = 0
end

local function removeFlag()
	if flag then
		flag:Destroy()
		flag = nil
	end
end

local function placeFlag()
	local arena = ArenaContext.folder
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local template = assets and assets:FindFirstChild(FLAG_ASSET)
	local x = FirstMatchConfig.DriveSpot
	local height = Terrain.HeightAt(ArenaContext.heights, x)
	if flag and height ~= flagHeight then
		flag:PivotTo(CFrame.new(ArenaScale.Out(ArenaContext.WorldPosition(x, height))))
		flagHeight = height
	end
	if flag or not arena then
		return
	end
	if not template or not template:IsA("Model") then
		log:WarnOnce(FLAG_ASSET, "ReplicatedStorage.Assets.%s is missing: the drive step has no flag", FLAG_ASSET)
		return
	end
	local model = template:Clone()
	ArenaScale.Fit(model)
	model:PivotTo(CFrame.new(ArenaScale.Out(ArenaContext.WorldPosition(x, height))))
	model.Parent = arena
	flag, flagHeight = model, height
end

-- Wiggles the hint while the player is doing nothing, popping it again every NUDGE_SECONDS.
local function nudge(on: boolean)
	local view = parts
	if not view then
		return
	end
	on = on and view.root.Visible
	UiMotion.Wiggle(view.root, on)
	local now = os.clock()
	if on and now - nudgedAt >= NUDGE_SECONDS then
		nudgedAt = now
		UiMotion.Pop(view.root, 1.2)
		Sfx.Play("UI_Pop", 0.7, 1.1)
	end
end

local function stop()
	lesson:Cleanup()
	removeFlag()
	ArenaContext.aimLock = nil
	ArenaContext.moveAssist = 0
	assistStarted = nil
	aimStarted = false
	aimShownReported = false
	nudge(false)
	step, coaching = 0, false
	niceUntil, resultUntil, result, healthAtShot, shots = 0, 0, nil, nil, 0
	AimCoach.Reset()
	show(nil)
	paintRing(false)
end

-- Moves on to the next hint; a taught control gets its PERFECT! first. The lesson's end starts the coaching.
-- `assisted` when the lesson did the step for the player.
local function advance(assisted: boolean?)
	removeFlag()
	local name = steps[step]
	local report = if name then REPORTED[name] else nil
	if report then
		TutorialStep:Fire({ step = report, assisted = assisted == true })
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
		shots += 1
		coaching = true
		step = #steps + 1
		removeFlag()
		ArenaContext.moveAssist = 0
		assistStarted = nil
	elseif not shooting and healthAtShot ~= nil then
		local after = AimCoach.OpponentHealth() or 0
		result = if after < healthAtShot then "Hit" else "Miss"
		resultUntil = os.clock() + FirstMatchConfig.ResultSeconds
		healthAtShot = nil
	end
end

local function lessonStep(name: string)
	local elapsed = os.clock() - stepStarted
	if name == "Goal" then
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
	local giveUp = STEP_GIVE_UP[name]
	local timedOut = giveUp ~= nil and stepActive >= giveUp
	if timedOut and name ~= "Move" then
		local aim = solution()
		if name == "Aim" and aim then
			ArenaInput.SetAim(aim.angle, aim.power)
			onTarget = true
		end
		advance(true)
		return
	end
	if name == "Move" then
		local mine = ArenaContext.MyTank()
		if not mine then
			show(name)
			return
		end
		local way = towardFlag(mine)
		local held = ArenaContext.held.move
		local wrongWay = held ~= 0 and held ~= way and not assistStarted
		if held == way or assistStarted then
			droveAt = os.clock()
		end
		local driving = os.clock() - droveAt < DRIVE_GRACE_SECONDS
		show(if wrongWay then "WrongWay" elseif driving then "KeepGoing" else name)
		placeFlag()
		if wrongWay then
			wrongWayFor += tickDelta
		end
		if (timedOut or wrongWayFor >= WRONG_WAY_ASSIST_SECONDS) and not assistStarted then
			assistStarted = os.clock()
		end
		ArenaContext.moveAssist = if assistStarted then way else 0
		local stuck = assistStarted ~= nil and os.clock() - assistStarted >= ASSIST_DRIVE_SECONDS
		if math.abs(mine.x - FirstMatchConfig.DriveSpot) <= FirstMatchConfig.DriveSpotReach then
			ArenaContext.moveAssist = 0
			advance(assistStarted ~= nil)
		elseif mine.fuel <= mine.maxFuel * MOVE_FUEL_SHARE or stuck then
			advance(assistStarted ~= nil)
		end
	elseif name == "Aim" then
		local known = AimCoach.Known(ArenaContext.weaponId)
		show(if known and solution() == nil then "AimFree" else name)
		if not aimShownReported then
			aimShownReported = true
			TutorialStep:Fire({ step = "AimShown" })
		end
		if not known then
			return
		end
		local answer = solution()
		if answer and not aimStarted then
			aimStarted = true
			ArenaInput.SetAim(
				math.clamp(answer.angle - AIM_HEAD_START_ANGLE, TankConfig.AngleMin, TankConfig.AngleMax),
				math.clamp(answer.power - AIM_HEAD_START_POWER, TankConfig.PowerMin, TankConfig.PowerMax)
			)
		end
		if answer == nil then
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
		-- The aim set on AIM goes stale: a new turn resets it and changes the wind, or the player drags it off.
		local aimAt = table.find(steps, "Aim")
		if name == "Fire" and aimAt and AimCoach.Known(ArenaContext.weaponId) and solution() and not onTarget then
			goTo(aimAt)
		end
	end
end

-- The second shot, the first in wind: the ring shows it once more. A new player's match has no wind
-- (ArenaConfig.WindMinLevel), so the lesson only runs if that is ever lowered.
local function windLesson(): boolean
	local turn = ArenaContext.turn
	return coaching and shots == 1 and turn ~= nil and turn.wind ~= 0
end

-- Whose turn it is is the match header's job; the coaching only speaks on the player's own turns. Once their aim is off
-- the one that hits (they drove, or a new turn moved the bot) the ring's hint comes back until they are on it again.
local function coach()
	local offAim = solution() ~= nil and not onTarget
	show(if not ArenaContext.CanAim() then nil elseif windLesson() then "Wind" elseif offAim then "Aim" else "YourTurn")
end

local function update()
	if skipped then
		stop()
		return
	end
	local name = steps[step]
	local mine = ArenaContext.MyTank()
	if not ArenaContext.inArena or not mine or not mine.alive or (not coaching and not name) then
		stop()
		return
	end
	local now = os.clock()
	tickDelta = now - lastTick
	if ArenaContext.CanAim() and not coaching and not UiFocus.IsFocused() then
		stepActive += tickDelta
	end
	lastTick = now
	local held = ArenaContext.held
	-- Only input the step can use counts: aiming while the hint says drive still leaves it nudging.
	local busy = not ArenaContext.CanAim()
		or assistStarted ~= nil
		or held.move ~= 0
		or (name ~= "Move" and (held.angle ~= 0 or held.power ~= 0))
		or HudWeapons.IsOpen()
		or UiFocus.IsFocused()
		or ArenaContext.angle ~= lastAim.angle
		or ArenaContext.power ~= lastAim.power
		or ArenaContext.weaponId ~= lastAim.weaponId
	if busy then
		lastBusy = now
	end
	lastAim.angle, lastAim.power, lastAim.weaponId = ArenaContext.angle, ArenaContext.power, ArenaContext.weaponId
	watchShot(ArenaContext.shotActive)
	checkOnTarget()
	local aiming = ArenaContext.CanAim() and (coaching or name == "Aim" or name == "Fire")
	-- On a touch screen the arrows teach aiming too, and the ring shows bigger there. Any aim that comes near the one
	-- that hits locks onto it (ArenaInput), more readily on touch.
	ArenaContext.aimLock = if aiming then solution() else nil
	if UiFocus.IsFocused() then
		show(nil)
		paintRing(false)
		nudge(false)
		return
	end
	paintRing(aiming)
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
	local idle = now - lastBusy
	local canFire = ArenaContext.CanAim() and not ArenaContext.waitingForShot and not ArenaContext.turnSpent
	if canFire and (coaching or name == "Fire") and idle >= AUTO_FIRE_SECONDS then
		lastBusy = now
		local aim = solution()
		if aim then
			ArenaInput.SetAim(aim.angle, aim.power)
		end
		ArenaInput.Fire()
	end
	local teaching = not coaching and name ~= nil and COUNTED[name] == true and now >= niceUntil and now >= resultUntil
	nudge(teaching and idle >= NUDGE_SECONDS)
end

-- The lowest visible edge of the match header (its name labels hang below the cards), in the tutorial screen's
-- pixels; rechecked now and then, as the header changes only when players do.
local function underHeader(screen: ScreenGui): number
	local now = os.clock()
	if now - headerCheckedAt < HEADER_CHECK_SECONDS then
		return headerBottom
	end
	headerCheckedAt = now
	local root = header
	if not root or not root.Visible then
		headerBottom = 0
		return 0
	end
	local bottom = GuidePointer.ToScreen(root, screen).Y + root.AbsoluteSize.Y
	for _, item in root:GetDescendants() do
		if item:IsA("GuiObject") and item.Visible and item.AbsoluteSize.Y > 0 then
			bottom = math.max(bottom, GuidePointer.ToScreen(item, screen).Y + item.AbsoluteSize.Y)
		end
	end
	local wind = windGauge
	if wind and wind.Visible then
		bottom = math.max(bottom, GuidePointer.ToScreen(wind, screen).Y + wind.AbsoluteSize.Y)
	end
	headerBottom = bottom
	return bottom
end

local function place()
	local view = parts
	if not view or not view.root.Visible or not pointer then
		return
	end
	local root = view.root
	local touch = InputMode.IsTouch()
	local authored = view.rootSize
	root.Size = if touch
		then UDim2.fromScale(authored.X.Scale * HINT_TOUCH_SCALE, authored.Y.Scale * HINT_TOUCH_SCALE)
		else authored
	local screen = pointer.screen.AbsoluteSize
	local size = root.AbsoluteSize
	local gap = size.Y * HINT_GAP
	local top = underHeader(pointer.screen) + gap
	local hud = Loader.ArenaHudController
	local bottom = screen.Y - (if hud then hud:GetBottomInset() else 0) - gap
	local area = pointer.hole
	if not area or touch then
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.Position = UDim2.fromOffset(screen.X / 2, top)
		return
	end
	local x = GuidePointer.ClampX((area.Min.X + area.Max.X) / 2, size.X, pointer.screen, safeArea)
	if area.Min.Y - gap - size.Y >= top then
		root.AnchorPoint = Vector2.new(0.5, 1)
		root.Position = UDim2.fromOffset(x, area.Min.Y - gap)
	elseif area.Max.Y + gap + size.Y <= bottom then
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.Position = UDim2.fromOffset(x, area.Max.Y + gap)
	else
		-- No room above or below it without covering the header or the controls: back under the header.
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.Position = UDim2.fromOffset(screen.X / 2, top)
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
		matchId = nil
		stop()
		return
	end
	if matchId == data.matchId then
		return
	end
	matchId = data.matchId
	skipStep = nil
	stop()
	begin()
end

local function bind()
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local root = gui:FindFirstChild(ROOT_NAME)
	local title = root and root:FindFirstChild("title_text", true)
	local keys = root and root:FindFirstChild("keys_text", true)
	if not root or not root:IsA("GuiObject") or not title or not title:IsA("TextLabel") or not keys or not keys:IsA("TextLabel") then
		log:WarnOnce(
			`{GUI_NAME}/{ROOT_NAME}`,
			"%s/%s or its title_text/keys_text TextLabels are missing; the first match shows no tutorial steps",
			GUI_NAME,
			ROOT_NAME
		)
		return
	end
	local stepLabel = root:FindFirstChild("step_text", true)
	local ring = gui:FindFirstChild(RING_NAME)
	local ringText = ring and ring:FindFirstChild("aim_text", true)
	local ringDot = ring and ring:FindFirstChild("dot", true)
	local ringScale = ring and ring:FindFirstChildOfClass("UIScale")
	if not ring or not ring:IsA("GuiObject") then
		log:WarnOnce(RING_NAME, "%s/%s is missing; the tutorial has no aim ring", GUI_NAME, RING_NAME)
	end
	root.Visible = false
	if ring and ring:IsA("GuiObject") then
		ring.Visible = false
	end
	local ringLabel = if ringText and ringText:IsA("TextLabel") then ringText else nil
	parts = {
		root = root,
		rootSize = root.Size,
		title = title,
		keys = keys,
		step = if stepLabel and stepLabel:IsA("TextLabel") then stepLabel else nil,
		ring = if ring and ring:IsA("GuiObject") then ring else nil,
		ringText = ringLabel,
		ringTextSize = if ringLabel then ringLabel.Size else UDim2.new(),
		ringDot = if ringDot and ringDot:IsA("GuiObject") then ringDot else nil,
		ringScale = ringScale,
	}
	pointer = if gui:IsA("ScreenGui") then GuidePointer.Bind(gui) else nil
	hand = if gui:IsA("ScreenGui") then GuideHand.Bind(gui) else nil
	skip = if gui:IsA("ScreenGui")
		then GuideSkip.Bind(gui, function()
			skipped = true
			TutorialStep:Fire({ step = SKIP_STEP })
			stop()
		end)
		else nil
	task.spawn(function()
		local hud = ClientReady.WaitForGui(HUD_GUI)
		local hudRoot = hud:WaitForChild(BATTLE_HUD[1], 10)
		safeArea = if hudRoot and hudRoot:IsA("GuiObject") then hudRoot else nil
		local node: Instance? = hud
		for _, part in BATTLE_HUD do
			node = node and node:WaitForChild(part, 10)
		end
		battleHud = node
		local top: Instance? = hud
		for _, part in HEADER_PATH do
			top = top and top:WaitForChild(part, 10)
		end
		header = if top and top:IsA("GuiObject") then top else nil
		local wind: Instance? = hud
		for _, part in WIND_PATH do
			wind = wind and wind:WaitForChild(part, 10)
		end
		windGauge = if wind and wind:IsA("GuiObject") then wind else nil
	end)
	RunService.RenderStepped:Connect(place)
end

function FirstMatchController:InLesson(): boolean
	return matchId ~= nil and not skipped
end

function FirstMatchController:HintShowing(): boolean
	return parts ~= nil and parts.root.Visible
end

-- A later match's tip (MatchTipsController) in this hint, ringing `target` without dimming the battlefield; nil hides
-- it. Never while the lesson itself runs.
function FirstMatchController:ShowTip(hint: FirstMatchConfig.Hint?, target: GuiObject?)
	local view = parts
	if not view or self:InLesson() then
		return
	end
	if pointer then
		GuidePointer.Show(pointer, if hint then target else nil, false)
	end
	if not hint then
		view.root.Visible = false
		return
	end
	local keys = hintText(hint)
	setText(view.title, hint.title, true)
	setText(view.keys, keys, keys ~= "")
	if view.step then
		setText(view.step, "", false)
	end
	view.root.Visible = true
	UiMotion.Pop(view.root, 1.2)
	Sfx.Play("UI_Pop", 0.7, 1.1)
end

function FirstMatchController:Init() end

function FirstMatchController:Start()
	bind()
	RoundState.OnClientEvent:Connect(onRoundState)
end

return FirstMatchController
