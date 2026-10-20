-- The one place client code asks "is the game ready yet?": DataLoaded and the PlayerData mirror (DataManager),
-- then LoadingScreenDone (LoadingHandler). Every wait parks on events, and the Bind* variants never give up, so
-- late data binds late instead of never. Requiring it on the server is harmless; calling it there errors.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local ClientReady = {}

local log = Log.new("ClientReady")

local function localPlayer(): Player
	assert(RunService:IsClient(), "[ClientReady] client-only")
	return Players.LocalPlayer
end

-- Event-driven "wait until check() returns non-nil, watching `signal` for
-- changes, with an optional timeout". Returns check()'s value, or nil on
-- timeout. No polling: the calling thread parks until resumed.
local function waitUntil(check: () -> any, signal: RBXScriptSignal, timeout: number?): any
	local value = check()
	if value ~= nil then return value end

	local thread = coroutine.running()
	local resumed = false
	local conn: RBXScriptConnection
	conn = signal:Connect(function()
		if resumed then return end
		local v = check()
		if v ~= nil then
			resumed = true
			conn:Disconnect()
			task.spawn(thread, v)
		end
	end)

	local timeoutThread: thread? = nil
	if timeout then
		timeoutThread = task.delay(timeout, function()
			if resumed then return end
			resumed = true
			conn:Disconnect()
			task.spawn(thread, nil)
		end)
	end

	local result = coroutine.yield()
	if timeoutThread and coroutine.status(timeoutThread) == "suspended" then
		task.cancel(timeoutThread)
	end
	return result
end

-- Waits for DataManager to resolve the profile load. Returns true (loaded),
-- false (load FAILED — a kick is on its way, do nothing expensive), or nil on
-- timeout. No timeout = wait indefinitely (safe: DataManager always resolves
-- the attribute, even on failure).
function ClientReady.WaitForDataLoaded(timeout: number?): boolean?
	local player = localPlayer()
	return waitUntil(function()
		return player:GetAttribute("DataLoaded") -- nil until resolved, then true/false
	end, player:GetAttributeChangedSignal("DataLoaded"), timeout)
end

-- Waits for the PlayerData mirror Folder (and for DataLoaded == true first, so
-- a half-replicated mirror is never handed out). Returns the Folder, or nil on
-- timeout / failed load.
function ClientReady.GetPlayerData(timeout: number?): Folder?
	local player = localPlayer()
	local deadline = timeout and (os.clock() + timeout) or nil

	local loaded = ClientReady.WaitForDataLoaded(timeout)
	if loaded ~= true then return nil end

	local remaining = deadline and math.max(0, deadline - os.clock()) or nil
	local folder = if remaining
		then player:WaitForChild("PlayerData", remaining)
		else player:WaitForChild("PlayerData")
	return folder :: Folder?
end

-- Calls `callback(playerDataFolder)` as soon as the mirror is available —
-- immediately if it already is, later if the load is slow. NEVER gives up:
-- the parked thread costs nothing, and on a failed load the player is kicked anyway.
function ClientReady.BindPlayerData(callback: (Folder) -> ())
	localPlayer()
	task.spawn(function()
		local playerData = ClientReady.GetPlayerData()
		if playerData then
			callback(playerData)
		end
	end)
end

-- Waits for a top-level PlayerGui child (HUD, ConfettiGui, ...) by name, with no deadline.
-- ClientLoader copies StarterGui into PlayerGui itself a moment into the join (players never spawn a character),
-- so Start-time lookups miss. Warns once if it takes suspiciously long, so a gui missing from StarterGui still
-- shows up. The gui is a local clone, so its whole subtree is there once it arrives.
function ClientReady.WaitForGui(name: string, warnAfter: number?): Instance
	local player = localPlayer()
	local playerGui = player:WaitForChild("PlayerGui")

	local found = playerGui:FindFirstChild(name)
	if found then return found end

	local warnThread = task.delay(warnAfter or 15, function()
		log:WarnOnce(
			name,
			"PlayerGui.%s has not arrived; still waiting (ClientLoader copies it from StarterGui, is it there?)",
			name
		)
	end)
	local gui = waitUntil(function()
		return playerGui:FindFirstChild(name)
	end, playerGui.ChildAdded, nil)
	if coroutine.status(warnThread) == "suspended" then
		task.cancel(warnThread)
	end
	return gui
end

-- Calls `callback(gui)` as soon as PlayerGui.<name> exists — now or whenever it
-- arrives. The non-blocking flavor of WaitForGui.
function ClientReady.BindGui(name: string, callback: (Instance) -> ())
	localPlayer()
	task.spawn(function()
		callback(ClientReady.WaitForGui(name))
	end)
end

-- Waits for LoadingHandler's hand-off. Returns true, or false on timeout
-- (e.g. the loading GUI was absent and something went sideways — callers
-- should fail open on false, this is a cosmetic gate, not a data gate).
function ClientReady.WaitForLoadingDone(timeout: number?): boolean
	local player = localPlayer()
	local v = waitUntil(function()
		if player:GetAttribute("LoadingScreenDone") == true then return true end
		return nil
	end, player:GetAttributeChangedSignal("LoadingScreenDone"), timeout)
	return v == true
end

return ClientReady
