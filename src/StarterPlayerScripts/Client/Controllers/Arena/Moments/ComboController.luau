--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local ClientReady = require(ReplicatedStorage.Shared.Util.Core.ClientReady)
local ScreenFit = require(ReplicatedStorage.Shared.Util.Ui.ScreenFit)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)

local RoundState = Packet("RoundState")

local COMBO = SceneryConfig.Fx.Combo
local GUI = "MatchCombo"
local ROOT = "Combo"

type Pop = { frame: GuiObject, scale: UIScale, token: number }

local ComboController = {}

local view: { combo: Pop?, perfect: Pop?, count: TextLabel? } = {}
-- Each player's run of enemy hits across their shots; a shot that hits no enemy ends it.
local streaks: { [number]: number } = {}
local landed: { [number]: boolean } = {}
local shooter: number? = nil
local perfectShown = false

local function popOf(root: Instance, name: string): Pop?
	local frame = root:FindFirstChild(name)
	local scale = frame and frame:FindFirstChildOfClass("UIScale")
	if not frame or not frame:IsA("GuiObject") or not scale then
		warn(`[ComboController] {GUI}/{ROOT}/{name} or its UIScale is missing`)
		return nil
	end
	frame.Visible = false
	return { frame = frame, scale = scale, token = 0 }
end

local function tween(target: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle)
	TweenService:Create(target, TweenInfo.new(seconds, style, Enum.EasingDirection.Out), props):Play()
end

local function hide(pop: Pop, now: boolean)
	pop.token += 1
	if now then
		pop.frame.Visible = false
		return
	end
	local token = pop.token
	tween(pop.scale, COMBO.HideSeconds, { Scale = 0 }, Enum.EasingStyle.Quad)
	task.delay(COMBO.HideSeconds, function()
		if pop.token == token then
			pop.frame.Visible = false
		end
	end)
end

-- Punches the element in from PopScale and hides it `seconds` after its last pop.
local function pop(target: Pop, seconds: number)
	target.token += 1
	local token = target.token
	local fit = ScreenFit.Scale()
	target.scale.Scale = COMBO.PopScale * fit
	target.frame.Visible = true
	tween(target.scale, COMBO.PopSeconds, { Scale = fit }, Enum.EasingStyle.Back)
	task.delay(seconds, function()
		if target.token == token then
			hide(target, false)
		end
	end)
end

local function play(name: string, pitch: number)
	local sfx = Loader.SFXController
	if sfx then
		sfx:Play(name, { PlaybackSpeed = pitch }, "arena")
	end
end

function ComboController:Reset(userId: number?)
	if userId then
		if landed[userId] == false then
			streaks[userId] = 0
		end
		landed[userId] = false
	end
	shooter, perfectShown = userId, false
	for _, target in { view.combo, view.perfect } :: { Pop? } do
		if target then
			hide(target, true)
		end
	end
end

-- `enemyHits` is how many enemy tanks one blast of the current shot hurt; `perfect` is a direct hit on one.
function ComboController:Add(enemyHits: number, perfect: boolean)
	local userId = shooter
	if enemyHits <= 0 or not userId then
		return
	end
	landed[userId] = true
	local hits = (streaks[userId] or 0) + enemyHits
	streaks[userId] = hits
	local perfectPop = view.perfect
	if perfect and not perfectShown and perfectPop then
		perfectShown = true
		pop(perfectPop, COMBO.PerfectSeconds)
		play(COMBO.PerfectSound, 1)
	end
	local comboPop, count = view.combo, view.count
	if hits < COMBO.MinHits or not comboPop or not count then
		return
	end
	local colors = COMBO.Colors
	count.Text = `X{hits}`
	count.TextColor3 = colors[math.min(hits - COMBO.MinHits + 1, #colors)]
	pop(comboPop, COMBO.Seconds)
	play(COMBO.Sound, 1 + (hits - COMBO.MinHits) * COMBO.PitchStep)
end

function ComboController:Init() end

function ComboController:Start()
	RoundState.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.phase == "Lobby" then
			table.clear(streaks)
			table.clear(landed)
		end
	end)
	ClientReady.BindGui(GUI, function(gui: Instance)
		local root = gui:FindFirstChild(ROOT)
		if not root then
			warn(`[ComboController] {GUI}/{ROOT} is missing, so combos are not shown`)
			return
		end
		local combo = popOf(root, "combo")
		local count = combo and combo.frame:FindFirstChild("count")
		view.combo, view.perfect = combo, popOf(root, "perfect")
		view.count = if count and count:IsA("TextLabel") then count else nil
		if root:IsA("GuiObject") then
			root.Visible = true
		end
	end)
end

return ComboController
