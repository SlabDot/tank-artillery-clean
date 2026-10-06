--!strict
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local TankConfig = require(ReplicatedStorage.Shared.Config.TankConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local ArenaArsenal = require(script.Parent:WaitForChild("ArenaArsenal"))
local ArenaCamera = require(script.Parent:WaitForChild("ArenaCamera"))
local ArenaContext = require(script.Parent:WaitForChild("ArenaContext"))
local AimGuide = require(script.Parent:WaitForChild("AimGuide"))

local AimUpdate = Packet("AimUpdate")
local MoveIntent = Packet("MoveIntent")
local FireShot = Packet("FireShot")

local ANGLE_RATE = 45
local POWER_RATE = 35
local MOVE_REFRESH = 0.2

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
local lastMoveSend = 0
local lastSentMove = 0

local function sendAim(force: boolean?)
	local now = os.clock()
	if not force and now - lastAimSend < TankConfig.AimSendGap then
		return
	end
	lastAimSend = now
	AimUpdate:Fire({ angle = ArenaContext.angle, power = ArenaContext.power })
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

local function aimFromScreen(screenPosition: Vector3)
	local pivot, radius = AimGuide.PivotOnScreen()
	if not pivot or not ArenaContext.MyTank() or radius <= 0 then
		return
	end
	-- Input positions exclude the top bar inset; WorldToViewportPoint includes it.
	local inset = GuiService:GetGuiInset()
	local offset = Vector2.new(screenPosition.X, screenPosition.Y) + inset - pivot
	if offset.Magnitude < 1 then
		return
	end
	local degrees = math.deg(math.atan2(-offset.Y, offset.X))
	if degrees < 0 then
		degrees = if offset.X >= 0 then TankConfig.AngleMin else TankConfig.AngleMax
	end
	setAim(
		math.clamp(degrees, TankConfig.AngleMin, TankConfig.AngleMax),
		math.clamp(offset.Magnitude / radius * TankConfig.PowerMax, TankConfig.PowerMin, TankConfig.PowerMax)
	)
end

local function onInputBegan(input: InputObject, processed: boolean)
	if processed or not ArenaContext.inArena then
		return
	end
	if isPointer(input) then
		if ArenaContext.CanAim() and not ArenaContext.drag then
			ArenaContext.drag = { input = input, angle = ArenaContext.angle, power = ArenaContext.power }
			aimFromScreen(input.Position)
		end
		return
	end
	local key = input.KeyCode
	local hold = KEY_HOLDS[key]
	if hold then
		(ArenaContext.held :: any)[hold.key] = hold.value
	elseif key == Enum.KeyCode.Space or key == Enum.KeyCode.Return then
		fire()
	elseif key == Enum.KeyCode.Q then
		cycleWeapon(-1)
	elseif key == Enum.KeyCode.E then
		cycleWeapon(1)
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
		local current = ArenaContext.drag
		if current and ArenaContext.MyTank() and ArenaContext.CanAim() then
			setAim(current.angle, current.power, true)
		end
		ArenaContext.drag = nil
	elseif scale > 0 then
		ArenaCamera.Pinch(scale)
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
	if moved then
		aimFromScreen(input.Position)
	end
end

local function onInputEnded(input: InputObject)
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
	UserInputService.InputEnded:Connect(onInputEnded)
end

function ArenaInput.Step(dt: number)
	local held = ArenaContext.held
	local mine = ArenaContext.MyTank()
	if ArenaContext.IsMyTurn() and mine and mine.alive then
		if held.angle ~= 0 or held.power ~= 0 then
			local angle = ArenaContext.angle + held.angle * ANGLE_RATE * dt
			local power = ArenaContext.power + held.power * POWER_RATE * dt
			setAim(
				math.clamp(angle, TankConfig.AngleMin, TankConfig.AngleMax),
				math.clamp(power, TankConfig.PowerMin, TankConfig.PowerMax)
			)
		end
	end

	if ArenaContext.CanMove() then
		local now = os.clock()
		if held.move ~= lastSentMove or (held.move ~= 0 and now - lastMoveSend >= MOVE_REFRESH) then
			lastSentMove = held.move
			lastMoveSend = now
			MoveIntent:Fire({ dir = held.move })
		end
	elseif lastSentMove ~= 0 then
		lastSentMove = 0
		MoveIntent:Fire({ dir = 0 })
	end
end

ArenaInput.Fire = fire

function ArenaInput.SelectWeapon(id: string)
	if ArenaArsenal.IsAvailable(id, myAmmo()) then
		ArenaContext.weaponId = id
		Sfx.Play("Weapon_ConfirmedSelected")
	end
end

return ArenaInput
