--!strict
-- The lobby's event popup, from the experience config "LiveEvents" (a JSON object, format in docs/UI.md), so events
-- change without a publish. ConfigService is server-only, so this checks the entries and hands them to clients.
local ConfigService = game:GetService("ConfigService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")

local LiveEvents = Packet("LiveEvents")
local RequestLiveEvents = Packet("RequestLiveEvents")

local CONFIG_KEY = "LiveEvents"
local MAX_EVENTS = 5
-- Packet.Any corrupts strings over 255 bytes.
local MAX_TITLE = 60
local MAX_TEXT = 240
local MAX_IMAGE = 100
local MAX_ID = 32
local RETRY_SECONDS = 60

export type LiveEvent = {
	eventId: string?,
	title: string?,
	text: string?,
	image: string?,
	startsAt: number?,
	endsAt: number?,
}

local LiveEventService = {}

local log = Log.new("LiveEventService")
local events: { LiveEvent } = {}

local function clip(value: any, limit: number): string?
	if type(value) ~= "string" or value == "" then
		return nil
	end
	if #value <= limit then
		return value
	end
	-- Cut on a whole character so a clipped emoji never leaves a broken byte.
	local cut = utf8.offset(value, limit + 1)
	return string.sub(value, 1, (cut or limit + 1) - 1)
end

local function unixOf(value: any): number?
	if type(value) == "number" then
		return value
	end
	if type(value) ~= "string" then
		return nil
	end
	local ok, date = pcall(DateTime.fromIsoDate, value)
	return if ok and date then date.UnixTimestampMillis / 1000 else nil
end

local function image(value: any): string?
	if type(value) == "number" then
		return `rbxassetid://{math.floor(value)}`
	end
	local text = clip(value, MAX_IMAGE)
	if text and string.match(text, "^%d+$") then
		return `rbxassetid://{text}`
	end
	return text
end

local function parse(raw: any): { LiveEvent }
	if type(raw) == "string" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		raw = if ok then decoded else nil
	end
	local list = if type(raw) == "table" then raw.events else nil
	local parsed: { LiveEvent } = {}
	if type(list) ~= "table" then
		return parsed
	end
	for _, entry in list do
		if #parsed >= MAX_EVENTS then
			break
		end
		if type(entry) ~= "table" or entry.enabled == false then
			continue
		end
		local eventId = entry.eventId
		local event: LiveEvent = {
			eventId = clip(if type(eventId) == "number" then string.format("%.0f", eventId) else eventId, MAX_ID),
			title = clip(entry.title, MAX_TITLE),
			text = clip(entry.text, MAX_TEXT),
			image = image(entry.image),
			startsAt = unixOf(entry.startsAt),
			endsAt = unixOf(entry.endsAt),
		}
		-- Without a Roblox event behind it, the popup needs its own name and dates.
		if not event.eventId and not (event.title and event.startsAt and event.endsAt) then
			log:Warn("config %s: an event needs eventId, or title + startsAt + endsAt", CONFIG_KEY)
			continue
		end
		table.insert(parsed, event)
	end
	return parsed
end

local function send(player: Player?)
	local payload = { events = events }
	if player then
		LiveEvents:FireClient(player, payload)
	else
		LiveEvents:Fire(payload)
	end
end

local function apply(snapshot: ConfigSnapshot)
	events = parse(snapshot:GetValue(CONFIG_KEY))
	log:Info("%d live event(s) from config", #events)
	send(nil)
end

local function load()
	while true do
		local ok, snapshot = pcall(function()
			return ConfigService:GetConfigAsync()
		end)
		if ok and snapshot then
			apply(snapshot)
			snapshot.UpdateAvailable:Connect(function()
				local refreshed = pcall(function()
					snapshot:Refresh()
				end)
				if refreshed then
					apply(snapshot)
				end
			end)
			return
		end
		log:Warn("experience config failed to load: %s", tostring(snapshot))
		task.wait(RETRY_SECONDS)
	end
end

function LiveEventService:Events(): { LiveEvent }
	return events
end

function LiveEventService:Init() end

function LiveEventService:Start()
	PacketGuard.connect(RequestLiveEvents, "RequestLiveEvents", 1, function(player: Player)
		send(player)
	end)
	Players.PlayerAdded:Connect(function(player)
		send(player)
	end)
	task.spawn(load)
end

return LiveEventService
