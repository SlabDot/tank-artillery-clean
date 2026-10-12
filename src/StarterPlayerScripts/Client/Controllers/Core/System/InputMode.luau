--!strict
-- What the player is playing with right now: "Gamepad", "Touch" or "Keyboard" (mouse and keyboard). It follows
-- UserInputService.PreferredInput, so a pad picked up on a PC (or a keyboard plugged into a console) switches it.
-- Prompts, hints, button glyphs and touch-only controls read it rather than guessing from the device.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Signal = require(ReplicatedStorage.Packages.Signal)

export type Mode = "Gamepad" | "Touch" | "Keyboard"

local InputMode = {}

-- Fires with the new mode whenever it changes.
InputMode.Changed = Signal.new()

local function read(): Mode
	local preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.Gamepad or preferred == Enum.PreferredInput.MicroGamepad then
		return "Gamepad"
	elseif preferred == Enum.PreferredInput.Touch then
		return "Touch"
	end
	return "Keyboard"
end

local current: Mode = read()

UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	local mode: Mode = read()
	if mode ~= current then
		current = mode
		InputMode.Changed:Fire(mode)
	end
end)

function InputMode.Get(): Mode
	return current
end

function InputMode.IsGamepad(): boolean
	return current == "Gamepad"
end

function InputMode.IsTouch(): boolean
	return current == "Touch"
end

return InputMode
