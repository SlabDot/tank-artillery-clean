--!strict
local ContentProvider = game:GetService("ContentProvider")
local ScriptContext = game:GetService("ScriptContext")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local ClientError = Packet("ClientError")

-- Each distinct error goes to the server once, and a session sends at most this many: an error in a loop must not
-- turn into a flood of reports.
local MAX_REPORTS = 25

-- Sends this client's script errors to ErrorReportService, so bugs that only happen on a player's device (a phone,
-- a console) show up for admins instead of only in that player's own console.
local ErrorReporterController = {}

local sent: { [string]: boolean } = {}
local reports = 0

function ErrorReporterController:Init() end

local function report(message: string, trace: string)
	if reports >= MAX_REPORTS or sent[message] then
		return
	end
	sent[message] = true
	reports += 1
	ClientError:Fire({ message = message, trace = trace })
end

function ErrorReporterController:Start()
	ScriptContext.Error:Connect(report)
	Log.SetErrorHook(function(line: string)
		report(line, debug.traceback("", 3))
	end)
	-- Any image, sound or mesh that fails to load on this device (deleted, moderated or not shared with the game),
	-- wherever it is used, so broken art shows in /errors instead of as a blank on a player's screen.
	ContentProvider.AssetFetchFailed:Connect(function(assetId: any)
		local message = `[Asset] failed to load {tostring(assetId)}`
		warn(message)
		report(message, "")
	end)
end

return ErrorReporterController
