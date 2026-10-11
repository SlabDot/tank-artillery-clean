--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local FirstMatchConfig = require(ReplicatedStorage.Shared.Config.FirstMatchConfig)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))
local ArenaContext = require(script.Parent:WaitForChild("View"):WaitForChild("ArenaContext"))

local RoundState = Packet("RoundState")
local TutorialStep = Packet("TutorialStep")

local GUI_NAME = "MatchTutorial"
local ROOT_NAME = "Hint"
local STEPS = { "Goal", "Drive", "Aim", "Weapon", "Fire", "Wind" }
-- Hints whose completion the onboarding funnel counts (the shot itself is counted on the server).
local REPORTED: { [string]: boolean } = { Drive = true, Aim = true, Weapon = true }
local WIND_STEP = table.find(STEPS, "Wind") :: number
-- Lets the weapon roll take the screen first, so the hints wait for it rather than slipping in ahead.
local SETTLE_SECONDS = 0.6

type Parts = { root: GuiObject, title: TextLabel, keys: TextLabel }

local FirstMatchController = {}

local parts: Parts? = nil
local lesson = Janitor.new()
local matchId: number? = nil
local step = 0
local stepStarted = 0
local shown: string? = nil
local driveFrom: number? = nil
local aimFrom: { angle: number, power: number }? = nil
local weaponFrom: string? = nil

local function touchOnly(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function show(name: string?)
	local view = parts
	if not view or shown == name then
		return
	end
	shown = name
	local hint = if name then FirstMatchConfig.Hints[name] else nil
	local hud = Loader.ArenaHudController
	if hud then
		hud:SetHeaderTucked(hint ~= nil)
	end
	if not hint then
		view.root.Visible = false
		return
	end
	view.title.Text = hint.title
	view.keys.Text = if touchOnly() and hint.touch then hint.touch else hint.keys or ""
	view.root.Visible = true
	UiMotion.Pop(view.root, 1.25)
	Sfx.Play("UI_Pop", 0.7, 1.1)
end

local function goTo(index: number)
	step = index
	stepStarted = os.clock()
	driveFrom, aimFrom, weaponFrom = nil, nil, nil
end

local function stop()
	lesson:Cleanup()
	step = 0
	show(nil)
end

local function advance()
	local name = STEPS[step]
	if name and REPORTED[name] then
		TutorialStep:Fire({ step = name })
	end
	Sfx.Play("UI_Pop", 0.6, 1.4)
	goTo(step + 1)
end

local function update()
	local name = STEPS[step]
	local mine = ArenaContext.MyTank()
	if not name or not ArenaContext.inArena or not mine or not mine.alive then
		stop()
		return
	end
	local shooting = ArenaContext.waitingForShot or ArenaContext.shotActive
	-- Firing at any point covers the controls, whichever of them the hints had reached.
	if shooting and step < WIND_STEP then
		goTo(WIND_STEP)
	end
	local elapsed = os.clock() - stepStarted
	if name == "Goal" then
		show(name)
		if elapsed >= FirstMatchConfig.GoalSeconds then
			advance()
		end
	elseif name == "Drive" then
		if not ArenaContext.CanMove() then
			show(nil)
			return
		end
		local from = driveFrom or mine.x
		driveFrom = from
		show(name)
		if math.abs(mine.x - from) >= FirstMatchConfig.DriveDistance then
			advance()
		end
	elseif name == "Wind" then
		if shooting then
			show(nil)
			stepStarted = os.clock()
		else
			show(name)
			if elapsed >= FirstMatchConfig.WindSeconds then
				advance()
			end
		end
	elseif not ArenaContext.CanAim() then
		show(nil)
	elseif name == "Aim" then
		local from = aimFrom or { angle = ArenaContext.angle, power = ArenaContext.power }
		aimFrom = from
		show(name)
		local change = math.max(math.abs(ArenaContext.angle - from.angle), math.abs(ArenaContext.power - from.power))
		if change >= FirstMatchConfig.AimChange then
			advance()
		end
	elseif name == "Weapon" then
		local from = weaponFrom or ArenaContext.weaponId
		weaponFrom = from
		show(name)
		if ArenaContext.weaponId ~= from or elapsed >= FirstMatchConfig.WeaponSkipSeconds then
			advance()
		end
	else
		show(name)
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
	local title = root and root:FindFirstChild("title_text")
	local keys = root and root:FindFirstChild("keys_text")
	if not root or not root:IsA("GuiObject") or not title or not title:IsA("TextLabel") or not keys or not keys:IsA("TextLabel") then
		warn(`[FirstMatchController] {GUI_NAME}/{ROOT_NAME} with title_text and keys_text is missing`)
		return
	end
	root.Visible = false
	parts = { root = root, title = title, keys = keys }
end

function FirstMatchController:Init() end

function FirstMatchController:Start()
	bind()
	RoundState.OnClientEvent:Connect(onRoundState)
end

return FirstMatchController
