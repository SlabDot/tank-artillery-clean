--!strict
-- A claimed reward card answers: it pops and its shine sweeps across, and any Medals it paid fly out of it into the
-- lobby HUD's medal counter, which peeks in over an open panel to catch them. The coins are copies of the authored
-- `LobbyCoinFly.coin`.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local ClientReady = require(ReplicatedStorage.Shared.Util.Core.ClientReady)
local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)
local UiFocus = require(script.Parent:WaitForChild("UiFocus"))
local UiMotion = require(script.Parent:WaitForChild("UiMotion"))

local FLY_GUI = "LobbyCoinFly"
local COIN_NAME = "coin"
local HUD_GUI = "LobbyHud"
local HUD_ROOT = "HUD_3"
local COUNTER_PART = "Container_Up"
local COUNTER_NAME = "number_background"
local SHINE_NAME = "shine"
-- A Medals rise this soon after a claim is that claim's pay.
local EXPECT_SECONDS = 4
local MEDALS_PER_COIN = 15
local MIN_COINS, MAX_COINS = 4, 12
local BURST_SECONDS = 0.25
local BURST_SPREAD = 70
local FLY_SECONDS = 0.55
local FLY_STAGGER = 0.05
local LANDED_SIZE = 24
local PEEK_SECONDS = 2
local CARD_POP = 1.12
local COUNTER_POP = 1.15
local SHINE_SECONDS = 0.6
local NUDGE_NAME = "club_nudge"
local NUDGE_POP = 1.3
local NUDGE_DELAY = 1.1
local NUDGE_SECONDS = 0.6
local NUDGE_RISE = 50

local RewardFly = {}

local expected: { at: Vector2, since: number }? = nil
local watching = false

local function tween(target: Instance, seconds: number, goal: { [string]: any }, direction: Enum.EasingDirection)
	TweenService:Create(target, TweenInfo.new(seconds, Enum.EasingStyle.Quad, direction), goal):Play()
end

-- Centres in the fly layer's space: AbsolutePosition leaves out the top bar, which that layer covers.
local function centreOf(gui: GuiObject): Vector2
	return gui.AbsolutePosition + gui.AbsoluteSize / 2 + GuiService:GetGuiInset()
end

local function child(parent: Instance?, name: string, recursive: boolean?): Instance?
	return if parent then parent:FindFirstChild(name, recursive) else nil
end

-- Flies coins for `amount` Medals from `from` (fly-layer space) into the HUD counter.
function RewardFly.Medals(from: Vector2, amount: number)
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local layer = child(playerGui, FLY_GUI)
	local template = child(layer, COIN_NAME)
	local part = child(child(child(playerGui, HUD_GUI), HUD_ROOT), COUNTER_PART)
	local counter = child(part, COUNTER_NAME, true)
	if not layer or not template or not template:IsA("GuiObject") then
		return
	end
	if not part or not part:IsA("GuiObject") or not counter or not counter:IsA("GuiObject") then
		return
	end
	UiFocus.Peek(part, PEEK_SECONDS)
	local count = math.clamp(math.floor(amount / MEDALS_PER_COIN), MIN_COINS, MAX_COINS)
	for index = 1, count do
		local coin = template:Clone()
		coin.Position = UDim2.fromOffset(from.X, from.Y)
		coin.Visible = true
		coin.Parent = layer
		local scatter = Vector2.new(math.random(-BURST_SPREAD, BURST_SPREAD), math.random(-BURST_SPREAD, BURST_SPREAD) * 0.6)
		tween(coin, BURST_SECONDS, { Position = UDim2.fromOffset(from.X + scatter.X, from.Y + scatter.Y) }, Enum.EasingDirection.Out)
		task.delay(BURST_SECONDS + index * FLY_STAGGER, function()
			-- Aimed when it leaves, since the counter is still sliding in for the first coins.
			local target = centreOf(counter)
			tween(coin, FLY_SECONDS, {
				Position = UDim2.fromOffset(target.X, target.Y),
				Size = UDim2.fromOffset(LANDED_SIZE, LANDED_SIZE),
			}, Enum.EasingDirection.In)
			task.delay(FLY_SECONDS, function()
				coin:Destroy()
				Sfx.Play("MoneyLand", 0.3, 1 + index * 0.04)
				UiMotion.Pop(counter, COUNTER_POP)
			end)
		end)
	end
end

local function watch()
	if watching then
		return
	end
	watching = true
	ClientReady.BindPlayerData(function(data: Folder)
		local medals = data:WaitForChild("Medals", 10)
		if not medals or not medals:IsA("NumberValue") then
			return
		end
		local last = medals.Value
		medals.Changed:Connect(function(value: number)
			local gained = value - last
			last = value
			local claim = expected
			if gained > 0 and claim and os.clock() - claim.since <= EXPECT_SECONDS then
				expected = nil
				RewardFly.Medals(claim.at, gained)
			end
		end)
	end)
end

-- A reward card was just claimed: it answers at once, and the Medals it pays (if any) fly out of it when they land.
function RewardFly.Claimed(card: GuiObject)
	watch()
	expected = { at = centreOf(card), since = os.clock() }
	UiMotion.Pop(card, CARD_POP)
	Sfx.Play("Claim", 0.5)
	local shine = card:FindFirstChild(SHINE_NAME)
	local gradient = shine and shine:FindFirstChildOfClass("UIGradient")
	if gradient then
		gradient.Offset = Vector2.new(-1, 0)
		TweenService:Create(gradient, TweenInfo.new(SHINE_SECONDS, Enum.EasingStyle.Quad), { Offset = Vector2.new(1, 0) }):Play()
	end
end

-- A purple "what Tank Club would have added" tag springs out of a claimed card, rises and fades: a copy of the
-- authored `LobbyCoinFly.club_nudge`.
function RewardFly.ClubNudge(card: GuiObject, message: string)
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local layer = child(playerGui, FLY_GUI)
	local template = child(layer, NUDGE_NAME)
	if not layer or not template or not template:IsA("GuiObject") then
		return
	end
	local nudge = template:Clone()
	local label = child(nudge, "nudge_text")
	if label and label:IsA("TextLabel") then
		label.Text = message
	end
	local at = centreOf(card)
	nudge.Position = UDim2.fromOffset(at.X, at.Y)
	nudge.Visible = true
	nudge.Parent = layer
	UiMotion.Pop(nudge, NUDGE_POP)
	task.delay(NUDGE_DELAY, function()
		local info = TweenInfo.new(NUDGE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(nudge, info, {
			Position = UDim2.fromOffset(at.X, at.Y - NUDGE_RISE),
			BackgroundTransparency = 1,
		}):Play()
		for _, part in nudge:GetDescendants() do
			if part:IsA("TextLabel") then
				TweenService:Create(part, info, { TextTransparency = 1 }):Play()
			elseif part:IsA("UIStroke") then
				TweenService:Create(part, info, { Transparency = 1 }):Play()
			end
		end
		task.delay(NUDGE_SECONDS, function()
			nudge:Destroy()
		end)
	end)
end

return RewardFly
