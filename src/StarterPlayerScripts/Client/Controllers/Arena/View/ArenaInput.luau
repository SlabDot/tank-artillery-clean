--!strict
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local TankConfig = require("@game/ReplicatedStorage/Shared/Config/Match/TankConfig")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local ArenaArsenal = require("./ArenaArsenal")
local ArenaCamera = require("./ArenaCamera")
local ArenaContext = require("./ArenaContext")
local AimGuide = require("./AimGuide")
local HudWeapons = require("../Hud/HudWeapons")
local InputMode = require("../../Core/System/InputMode")

local AimUpdate = Packet("AimUpdate")
local MoveIntent = Packet("MoveIntent")
local FireShot = Packet("FireShot")

-- Degrees and power points a second once a key is held: slow enough to stop on a number by eye.
local ANGLE_RATE = 20
local POWER_RATE = 20
-- A press moves the aim exactly one degree or power point; only a press held this long sweeps it at the rates above.
-- Sweeping from the first frame turned a quick tap into a jump of two or three, so odd numbers could not be hit.
local AIM_REPEAT_DELAY = 0.3
local MOVE_REFRESH = 0.2

-- The gamepad: left stick drives, right stick aims (sideways turns the barrel, up and down sets power), the D-pad
-- nudges the angle, A fires, LB/RB switch weapon, LT/RT zoom out and in, Y opens the weapons, X the scoreboard and
-- D-pad down the stickers (B closing them is GamepadController's). Start and D-pad up belong to Roblox and the top
-- bar.
local STICK_DEADZONE = 0.2
-- The server only takes -1, 0 or 1 to drive, so the stick drives once pushed this far.
local DRIVE_THRESHOLD = 0.45
local DPAD_AIM = 0.35
local TRIGGER_DEADZONE = 0.1
-- A drag shorter than this many pixels is a tap, and sets nothing.
local DRAG_DEADZONE = 10
-- A dragged aim this close to ArenaContext.aimLock (degrees, power points) locks onto it.
local SNAP_ANGLE = 4
local SNAP_POWER = 5
-- A finger is less exact than a mouse, so a touch drag snaps from further out.
local TOUCH_SNAP_ANGLE = 9
local TOUCH_SNAP_POWER = 12
-- Zoom steps (mouse-wheel notches) per second with a trigger fully pulled.
local TRIGGER_ZOOM_RATE = 4
-- Screen pixels a second the view pans with the right stick fully pushed, when the stick is not aiming (off your
-- turn, or with the stick held in).
local PAD_PAN_RATE = 900
local PAD_ACTIONS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.ButtonA] = "Fire",
	[Enum.KeyCode.ButtonL1] = "PreviousWeapon",
	[Enum.KeyCode.ButtonR1] = "NextWeapon",
	[Enum.KeyCode.ButtonY] = "Weapons",
	[Enum.KeyCode.ButtonX] = "Scoreboard",
	[Enum.KeyCode.DPadDown] = "Stickers",
}

-- The view is dragged around the map by a press that is not aiming (one finger or the left button off your turn),
-- by the right button at any time, and by two fingers (which also pinch-zoom).
local PAN_BUTTON = Enum.UserInputType.MouseButton2

-- Opens the emote panel; works while spectating too, when the HUD's emote button is hidden.
local STICKER_KEY = Enum.KeyCode.T

local KEY_HOLDS: { [Enum.KeyCode]: { key: string, value: number } } = {
	[Enum.KeyCode.A] = { key = "move", value = -1 },
	[Enum.KeyCode.D] = { key = "move", value = 1 },
	[Enum.KeyCode.Left] = { key = "angle", value = 1 },
	[Enum.KeyCode.Right] = { key = "angle", value = -1 },
	[Enum.KeyCode.Up] = { key = "power", value = 1 },
	[Enum.KeyCode.Down] = { key = "power", value = -1 },
}

local ArenaInput = {}

local lastAimSend = 0
local lastSentWeapon = ""
local lastMoveSend = 0
local lastSentMove = 0
-- What the pad is doing now, and what it last wrote into ArenaContext.held (so a key held at the same time is
-- never cleared by the pad letting go).
local pad = { driveX = 0, aimX = 0, aimY = 0, nudge = 0, zoomIn = 0, zoomOut = 0, look = false }
local padHeld: { [string]: number } = { move = 0, angle = 0, power = 0 }
-- When each aim key's current press began, and which way it pushes.
local aimPress: { [string]: { at: number, dir: number }? } = {}
local pan: { input: InputObject, at: Vector2 }? = nil
local touches: { [InputObject]: Vector2 } = {}
local touchMiddle: Vector2? = nil

local function sendAim(force: boolean?)
	local now = os.clock()
	if not force and now - lastAimSend < TankConfig.AimSendGap then
		return
	end
	lastAimSend = now
	lastSentWeapon = ArenaContext.weaponId
	AimUpdate:Fire({ angle = ArenaContext.angle, power = ArenaContext.power, weaponId = ArenaContext.weaponId })
end

local function setAim(angle: number, power: number, force: boolean?)
	if math.floor(angle) ~= math.floor(ArenaContext.angle) then
		Sfx.Play("Angle_Adjust")
	end
	local mine = ArenaContext.MyTank()
	ArenaContext.angle, ArenaContext.power = angle, power
	if mine then
		mine.angle, mine.power = angle, power
	end
	sendAim(force)
end

local function fire()
	if not ArenaContext.IsMyTurn() or ArenaContext.waitingForShot then
		return
	end
	ArenaContext.waitingForShot = true
	FireShot:Fire({ angle = ArenaContext.angle, power = ArenaContext.power, weaponId = ArenaContext.weaponId })
end

local function driveInput(move: number): number
	return if move ~= 0 then move else ArenaContext.moveAssist
end

local function myAmmo(): { [string]: number }
	local mine = ArenaContext.MyTank()
	return if mine then mine.ammo else {}
end

local function cycleWeapon(step: number)
	local id = ArenaArsenal.Cycle(ArenaContext.weaponId, step, myAmmo())
	if id and id ~= ArenaContext.weaponId then
		ArenaContext.weaponId = id
		Sfx.Play("Weapon_ConfirmedSelected")
	end
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- Input positions exclude the top bar inset; WorldToViewportPoint (the pivot and handle) includes it.
local function viewport(screenPosition: Vector3): Vector2
	return Vector2.new(screenPosition.X, screenPosition.Y) + GuiService:GetGuiInset()
end

-- Aims so the aim's own point lands on `point` (viewport pixels).
local function aimToward(point: Vector2)
	local pivot, radius = AimGuide.PivotOnScreen()
	if not pivot or not ArenaContext.MyTank() or radius <= 0 then
		return
	end
	local offset = point - pivot
	if offset.Magnitude < 1 then
		return
	end
	local degrees = math.deg(math.atan2(-offset.Y, offset.X))
	if degrees < -90 then
		degrees += 360
	end
	-- Whole numbers, so a drag reads as the readout shows it and a wobble never lands on 54.6.
	local angle = math.clamp(math.round(degrees), TankConfig.AngleMin, TankConfig.AngleMax)
	local power = math.clamp(
		math.round(offset.Magnitude / radius * TankConfig.PowerMax),
		TankConfig.PowerMin,
		TankConfig.PowerMax
	)
	local lock = ArenaContext.aimLock
	local touch = InputMode.IsTouch()
	local snapAngle = if touch then TOUCH_SNAP_ANGLE else SNAP_ANGLE
	local snapPower = if touch then TOUCH_SNAP_POWER else SNAP_POWER
	if lock and math.abs(angle - lock.angle) <= snapAngle and math.abs(power - lock.power) <= snapPower then
		angle, power = lock.angle, lock.power
	end
	setAim(angle, power)
end

local function pointerAt(input: InputObject): Vector2
	return Vector2.new(input.Position.X, input.Position.Y)
end

-- The middle of the two fingers down, or nil unless exactly two are.
local function twoFingerMiddle(): Vector2?
	local sum, count = Vector2.zero, 0
	for _, at in touches do
		sum += at
		count += 1
	end
	return if count == 2 then sum / 2 else nil
end

local function isGamepad(input: InputObject): boolean
	return string.sub(input.UserInputType.Name, 1, 7) == "Gamepad"
end

local function deadzone(value: number): number
	return if math.abs(value) < STICK_DEADZONE then 0 else value
end

local function setPadHold(key: string, value: number)
	local before = padHeld[key]
	if before == value then
		return
	end
	padHeld[key] = value
	local held = ArenaContext.held :: any
	if value ~= 0 or held[key] == before then
		held[key] = value
	end
	-- Like letting go of a drag: everyone else sees where the aim settled.
	if value == 0 and key ~= "move" then
		sendAim(true)
	end
end

-- Turns the pad's sticks and D-pad into held drive and aim. While a menu has the pad's selection, the sticks
-- belong to it.
local function refreshPad()
	local free = GuiService.SelectedObject == nil
	local drive = if free and math.abs(pad.driveX) >= DRIVE_THRESHOLD then math.sign(pad.driveX) else 0
	local aiming = free and not pad.look
	local angle = if free then (if aiming and pad.aimX ~= 0 then -pad.aimX else pad.nudge) else 0
	setPadHold("move", drive)
	setPadHold("angle", angle)
	setPadHold("power", if aiming then pad.aimY else 0)
end

local function toggleWeapons()
	HudWeapons.SetGridOpen(not HudWeapons.IsOpen())
end

local function onPadAction(action: string)
	if action == "Fire" then
		fire()
	elseif action == "PreviousWeapon" then
		cycleWeapon(-1)
	elseif action == "NextWeapon" then
		cycleWeapon(1)
	elseif action == "Weapons" then
		toggleWeapons()
	elseif action == "Scoreboard" then
		Loader.MatchStatsController:Toggle()
	elseif action == "Stickers" then
		Loader.StickerController:Toggle()
	end
end

local function onPadChanged(input: InputObject)
	if not ArenaContext.inArena or not isGamepad(input) then
		return
	end
	local key, position = input.KeyCode, input.Position
	if key == Enum.KeyCode.Thumbstick1 then
		pad.driveX = position.X
	elseif key == Enum.KeyCode.Thumbstick2 then
		pad.aimX, pad.aimY = deadzone(position.X), deadzone(position.Y)
	elseif key == Enum.KeyCode.ButtonL2 then
		pad.zoomOut = position.Z
	elseif key == Enum.KeyCode.ButtonR2 then
		pad.zoomIn = position.Z
	else
		return
	end
	refreshPad()
end

local function onPadButton(input: InputObject, processed: boolean, down: boolean)
	local key = input.KeyCode
	local sideways = key == Enum.KeyCode.DPadLeft or key == Enum.KeyCode.DPadRight
	if sideways and ArenaContext.Spectating() then
		if down and not processed then
			ArenaContext.CycleFollow(if key == Enum.KeyCode.DPadLeft then -1 else 1)
		end
		return
	end
	if key == Enum.KeyCode.ButtonR3 then
		pad.look = down and not processed
		refreshPad()
		return
	end
	if sideways then
		local value = if key == Enum.KeyCode.DPadLeft then DPAD_AIM else -DPAD_AIM
		if down and not processed then
			pad.nudge = value
		elseif not down and pad.nudge == value then
			pad.nudge = 0
		end
		refreshPad()
		return
	end
	local action = PAD_ACTIONS[key]
	-- While a menu has the pad's selection, its buttons get A and the rest.
	if down and action and not processed then
		onPadAction(action)
	end
end

local function onInputBegan(input: InputObject, processed: boolean)
	if not ArenaContext.inArena then
		return
	end
	if isGamepad(input) then
		onPadButton(input, processed, true)
		return
	end
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.Touch then
		touches[input] = pointerAt(input)
		touchMiddle = twoFingerMiddle()
	end
	if input.UserInputType == PAN_BUTTON or (isPointer(input) and not ArenaContext.CanAim()) then
		if not pan then
			pan = { input = input, at = pointerAt(input) }
		end
		return
	end
	if isPointer(input) then
		-- The aim is measured from the tank to the pointer: once a drag is under way the aim's own point sits
		-- under the finger, so the arc passes through it wherever it is dragged. (An aim set from the drag's own
		-- direction and length jumped to a tiny random one the moment it began; one nudged from where the press
		-- landed felt detached from the tank.) A press that never moves changes nothing.
		if ArenaContext.CanAim() and not ArenaContext.drag then
			ArenaContext.drag = {
				input = input,
				angle = ArenaContext.angle,
				power = ArenaContext.power,
				grab = viewport(input.Position),
			}
		end
		return
	end
	local key = input.KeyCode
	local hold = KEY_HOLDS[key]
	if hold then
		(ArenaContext.held :: any)[hold.key] = hold.value
	elseif key == Enum.KeyCode.Space or key == Enum.KeyCode.Return then
		fire()
	elseif (key == Enum.KeyCode.Q or key == Enum.KeyCode.E) and ArenaContext.Spectating() then
		ArenaContext.CycleFollow(if key == Enum.KeyCode.Q then -1 else 1)
	elseif key == Enum.KeyCode.Q then
		cycleWeapon(-1)
	elseif key == Enum.KeyCode.E then
		cycleWeapon(1)
	elseif key == STICKER_KEY then
		Loader.StickerController:Toggle()
	end
end

local function onWheel(input: InputObject, processed: boolean)
	if processed or not ArenaContext.inArena or input.UserInputType ~= Enum.UserInputType.MouseWheel then
		return
	end
	ArenaCamera.WheelZoom(input.Position.Z)
end

local function onPinch(scale: number, state: Enum.UserInputState, processed: boolean)
	if processed or not ArenaContext.inArena then
		return
	end
	if state == Enum.UserInputState.Begin then
		ArenaCamera.BeginPinch()
		pan = nil
		local current = ArenaContext.drag
		if current and ArenaContext.MyTank() and ArenaContext.CanAim() then
			setAim(current.angle, current.power, true)
		end
		ArenaContext.drag = nil
	elseif scale > 0 then
		ArenaCamera.Pinch(scale)
	end
end

local function onPanMoved(input: InputObject)
	if input.UserInputType == Enum.UserInputType.Touch and touches[input] then
		touches[input] = pointerAt(input)
		local middle = twoFingerMiddle()
		if middle and touchMiddle then
			ArenaCamera.Pan(middle - touchMiddle)
		end
		touchMiddle = middle
		if middle then
			return
		end
	end
	local current = pan
	if not current then
		return
	end
	local mouse = current.input.UserInputType ~= Enum.UserInputType.Touch
	if input == current.input or (mouse and input.UserInputType == Enum.UserInputType.MouseMovement) then
		local at = pointerAt(input)
		ArenaCamera.Pan(at - current.at)
		current.at = at
	end
end

local function onDragMoved(input: InputObject)
	local current = ArenaContext.drag
	if not current or not ArenaContext.CanAim() then
		return
	end
	local dragType = current.input.UserInputType
	local moved = input == current.input
		or (dragType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)
	if not moved then
		return
	end
	local at = viewport(input.Position)
	if (at - current.grab).Magnitude >= DRAG_DEADZONE then
		aimToward(at)
	end
end

local function onInputEnded(input: InputObject)
	if isGamepad(input) then
		onPadButton(input, false, false)
		if input.KeyCode == Enum.KeyCode.ButtonL2 or input.KeyCode == Enum.KeyCode.ButtonR2 then
			onPadChanged(input)
		end
		return
	end
	touches[input] = nil
	touchMiddle = twoFingerMiddle()
	local panning = pan
	local panType = panning and panning.input.UserInputType
	if panning and (input == panning.input or (panType ~= Enum.UserInputType.Touch and input.UserInputType == panType)) then
		pan = nil
	end
	local current = ArenaContext.drag
	local released = current ~= nil
		and (
			input == current.input
			or (
				current.input.UserInputType == Enum.UserInputType.MouseButton1
				and input.UserInputType == Enum.UserInputType.MouseButton1
			)
		)
	if released then
		ArenaContext.drag = nil
		sendAim(true)
	end
	local hold = KEY_HOLDS[input.KeyCode]
	local held = ArenaContext.held :: any
	if hold and held[hold.key] == hold.value then
		held[hold.key] = 0
	end
end

function ArenaInput.Connect()
	UserInputService.InputBegan:Connect(onInputBegan)
	UserInputService.InputChanged:Connect(onWheel)
	UserInputService.TouchPinch:Connect(function(_, scale, _, state, processed)
		onPinch(scale, state, processed)
	end)
	UserInputService.InputChanged:Connect(onDragMoved)
	UserInputService.InputChanged:Connect(onPanMoved)
	UserInputService.InputChanged:Connect(onPadChanged)
	UserInputService.InputEnded:Connect(onInputEnded)
	-- A menu taking or giving back the pad's selection hands the sticks over.
	GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(refreshPad)
end

-- Stops a held arrow on `target` when this step would carry the aim onto or past it; from the target itself the
-- arrow moves freely, so the player can still aim elsewhere.
local function lockOn(from: number, to: number, target: number, key: string): number
	if math.floor(from + 0.5) == target or (from - target) * (to - target) > 0 then
		return to
	end
	(ArenaContext.held :: any)[key] = 0
	return target
end

-- The aim value after this frame of `key` held `dir`: one whole step on the press, a sweep once held.
local function aimStep(key: string, value: number, dir: number, sweep: number): number
	if dir == 0 then
		aimPress[key] = nil
		return value
	end
	local way = if dir > 0 then 1 else -1
	local press = aimPress[key]
	if not press or press.dir ~= way then
		aimPress[key] = { at = os.clock(), dir = way }
		return math.floor(value + 0.5) + way
	end
	if os.clock() - press.at < AIM_REPEAT_DELAY then
		return value
	end
	return value + dir * sweep
end

function ArenaInput.Step(dt: number)
	local zoom = (if pad.zoomIn > TRIGGER_DEADZONE then pad.zoomIn else 0)
		- (if pad.zoomOut > TRIGGER_DEADZONE then pad.zoomOut else 0)
	if zoom ~= 0 and ArenaContext.inArena then
		ArenaCamera.WheelZoom(zoom * TRIGGER_ZOOM_RATE * dt)
	end
	local stickFree = GuiService.SelectedObject == nil and (pad.look or not ArenaContext.CanAim())
	if ArenaContext.inArena and stickFree and (pad.aimX ~= 0 or pad.aimY ~= 0) then
		ArenaCamera.Pan(Vector2.new(-pad.aimX, pad.aimY) * PAD_PAN_RATE * dt)
	end
	local held = ArenaContext.held
	for _, key in { "angle", "power" } do
		if (held :: any)[key] == 0 then
			aimPress[key] = nil
		end
	end
	local mine = ArenaContext.MyTank()
	if not ArenaContext.IsMyTurn() then
		lastSentWeapon = ""
	end
	if ArenaContext.IsMyTurn() and mine and mine.alive then
		-- Teammates draw this player's arc for the held weapon, however it was picked.
		if ArenaContext.weaponId ~= lastSentWeapon then
			sendAim(true)
		end
		if held.angle ~= 0 or held.power ~= 0 then
			local angle = aimStep("angle", ArenaContext.angle, held.angle, ANGLE_RATE * dt)
			local power = aimStep("power", ArenaContext.power, held.power, POWER_RATE * dt)
			local lock = ArenaContext.aimLock
			if lock then
				angle = lockOn(ArenaContext.angle, angle, lock.angle, "angle")
				power = lockOn(ArenaContext.power, power, lock.power, "power")
			end
			setAim(
				math.clamp(angle, TankConfig.AngleMin, TankConfig.AngleMax),
				math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
			)
		end
	end

	if ArenaContext.CanMove() then
		local now = os.clock()
		local move = driveInput(held.move)
		if move ~= lastSentMove or (move ~= 0 and now - lastMoveSend >= MOVE_REFRESH) then
			lastSentMove = move
			lastMoveSend = now
			MoveIntent:Fire({ dir = move })
		end
	elseif lastSentMove ~= 0 then
		lastSentMove = 0
		MoveIntent:Fire({ dir = 0 })
	end
end

ArenaInput.Fire = fire

function ArenaInput.SetAim(angle: number, power: number)
	setAim(angle, power, true)
end

function ArenaInput.SelectWeapon(id: string)
	if ArenaArsenal.IsAvailable(id, myAmmo()) then
		ArenaContext.weaponId = id
		Sfx.Play("Weapon_ConfirmedSelected")
	end
end

return ArenaInput
