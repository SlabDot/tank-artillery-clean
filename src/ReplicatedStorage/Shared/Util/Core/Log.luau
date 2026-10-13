--!strict

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

export type Level = "Debug" | "Info" | "Warning" | "Error" | "None"

export type Logger = {
	tag: string,
	Debug: (self: Logger, message: string, ...any) -> (),
	Info: (self: Logger, message: string, ...any) -> (),
	Warn: (self: Logger, message: string, ...any) -> (),
	Error: (self: Logger, message: string, ...any) -> (),
	WarnOnce: (self: Logger, key: string, message: string, ...any) -> (),
	IsEnabled: (self: Logger, level: Level) -> boolean,
}

local RANK: { [string]: number } = {
	Debug = 1,
	Info = 2,
	Warning = 3,
	Error = 4,
	None = 5,
}

local RECENT_LIMIT = 200
local TAG_ATTRIBUTE_PREFIX = "LogLevel_"

-- Studio defaults to Info so development output shows; live servers stay at Warning so per-player
-- chatter never floods the developer console.
local DEFAULT_LEVEL: Level = if RunService:IsStudio() then "Info" else "Warning"
local SIDE_ATTRIBUTE = if RunService:IsServer() then "LogLevelServer" else "LogLevelClient"

local Log = {}

local sideRank = RANK[DEFAULT_LEVEL]
local tagRanks: { [string]: number } = {}
local warnedBadValue: { [string]: boolean } = {}
-- "<tag>|<key>" already warned by WarnOnce.
local warnedOnce: { [string]: boolean } = {}

local recent: { string } = {}
local recentNext = 1

local function rankOf(attribute: string): number?
	local value = Workspace:GetAttribute(attribute)
	if value == nil then
		return nil
	end
	local rank = if type(value) == "string" then RANK[value] else nil
	if not rank and not warnedBadValue[attribute] then
		warnedBadValue[attribute] = true
		warn(`[Log] Workspace.{attribute} = {tostring(value)} is not one of Debug, Info, Warning, Error, None`)
	end
	return rank
end

local function refreshSide()
	sideRank = rankOf(SIDE_ATTRIBUTE) or RANK[DEFAULT_LEVEL]
end

local function refreshTag(tag: string)
	tagRanks[tag] = rankOf(TAG_ATTRIBUTE_PREFIX .. tag) or 0
end

local function threshold(tag: string): number
	local rank = tagRanks[tag]
	if rank == nil then
		refreshTag(tag)
		rank = tagRanks[tag]
	end
	return if rank ~= 0 then rank :: number else sideRank
end

-- A malformed format string must never take down the caller that was only trying to log.
local function render(message: string, ...: any): string
	if select("#", ...) == 0 then
		return message
	end
	local ok, result = pcall(string.format, message, ...)
	if ok then
		return result
	end
	local parts = { message }
	for index = 1, select("#", ...) do
		table.insert(parts, tostring((select(index, ...))))
	end
	return table.concat(parts, " ")
end

local function remember(level: Level, line: string)
	recent[recentNext] = string.format("%.2f %s %s", os.clock(), level, line)
	recentNext = recentNext % RECENT_LIMIT + 1
end

-- Set by the error reporters (ErrorReportService, ErrorReporterController): every logged Error is also collected, so a
-- problem the code noticed (bad config, a refused purchase) shows in /errors like a script error does.
local errorHook: ((line: string) -> ())? = nil

local function emit(tag: string, level: Level, message: string, ...: any)
	if RANK[level] < threshold(tag) then
		return
	end

	local text = render(message, ...)
	local line = if level == "Error" then `[{tag}] ERROR {text}` else `[{tag}] {text}`
	remember(level, line)

	if level == "Warning" or level == "Error" then
		warn(line)
	else
		print(line)
	end
	local hook = errorHook
	if level == "Error" and hook then
		task.spawn(pcall, hook, line)
	end
end

local LoggerMethods = {}
LoggerMethods.__index = LoggerMethods

function LoggerMethods.Debug(self: Logger, message: string, ...: any)
	emit(self.tag, "Debug", message, ...)
end

function LoggerMethods.Info(self: Logger, message: string, ...: any)
	emit(self.tag, "Info", message, ...)
end

function LoggerMethods.Warn(self: Logger, message: string, ...: any)
	emit(self.tag, "Warning", message, ...)
end

function LoggerMethods.Error(self: Logger, message: string, ...: any)
	emit(self.tag, "Error", message, ...)
end

-- For something missing that a test should notice once (an authored UI part, an asset), not on every frame it is
-- looked for.
function LoggerMethods.WarnOnce(self: Logger, key: string, message: string, ...: any)
	local id = `{self.tag}|{key}`
	if warnedOnce[id] then
		return
	end
	warnedOnce[id] = true
	emit(self.tag, "Warning", message, ...)
end

function LoggerMethods.IsEnabled(self: Logger, level: Level): boolean
	return RANK[level] >= threshold(self.tag)
end

function Log.new(tag: string): Logger
	return setmetatable({ tag = tag }, LoggerMethods) :: any
end

-- Writes the attribute rather than a private variable so the active level is visible, and
-- editable, in the Properties panel. Pass a tag to raise or silence one module only.
function Log.SetErrorHook(hook: ((line: string) -> ())?)
	errorHook = hook
end

function Log.SetLevel(level: Level?, tag: string?)
	if level ~= nil and not RANK[level] then
		warn(`[Log] unknown level {tostring(level)}`)
		return
	end
	local attribute = if tag then TAG_ATTRIBUTE_PREFIX .. tag else SIDE_ATTRIBUTE
	Workspace:SetAttribute(attribute, level)
end

function Log.Recent(count: number?): { string }
	local ordered = {}
	for offset = 0, RECENT_LIMIT - 1 do
		local entry = recent[(recentNext - 1 + offset) % RECENT_LIMIT + 1]
		if entry then
			table.insert(ordered, entry)
		end
	end
	if count and count < #ordered then
		return table.move(ordered, #ordered - count + 1, #ordered, 1, {})
	end
	return ordered
end

refreshSide()

Workspace.AttributeChanged:Connect(function(attribute)
	if attribute == SIDE_ATTRIBUTE then
		warnedBadValue[attribute] = nil
		refreshSide()
	elseif string.sub(attribute, 1, #TAG_ATTRIBUTE_PREFIX) == TAG_ATTRIBUTE_PREFIX then
		warnedBadValue[attribute] = nil
		refreshTag(string.sub(attribute, #TAG_ATTRIBUTE_PREFIX + 1))
	end
end)

return Log
