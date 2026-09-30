--!strict
--!optimize 2

-- // Imports

local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)

-- // Types

export type RecordedEvent = {
	at: number,
	name: string,
	data: {[string]: any}?,
}

-- // Variables

local events: {RecordedEvent} = {}
local started = false

-- // Main

local EventLog = {}

-- // Public Methods

function EventLog.Start()
	if started then
		return
	end
	started = true
	Diagnostics.Observe(function(name: string, data: {[string]: any}?)
		table.insert(events, {at = os.clock(), name = name, data = data})
		while #events > Config.OverlayEventCount do
			table.remove(events, 1)
		end
	end)
end

function EventLog.Get(): {RecordedEvent}
	return events
end

return EventLog
