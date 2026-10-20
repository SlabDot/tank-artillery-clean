--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local RoundView = require("@game/ReplicatedStorage/Shared/Util/Match/RoundView")
local TimerKit = require("@game/ReplicatedStorage/Shared/Util/Core/TimerKit")
local TransitionConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/TransitionConfig")
local ScreenWipe = require("../View/ScreenWipe")

local RoundState = Packet("RoundState")

local GUI_NAME = "MatchTransition"
local ROOT_NAME = "Transition"
-- Nothing should hold the doors shut this long; if a loader fails to open them, they open anyway.
local MAX_SHUT_SECONDS = 6

type State = "Open" | "Closing" | "Shut" | "Opening"

local TransitionController = {}

local log = Log.new("TransitionController")

local janitor = Janitor.new()
local wipe: ScreenWipe.Wipe? = nil
local state: State = "Open"
local openWhenShut = false
local shutCount = 0
local shutAt = 0
local lobbyToken = 0
-- Until this os.clock time a lobby state leaves the doors shut: a rematch passes through one on its way to the next
-- round, and the doors open on the new arena instead.
local holdUntil = 0
local onShut: { () -> () } = {}
local onOpening: { () -> () } = {}
local onOpen: { () -> () } = {}

local function flush(list: { () -> () })
	local ready = table.clone(list)
	table.clear(list)
	for _, callback in ready do
		task.spawn(callback)
	end
end

-- Closes the doors and runs `callback` once they are shut (at once if they already are). Callers queued while
-- the doors close all run together.
function TransitionController:Cover(callback: (() -> ())?)
	if callback then
		table.insert(onShut, callback)
	end
	local doors = wipe
	if not doors or state == "Shut" then
		flush(onShut)
		return
	end
	openWhenShut = false
	if state == "Closing" then
		return
	end
	state = "Closing"
	ScreenWipe.Close(doors, TransitionConfig.Seconds, function()
		state = "Shut"
		shutAt = os.clock()
		shutCount += 1
		local shut = shutCount
		flush(onShut)
		if openWhenShut then
			self:Uncover()
		end
		task.delay(MAX_SHUT_SECONDS, function()
			if state == "Shut" and shutCount == shut then
				self:Uncover()
			end
		end)
	end)
end

-- Opens the doors, holding them shut for MinShutSeconds first. `onStart` runs as they begin to slide apart.
function TransitionController:Uncover(onStart: (() -> ())?)
	if onStart then
		table.insert(onOpening, onStart)
	end
	local doors = wipe
	if not doors or state == "Open" or state == "Opening" then
		flush(onOpening)
		return
	end
	if state == "Closing" then
		openWhenShut = true
		return
	end
	local held = os.clock() - shutAt
	if held < TransitionConfig.MinShutSeconds then
		local shut = shutCount
		task.delay(TransitionConfig.MinShutSeconds - held, function()
			if state == "Shut" and shutCount == shut then
				self:Uncover()
			end
		end)
		return
	end
	openWhenShut = false
	state = "Opening"
	flush(onOpening)
	ScreenWipe.Open(doors, TransitionConfig.Seconds, function()
		state = "Open"
		flush(onOpen)
	end)
end

-- Opens the doors once `isDrawn` reports the scene behind them is ready, or after MaxLoadSeconds at worst.
function TransitionController:UncoverWhenDrawn(isDrawn: () -> boolean)
	local deadline = os.clock() + TransitionConfig.MaxLoadSeconds
	task.spawn(function()
		while os.clock() < deadline and not isDrawn() do
			RunService.RenderStepped:Wait()
		end
		self:Uncover()
	end)
end

-- Runs `callback` behind the doors: now if they are shut, or once they finish closing. Does nothing while they
-- are open or opening, so a scene meant to be revealed by them is never shown early.
function TransitionController:BehindDoors(callback: () -> ())
	if state == "Shut" then
		task.spawn(callback)
	elseif state == "Closing" then
		table.insert(onShut, callback)
	end
end

-- Runs `callback` now if the doors are open or opening, or as they next begin to slide apart.
function TransitionController:WhenOpening(callback: () -> ())
	if state == "Open" or state == "Opening" then
		callback()
		return
	end
	table.insert(onOpening, callback)
end

-- Keeps the doors shut through a lobby state for up to `seconds` (a rematch switching rounds behind them).
function TransitionController:HoldShut(seconds: number)
	holdUntil = os.clock() + seconds
end

function TransitionController:IsOpen(): boolean
	return state == "Open"
end

-- Runs `callback` now if the doors are open, or once they next finish opening.
function TransitionController:WhenOpen(callback: () -> ())
	if state == "Open" then
		callback()
		return
	end
	table.insert(onOpen, callback)
end

-- The doors shut just before the Ending phase runs out, so the switch back to the lobby happens behind them,
-- and open once the lobby is back.
local function onRoundState(data: any)
	if type(data) ~= "table" then
		return
	end
	lobbyToken += 1
	local token = lobbyToken
	local inMatch = RoundView.InMatch(data, Players.LocalPlayer.UserId)
	local timed = type(data.startedAt) == "number" and type(data.duration) == "number"
	if data.phase == "Ending" and inMatch and timed then
		local ending = { startedAt = data.startedAt, duration = data.duration }
		local lead = TransitionConfig.Seconds + TransitionConfig.LobbyLead
		task.delay(math.max(0, TimerKit.Remaining(ending) - lead), function()
			if lobbyToken == token then
				TransitionController:Cover()
			end
		end)
	elseif data.phase == "Lobby" and state ~= "Open" and os.clock() >= holdUntil then
		-- The arena is cleared and the lobby camera restored on this same packet; let that render first.
		task.spawn(function()
			RunService.RenderStepped:Wait()
			if lobbyToken == token then
				TransitionController:Uncover()
			end
		end)
	end
end

function TransitionController:Init() end

function TransitionController:Start()
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local root = gui and gui:FindFirstChild(ROOT_NAME)
	wipe = if root and root:IsA("GuiObject") then ScreenWipe.Bind(root) else nil
	if not wipe then
		log:WarnOnce(
			`{GUI_NAME}/{ROOT_NAME}`,
			"%s/%s or its doors are missing; scene changes are not covered",
			GUI_NAME,
			ROOT_NAME
		)
	end
	janitor:Add(RoundState.OnClientEvent:Connect(onRoundState), "Disconnect")
end

return TransitionController
