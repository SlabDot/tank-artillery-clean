--!strict
--!optimize 2

-- // Roblox Services

local HttpService = game:GetService("HttpService")
local ServerStorage = game:GetService("ServerStorage")

-- // Folders

local diagnosticsFolder = ServerStorage.Assets.JoeAIDiagnostics

-- // Constants

local MAX_EVENTS = 512

-- // Variables

local observers: {(string, {[string]: any}?) -> ()} = {}

-- // Local Methods

local function sanitize(value: any): any
	if typeof(value) == "Vector3" then
		return {x = value.X, y = value.Y, z = value.Z}
	end
	if typeof(value) == "Instance" then
		return value:GetFullName()
	end
	if type(value) ~= "table" then
		return value
	end
	local result: {[any]: any} = {}
	for key, child in value do
		result[key] = sanitize(child)
	end
	return result
end

local function getValues(): {StringValue}
	local values: {StringValue} = {}
	for _, child in diagnosticsFolder:GetChildren() do
		if child:IsA("StringValue") then
			table.insert(values, child)
		end
	end
	table.sort(values, function(left: StringValue, right: StringValue)
		return left.Name < right.Name
	end)
	return values
end

-- // Main

local Diagnostics = {}

-- // Public Methods

function Diagnostics.SetEnabled(value: boolean)
	diagnosticsFolder:SetAttribute("Enabled", value)
end

function Diagnostics.IsEnabled(): boolean
	return diagnosticsFolder:GetAttribute("Enabled") == true
end

function Diagnostics.SetSeed(value: number?)
	diagnosticsFolder:SetAttribute("Seed", value or 0)
end

function Diagnostics.GetSeed(): number?
	local value = diagnosticsFolder:GetAttribute("Seed")
	return type(value) == "number" and value ~= 0 and value or nil
end

function Diagnostics.Reset()
	for _, child in diagnosticsFolder:GetChildren() do
		child:Destroy()
	end
	diagnosticsFolder:SetAttribute("Sequence", 0)
end

-- Observers see every event even while the StringValue log is off, which is what the live
-- debug overlay reads from.
function Diagnostics.Observe(observer: (string, {[string]: any}?) -> ())
	table.insert(observers, observer)
end

function Diagnostics.Record(eventName: string, data: {[string]: any}?)
	for _, observer in observers do
		observer(eventName, data)
	end
	if not Diagnostics.IsEnabled() then
		return
	end
	local sequence = (diagnosticsFolder:GetAttribute("Sequence") :: number? or 0) + 1
	diagnosticsFolder:SetAttribute("Sequence", sequence)
	local event = sanitize(data or {})
	event.event = eventName
	event.timestamp = os.clock()

	local value = Instance.new("StringValue")
	value.Name = string.format("%08d", sequence)
	value.Value = HttpService:JSONEncode(event)
	value.Parent = diagnosticsFolder

	local values = getValues()
	while #values > MAX_EVENTS do
		values[1]:Destroy()
		table.remove(values, 1)
	end
end

function Diagnostics.GetEvents(): {{[string]: any}}
	local events: {{[string]: any}} = {}
	for _, value in getValues() do
		local succeeded, decoded = pcall(function()
			return HttpService:JSONDecode(value.Value)
		end)
		if succeeded and type(decoded) == "table" then
			table.insert(events, decoded :: {[string]: any})
		end
	end
	return events
end

function Diagnostics.ExportJson(): string
	return HttpService:JSONEncode(Diagnostics.GetEvents())
end

function Diagnostics.Destroy()
	Diagnostics.Reset()
	Diagnostics.SetEnabled(false)
	Diagnostics.SetSeed(nil)
end

return Diagnostics
