--!strict
-- Big panels "take focus": the world blurs and every registered HUD part slides off screen until the
-- last focused panel closes; an invisible catcher closes the panels when the player clicks outside them. Panels call Focus/Unfocus
-- with their own key; HUD controllers register the frames that should move out of the way.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local BLUR_SIZE = 18
-- Above the HUDs (0 to 10), below the panels (20), so clicks outside a panel land on the catcher.
local SHADE_ORDER = 15
local IN_SECONDS = 0.3
local OUT_SECONDS = 0.35
local ENTER_SECONDS = 0.5
local ENTER_STAGGER = 0.06

type Part = { frame: GuiObject, home: UDim2, away: UDim2 }

local UiFocus = {}

-- Each holder's value is how it closes when the shade is clicked; `true` means it cannot be dismissed that way.
local holders: { [string]: (() -> ()) | boolean } = {}
-- Holders that keep the world sharp, because the panel shows something in it (the lobby tank).
local sharp: { [string]: boolean } = {}
local parts: { Part } = {}
local peeks: { [GuiObject]: number } = {}
local waiting: { () -> () } = {}
local focused = false
local blurred = false
local blur: BlurEffect? = nil
local shade: Frame? = nil

local function getBlur(): BlurEffect
	local effect = blur
	if not effect or not effect.Parent then
		local created = Instance.new("BlurEffect")
		created.Name = "UiFocusBlur"
		created.Size = 0
		created.Parent = Lighting
		effect = created
		blur = created
	end
	return effect :: BlurEffect
end

local function tween(target: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle)
	TweenService:Create(target, TweenInfo.new(seconds, style, Enum.EasingDirection.Out), props):Play()
end

local function dismiss()
	for _, close in table.clone(holders) do
		if type(close) == "function" then
			close()
		end
	end
end

local function getShade(): Frame
	local existing = shade
	if existing and existing.Parent then
		return existing
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "FocusShade"
	gui.DisplayOrder = SHADE_ORDER
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	local frame = Instance.new("TextButton")
	frame.Name = "Shade"
	frame.Text = ""
	frame.AutoButtonColor = false
	frame.BorderSizePixel = 0
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.Visible = false
	-- A screen-sized button a gamepad's selection could land on, where A would close everything.
	frame.Selectable = false
	frame.Activated:Connect(dismiss)
	frame.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	shade = frame :: any
	return frame :: any
end


-- Phones keep the dark shade but skip the blur, a full-screen effect redrawn every frame it is up.
local BLUR_ALLOWED = not (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled)

local function wantsBlur(): boolean
	if not BLUR_ALLOWED then
		return false
	end
	for key in holders do
		if not sharp[key] then
			return true
		end
	end
	return false
end

local function apply()
	local wantBlur = wantsBlur()
	if wantBlur ~= blurred then
		blurred = wantBlur
		tween(getBlur(), IN_SECONDS, { Size = if wantBlur then BLUR_SIZE else 0 }, Enum.EasingStyle.Quad)
	end
	local want = next(holders) ~= nil
	if want == focused then
		return
	end
	focused = want
	getShade().Visible = want
	for _, part in parts do
		if want then
			tween(part.frame, IN_SECONDS, { Position = part.home + part.away }, Enum.EasingStyle.Quad)
		else
			-- No overshoot: a springy return makes every HUD part wobble past its spot at once.
			tween(part.frame, OUT_SECONDS, { Position = part.home }, Enum.EasingStyle.Quint)
		end
	end
	if not want then
		local ready = waiting
		waiting = {}
		for _, callback in ready do
			task.spawn(callback)
		end
	end
end

-- `away` is the offset the frame slides by while a panel has focus (e.g. UDim2.fromScale(0, 1) = down).
function UiFocus.RegisterHud(frame: GuiObject, away: UDim2)
	table.insert(parts, { frame = frame, home = frame.Position, away = away })
end

-- `onDismiss` closes this holder when the player clicks the shade outside the panel; `keepSharp` skips the blur.
function UiFocus.Focus(key: string, onDismiss: (() -> ())?, keepSharp: boolean?)
	holders[key] = onDismiss or true
	sharp[key] = keepSharp == true
	apply()
end

-- Deferred so that swapping one panel for another (close then open) never flickers the HUD back in.
function UiFocus.Unfocus(key: string)
	holders[key] = nil
	sharp[key] = nil
	task.defer(apply)
end

-- Slides every registered HUD part in from where it hides, one after another (the lobby coming back).
function UiFocus.SlideIn()
	if focused then
		return
	end
	for index, part in parts do
		part.frame.Position = part.home + part.away
		task.delay((index - 1) * ENTER_STAGGER, function()
			if not focused then
				tween(part.frame, ENTER_SECONDS, { Position = part.home }, Enum.EasingStyle.Back)
			end
		end)
	end
end

-- Brings one registered HUD part back for `seconds` while a panel has focus (the medal counter catching a reward),
-- then tucks it away again if the panel is still open.
function UiFocus.Peek(frame: GuiObject, seconds: number)
	if not focused then
		return
	end
	for _, part in parts do
		if part.frame == frame then
			peeks[frame] = (peeks[frame] or 0) + 1
			local token = peeks[frame]
			tween(frame, IN_SECONDS, { Position = part.home }, Enum.EasingStyle.Back)
			task.delay(seconds, function()
				if focused and peeks[frame] == token then
					tween(frame, IN_SECONDS, { Position = part.home + part.away }, Enum.EasingStyle.Quad)
				end
			end)
			return
		end
	end
end

function UiFocus.IsFocused(): boolean
	return focused
end

-- True while `key` holds focus (one particular panel or popup rather than any).
function UiFocus.Holds(key: string): boolean
	return holders[key] ~= nil
end

-- True when something holds focus that `allowed` does not pass (focus held only by allowed keys counts as clear).
function UiFocus.HeldBeyond(allowed: (key: string) -> boolean): boolean
	for key in holders do
		if not allowed(key) then
			return true
		end
	end
	return false
end

-- Runs `callback` now, or once the last panel closes and the HUD starts sliding back.
function UiFocus.WhenClear(callback: () -> ())
	if not focused and next(holders) == nil then
		callback()
		return
	end
	table.insert(waiting, callback)
end

return UiFocus
