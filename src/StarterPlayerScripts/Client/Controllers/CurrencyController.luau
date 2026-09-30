--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local Format = require(ReplicatedStorage.Shared.Util.Format)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local UIKit = require(ReplicatedStorage.Shared.Util.UIKit)

local player = Players.LocalPlayer

local CurrencyController = {}

-- Throttled so a burst of changes reads as one flash.
local POP_THROTTLE = 0.25
local GAIN_COLOR = Color3.fromRGB(120, 255, 120)
local SPEND_COLOR = Color3.fromRGB(255, 120, 110)

local juiceLabel: TextLabel? = nil
local baseTextColor: Color3? = nil
local lastPopAt = 0

-- UITweenController drives this icon's idle bob, so the punch on a balance change goes
-- through :PopIcon rather than a tween of our own — one owner for that icon's motion.
local juiceIcon: GuiObject? = nil

-- Bind the juice to the FRONT face of the kit's two-layer label pair — tinting the outer
-- shadow layer instead just muddies the outline and reads as nothing.
local function setupJuice(label: TextLabel)
	local front = UIKit.FrontLabel(label)
	juiceLabel = front
	baseTextColor = front and front.TextColor3 or nil
end

-- Per session. Thresholds already met at join are seeded as done so returning players aren't
-- congratulated for what they already had.
local MILESTONES = { 1e3, 5e3, 15e3, 40e3, 100e3 }
local milestoneDone: { [number]: boolean } = {}

local function seedMilestones(balance: number)
	for _, milestone in ipairs(MILESTONES) do
		if balance >= milestone then milestoneDone[milestone] = true end
	end
end

local function checkMilestones(balance: number)
	local best: number? = nil
	for _, milestone in ipairs(MILESTONES) do
		if balance >= milestone and not milestoneDone[milestone] then
			milestoneDone[milestone] = true
			best = milestone
		end
	end
	if not best then return end

	local SFXController = Loader.SFXController
	if SFXController and typeof(SFXController.Play) == "function" then
		pcall(function() SFXController:Play("Success") end)
	end
	local Notif = Loader.NotificationController
	if Notif and typeof(Notif.Show) == "function" then
		pcall(function() Notif:Show("New record! " .. Format.Short(best :: number), "success") end)
	end
end

local function juice(gained: boolean)
	local now = os.clock()
	if now - lastPopAt < POP_THROTTLE then return end
	lastPopAt = now

	local UITween = Loader.UITweenController
	if juiceIcon and UITween and typeof(UITween.PopIcon) == "function" then
		UITween:PopIcon(juiceIcon)
	end

	if juiceLabel and baseTextColor then
		juiceLabel.TextColor3 = gained and GAIN_COLOR or SPEND_COLOR
		TweenService:Create(juiceLabel, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			TextColor3 = baseTextColor,
		}):Play()
	end
end

function CurrencyController:Init() end

function CurrencyController:Start()
	local playerGui = player:WaitForChild("PlayerGui", 30) :: Instance?
	if not playerGui then
		warn("[CurrencyController] PlayerGui not found")
		return
	end

	local hud = playerGui:WaitForChild("HUD", 30) :: Instance?
	if not hud then
		warn("[CurrencyController] HUD not found in PlayerGui")
		return
	end

	-- The kit's "Bananas" frame names stay until the Studio lane renames them.
	local currencyLabel = UIKit.ResolveLabel(hud, { "Currencys", "Bananas", "Quantity" })
	if not currencyLabel then
		warn("[CurrencyController] Currencys.Bananas.Quantity label not found")
	end

	-- The kit authors this icon at a fixed pixel size inside a scale-sized pill, so it overflowed on small viewports.
	local currencyIcon = UIKit.Resolve(hud, { "Currencys", "Bananas", "Icon" })
	if currencyIcon and currencyIcon:IsA("ImageLabel") then
		currencyIcon.AnchorPoint = Vector2.new(0.5, 0.5)
		currencyIcon.Position = UDim2.fromScale(0.144, 0.5)
		currencyIcon.Size = UDim2.fromScale(1, 0.967)
		currencyIcon.ScaleType = Enum.ScaleType.Fit
		local ratio = currencyIcon:FindFirstChildOfClass("UIAspectRatioConstraint")
			or Instance.new("UIAspectRatioConstraint")
		ratio.AspectRatio = 1
		ratio.DominantAxis = Enum.DominantAxis.Height
		ratio.Parent = currencyIcon
		juiceIcon = currencyIcon
	end

	local playerData = ClientReady.GetPlayerData() :: Instance?
	if not playerData then
		return
	end

	local currencyValue = playerData:WaitForChild("Currency", 10)
	if not (currencyValue and currencyValue:IsA("NumberValue")) then
		warn("[CurrencyController] PlayerData.Currency NumberValue not found")
		return
	end

	if currencyLabel then setupJuice(currencyLabel) end
	local lastValue = currencyValue.Value
	seedMilestones(lastValue)

	-- Gains count up; spends snap so a price reads as paid the instant you press the button.
	local ROLL_TIME = 0.75
	local displayed = lastValue
	local rollFrom, rollTo, rollStart = lastValue, lastValue, 0
	local rollConn: RBXScriptConnection? = nil

	-- Always through UIKit.SetText: the label is a shadow + face pair, and .Text alone leaves the old value behind.
	local function draw(value: number)
		UIKit.SetText(currencyLabel, Format.Short(math.floor(value + 0.5)))
	end

	local function stopRoll()
		if rollConn then
			rollConn:Disconnect()
			rollConn = nil
		end
	end

	local function rollStep()
		local t = (os.clock() - rollStart) / ROLL_TIME
		if t >= 1 then
			displayed = rollTo
			draw(displayed)
			stopRoll()
			return
		end
		local eased = TweenService:GetValue(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		displayed = rollFrom + (rollTo - rollFrom) * eased
		draw(displayed)
	end

	local function updateCurrency()
		local value = currencyValue.Value
		if value ~= lastValue then
			local gained = value > lastValue
			juice(gained)
			if gained then checkMilestones(value) end
			lastValue = value

			if gained then
				-- Re-aim an in-flight roll at the new total rather than restarting: two
				-- payouts landing together should keep climbing, not stutter.
				rollFrom = displayed
				rollTo = value
				rollStart = os.clock()
				if not rollConn then
					rollConn = RunService.RenderStepped:Connect(rollStep)
				end
				return
			end
		end

		stopRoll()
		displayed = value
		draw(value)
	end
	updateCurrency()
	currencyValue.Changed:Connect(updateCurrency)
end

return CurrencyController
