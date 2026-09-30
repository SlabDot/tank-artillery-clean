--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local HudKit = require(ReplicatedStorage.Shared.Util.HudKit)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local PullRetry = require(ReplicatedStorage.Shared.Util.PullRetry)
local UIAnim = require(script.Parent:WaitForChild("UIAnim"))

local HungerState = Packet("HungerState")
local RequestHungerState = Packet("RequestHungerState")

local FILL_TWEEN = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FLASH_TWEEN = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local MOVE_TWEEN = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FED_COLOR = Color3.fromRGB(210, 114, 0)
local LOW_COLOR = Color3.fromRGB(178, 58, 32)
local GAIN_COLOR = Color3.fromRGB(246, 196, 92)
local LOW_FRACTION = 0.25
-- The readout chases the real value instead of snapping to it, so a bite of food reads as the
-- number climbing rather than as a jump cut.
local COUNT_RATE = 9
local STARVING_PULSE_GAP = 2.5

local HungerController = {}

local log = Log.new("HungerController")
local panel: Frame? = nil
local filler: Frame? = nil
local valueLabel: TextLabel? = nil
local abovePosition = UDim2.new()
local restPosition = UDim2.new()
local raised: boolean? = nil
local target = 0
local shown = 0
local maxValue = 100
local starvingNow = false
local wasLow = false
local lastStarvingPulse = 0
local answered = false
local refreshChrome: () -> () = function() end

-- The authored panel holds two same-named `Number` labels: a standing hint and the readout.
-- The readout is the one whose authored text names the bar.
local function findValueLabel(root: Instance): TextLabel?
	local fallback: TextLabel? = nil
	for _, child in root:GetChildren() do
		if not child:IsA("TextLabel") then
			continue
		end
		if string.find(child.Text, "Hunger") then
			return child
		end
		fallback = fallback or child
	end
	return fallback
end

local function setRaised(next: boolean, instant: boolean?)
	local bar = panel
	if not bar or raised == next then
		return
	end
	raised = next

	local goal = if next then abovePosition else restPosition
	if instant then
		bar.Position = goal
		return
	end
	TweenService:Create(bar, MOVE_TWEEN, { Position = goal }):Play()
end

local function colorFor(fraction: number): Color3
	return if starvingNow or fraction <= LOW_FRACTION then LOW_COLOR else FED_COLOR
end

local function fraction(): number
	return if maxValue > 0 then math.clamp(shown / maxValue, 0, 1) else 0
end

local function writeLabel()
	if valueLabel then
		valueLabel.Text = `Hunger ({math.floor(shown + 0.5)}/{math.floor(maxValue)})`
	end
end

local function paint(instant: boolean?)
	if not filler then
		return
	end
	local size = UDim2.fromScale(fraction(), 1)
	local color = colorFor(fraction())
	if instant then
		filler.Size = size
		filler.BackgroundColor3 = color
		return
	end
	TweenService:Create(filler, FILL_TWEEN, { Size = size, BackgroundColor3 = color }):Play()
end

-- Eating is the only thing that moves this bar UP, so it gets the loudest feedback the bar has:
-- a bright flash settling back to the fed colour, plus a pop.
local function flashGain()
	if filler then
		filler.BackgroundColor3 = GAIN_COLOR
		TweenService:Create(filler, FLASH_TWEEN, { BackgroundColor3 = colorFor(fraction()) }):Play()
	end
	UIAnim.Pulse(panel, 1.1)
end

local function step(delta: number)
	if shown == target then
		-- Starving is a state, not an event, so it gets a slow heartbeat rather than the one-shot
		-- pulse a threshold crossing gets.
		if starvingNow and os.clock() - lastStarvingPulse >= STARVING_PULSE_GAP then
			lastStarvingPulse = os.clock()
			UIAnim.Pulse(panel, 1.05)
		end
		return
	end

	-- Exponential chase: quick while the gap is wide, gentle as it lands, and frame-rate
	-- independent, so a 30 fps client sees the same climb as a 144 fps one.
	shown += (target - shown) * (1 - math.exp(-COUNT_RATE * delta))
	if math.abs(target - shown) < 0.05 then
		shown = target
	end

	writeLabel()
	paint()
end

local function receive(hunger: number, max: number, starving: boolean)
	local gained = answered and hunger > target + 0.01

	target = hunger
	maxValue = max
	starvingNow = starving

	if not answered then
		shown = hunger
		writeLabel()
		paint(true)
	elseif gained then
		flashGain()
	end

	-- One pulse on the way into trouble, not on every tick inside it: a bar that throbs
	-- continuously stops reading as an alert and starts reading as decoration.
	local low = starving or (if max > 0 then hunger / max else 0) <= LOW_FRACTION
	if low and not wasLow then
		UIAnim.Pulse(panel, if starving then 1.12 else 1.08)
	end
	wasLow = low
end

function HungerController:Init() end

function HungerController:Start()
	local hunger = HudKit.Panel("Hunger")
	if not hunger then
		log:Warn("Main.Hunger not found; controller idle")
		return
	end
	panel = hunger

	local group = hunger:FindFirstChild("CanvasGroup")
	local found = group and group:FindFirstChild("Filler")
	filler = if found and found:IsA("Frame") then found else nil
	valueLabel = findValueLabel(hunger)
	if not filler then
		log:Warn("Main.Hunger.CanvasGroup.Filler not found; the bar will not move")
	end

	abovePosition = hunger.Position
	local hotbar = HudKit.Panel("Hotbar")
	restPosition = if hotbar then UDim2.new(hunger.Position.X, hotbar.Position.Y) else hunger.Position

	hunger.Visible = false
	refreshChrome = UIAnim.Chrome(hunger, function()
		return answered
	end)

	local Hotbar = Loader.HotbarController
	if Hotbar then
		Hotbar.ItemsChanged:Connect(function(count: number)
			setRaised(count > 0)
		end)
	end
	setRaised(Hotbar ~= nil and Hotbar:HasItems(), true)

	HungerState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" or type(data.hunger) ~= "number" or type(data.max) ~= "number" then
			return
		end
		receive(data.hunger, data.max, data.starving == true)
		answered = true
		-- Not gated on being in a round: RoundService doesn't put anyone in a match yet.
		refreshChrome()
	end)

	RunService.RenderStepped:Connect(step)

	PullRetry.Run(RequestHungerState, function()
		return answered
	end, "HungerController")
end

return HungerController
