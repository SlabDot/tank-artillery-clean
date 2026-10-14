--!strict
-- The game's next event: an EVENT button on the lobby HUD while one is coming or live, and a popup with its art, a
-- countdown and NOTIFY ME (Roblox's own RSVP prompt). Events come from the "LiveEvents" experience config
-- (LiveEventService), each linked to a Roblox experience event by id; with none configured, Roblox's own list is used.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SocialService = game:GetService("SocialService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local PullRetry = require("@game/ReplicatedStorage/Shared/Util/Core/PullRetry")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiFocus = require("../../Core/Ui/UiFocus")
local LobbyPanels = require("../LobbyPanels")
local LobbyPace = require("../LobbyPace")

local LiveEvents = Packet("LiveEvents")
local RequestLiveEvents = Packet("RequestLiveEvents")

local GUI_NAME = "LobbyEvent"
local ROOT_NAME = "Event"
local HUD_GUI = "LobbyHud"
local HUD_BUTTON = "event_button"
local PANEL_NAME = "Event"
-- Upcoming events change rarely; this keeps a countdown honest across a long session.
local FETCH_SECONDS = 600
local RETRY_SECONDS = 30
-- The popup is an offer in the lobby's pace (LobbyPace): never for a new player, never on top of a reveal.
local MOMENT = "Event"
local UNLOCK = "Event"
local CHECK_SECONDS = 1
-- Studio has no published events: this Workspace attribute (true) shows a sample one to preview the popup.
local PREVIEW_ATTRIBUTE = "EventPreview"
local PREVIEW_SECONDS = 2 * 86400 + 4 * 3600 + 12 * 60

type Event = {
	-- The linked Roblox experience event, for NOTIFY ME; nil for an event only the config describes.
	id: string?,
	key: string,
	title: string,
	text: string,
	startsAt: number,
	endsAt: number,
	thumbnail: string?,
	going: boolean,
}

type View = {
	root: GuiObject,
	name: TextLabel?,
	text: TextLabel?,
	thumbnail: ImageLabel?,
	caption: TextLabel?,
	timer: TextLabel?,
	notify: GuiButton?,
	going: TextLabel?,
}

local EventController = {}

local log = Log.new("EventController")
local janitor = Janitor.new()
local view: View? = nil
local hudButton: GuiObject? = nil
local event: Event? = nil
local upcoming: { Event } = {}
-- The config's entries (LiveEventService), nil until they arrive.
local configured: { { [string]: any } }? = nil
local goingIds: { [string]: boolean } = {}
-- What has opened by itself this session: "<id>:Soon" or "<id>:Live", so it shows again once the event starts.
local shownThisSession: { [string]: boolean } = {}
local prompting = false

local function label(parent: Instance, name: string): TextLabel?
	local found = parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

local function setText(target: TextLabel?, text: string)
	if not target then
		return
	end
	target.Text = text
	local shadow = target.Parent and target.Parent:FindFirstChild(`{target.Name}_shadow`)
	if shadow and shadow:IsA("TextLabel") then
		shadow.Text = text
	end
end

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function countdown(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local days = seconds // 86400
	local hours = (seconds % 86400) // 3600
	local minutes = (seconds % 3600) // 60
	if days > 0 then
		return string.format("%dD %02dH %02dM", days, hours, minutes)
	end
	return string.format("%02dH %02dM %02dS", hours, minutes, seconds % 60)
end

local function unixOf(time: any): number?
	if type(time) ~= "table" then
		return nil
	end
	local ok, stamp = pcall(function()
		return DateTime.fromUniversalTime(
			time.Year,
			time.Month,
			time.Day,
			time.Hour or 0,
			time.Minute or 0,
			time.Second or 0,
			time.Millisecond or 0
		).UnixTimestampMillis / 1000
	end)
	return if ok then stamp else nil
end

local function parse(raw: any): Event?
	if type(raw) ~= "table" or raw.HasEnded == true or raw.Id == nil then
		return nil
	end
	local startsAt, endsAt = unixOf(raw.StartTime), unixOf(raw.EndTime)
	if not startsAt or not endsAt then
		return nil
	end
	local thumbs = raw.ThumbnailIds
	local first = if type(thumbs) == "table" then thumbs[1] else nil
	local title = raw.DisplayTitle or raw.Title
	local text = raw.DisplaySubtitle or raw.Subtitle or raw.DisplayDescription or raw.Description
	local id = tostring(raw.Id)
	return {
		id = id,
		key = id,
		title = if type(title) == "string" then title else "EVENT",
		text = if type(text) == "string" then text else "",
		startsAt = startsAt,
		endsAt = endsAt,
		thumbnail = if first ~= nil then `rbxassetid://{first}` else nil,
		going = raw.UserRsvpStatus == Enum.RsvpStatus.Going or goingIds[id] == true,
	}
end

local function preview(): Event?
	if not RunService:IsStudio() or Workspace:GetAttribute(PREVIEW_ATTRIBUTE) ~= true then
		return nil
	end
	return {
		key = "preview",
		title = "Campaign Update",
		text = "New Campaign stages, bosses and rewards! Tap NOTIFY ME and Roblox will remind you when it starts.",
		startsAt = now() + PREVIEW_SECONDS,
		endsAt = now() + PREVIEW_SECONDS + 7 * 86400,
		going = false,
	}
end

local function fetch(): boolean
	local ok, list = pcall(function()
		return SocialService:GetUpcomingExperienceEventsAsync()
	end)
	if not ok then
		log:Debug("upcoming events failed: %s", tostring(list))
		return false
	end
	local found: { Event } = {}
	if type(list) == "table" then
		for _, raw in list :: { any } do
			local parsed = parse(raw)
			if parsed then
				table.insert(found, parsed)
			end
		end
	end
	upcoming = found
	return true
end

-- A config entry, filled in from its Roblox event where the config leaves a field out.
local function fromConfig(entry: { [string]: any }): Event?
	local id: string? = entry.eventId
	local linked: Event? = nil
	for _, candidate in upcoming do
		if id and candidate.id == id then
			linked = candidate
		end
	end
	local startsAt = entry.startsAt or (linked and linked.startsAt)
	local endsAt = entry.endsAt or (linked and linked.endsAt)
	if not startsAt or not endsAt then
		return nil
	end
	return {
		id = id,
		key = id or entry.title or "event",
		title = entry.title or (linked and linked.title) or "EVENT",
		text = entry.text or (linked and linked.text) or "",
		startsAt = startsAt,
		endsAt = endsAt,
		thumbnail = entry.image or (linked and linked.thumbnail),
		going = (linked ~= nil and linked.going) or (id ~= nil and goingIds[id] == true),
	}
end

-- The first configured event that has not ended; Roblox's soonest when the config lists none.
local function choose(): Event?
	local entries = configured
	if entries and #entries > 0 then
		for _, entry in entries do
			local found = fromConfig(entry)
			if found and found.endsAt > now() then
				return found
			end
		end
	else
		for _, found in upcoming do
			if found.endsAt > now() then
				return found
			end
		end
	end
	return preview()
end

local function live(target: Event): boolean
	return now() >= target.startsAt
end

local function paint()
	local ui, current = view, event
	if not ui or not current then
		return
	end
	local started = live(current)
	setText(ui.name, string.upper(current.title))
	setText(ui.text, current.text)
	setText(ui.caption, if started then "LIVE NOW! ENDS IN" else "STARTS IN")
	setText(ui.timer, countdown(if started then current.endsAt - now() else current.startsAt - now()))
	if ui.thumbnail then
		ui.thumbnail.Image = current.thumbnail or ""
	end
	-- Roblox refuses an RSVP once the event has started.
	local canNotify = not started and not current.going and current.id ~= nil
	if ui.notify then
		ui.notify.Visible = canNotify
	end
	if ui.going then
		ui.going.Visible = not canNotify
		setText(ui.going, if started then "IT'S ON!" elseif current.going then "YOU'RE GOING!" else "COMING SOON!")
	end
end

local function refresh()
	event = choose()
	local button = hudButton
	if button then
		button.Visible = event ~= nil and LobbyPace.IsUnlocked(UNLOCK)
	end
	paint()
end

local function notify()
	local current = event
	local id = current and current.id
	if prompting or not current or not id or live(current) then
		return
	end
	prompting = true
	local ok, status = pcall(function()
		return SocialService:PromptRsvpToEventAsync(id)
	end)
	prompting = false
	if not ok then
		log:Warn("RSVP prompt for event %s failed: %s", id, tostring(status))
		return
	end
	if status == Enum.RsvpStatus.Going then
		goingIds[id] = true
		Sfx.Play("UI_Open")
	else
		goingIds[id] = nil
	end
	refresh()
end

-- Opens the event popup; false when there is no event or the popup is not authored.
function EventController:Show(): boolean
	if not view or not event then
		return false
	end
	paint()
	LobbyPanels.Open(PANEL_NAME)
	return true
end

function EventController:HasEvent(): boolean
	return event ~= nil
end

local function lobbyClear(): boolean
	local player = Players.LocalPlayer
	local doors = Loader.TransitionController
	return player:GetAttribute("InMatch") ~= true
		and player:GetAttribute("LobbyGuide") == nil
		and LobbyPanels.Current() == nil
		and not UiFocus.IsFocused()
		and (doors == nil or doors:IsOpen())
end

-- A first match pays XP, so a player with none has not played a round yet (the first match or the tutorial).
local function playedARound(): boolean
	local data = Players.LocalPlayer:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	return xp ~= nil and xp:IsA("NumberValue") and xp.Value > 0
end

local function autoShow()
	while true do
		task.wait(CHECK_SECONDS)
		refresh()
		local current = event
		local key = if current then `{current.key}:{if live(current) then "Live" else "Soon"}` else nil
		local due = current ~= nil
			and key ~= nil
			and not shownThisSession[key]
			and not (current.going and not live(current))
		local ready = due and LobbyPace.IsUnlocked(UNLOCK) and lobbyClear() and playedARound()
		if ready and LobbyPace.Ready(MOMENT) and EventController:Show() then
			LobbyPace.Shown(MOMENT)
			shownThisSession[key :: string] = true
		end
	end
end

local function poll()
	while true do
		local ok = fetch()
		refresh()
		task.wait(if ok then FETCH_SECONDS else RETRY_SECONDS)
	end
end

local function bind(gui: Instance)
	janitor:Cleanup()
	local root = gui:FindFirstChild(ROOT_NAME)
	if not root or not root:IsA("GuiObject") then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing", GUI_NAME, ROOT_NAME)
		return
	end
	root.Visible = false
	local thumbnail = root:FindFirstChild("thumbnail", true)
	local notifyButton = root:FindFirstChild("notify_button", true)
	view = {
		root = root,
		name = label(root, "event_name"),
		text = label(root, "event_text"),
		thumbnail = if thumbnail and thumbnail:IsA("ImageLabel") then thumbnail else nil,
		caption = label(root, "timer_caption"),
		timer = label(root, "timer_text"),
		notify = if notifyButton and notifyButton:IsA("GuiButton") then notifyButton else nil,
		going = label(root, "going_text"),
	}
	if notifyButton and notifyButton:IsA("GuiButton") then
		janitor:Add(notifyButton.Activated:Connect(function()
			task.spawn(notify)
		end), "Disconnect")
	end
	local closeButton = root:FindFirstChild("close", true)
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(function()
			LobbyPanels.Close(PANEL_NAME)
		end), "Disconnect")
	end
	janitor:Add(RunService.Heartbeat:Connect(function()
		if root.Visible then
			paint()
		end
	end), "Disconnect")
	paint()
end

local function bindHud(gui: Instance)
	local button = gui:FindFirstChild(HUD_BUTTON, true)
	if not button or not button:IsA("GuiButton") then
		log:WarnOnce(HUD_BUTTON, "%s has no %s", HUD_GUI, HUD_BUTTON)
		return
	end
	hudButton = button
	button.Activated:Connect(function()
		EventController:Show()
	end)
	refresh()
end

local function applyConfig(data: any)
	local list = if type(data) == "table" then data.events else nil
	if type(list) ~= "table" then
		return
	end
	local entries: { { [string]: any } } = {}
	for _, entry in list do
		if type(entry) ~= "table" then
			continue
		end
		table.insert(entries, {
			eventId = if type(entry.eventId) == "string" then entry.eventId else nil,
			title = if type(entry.title) == "string" then entry.title else nil,
			text = if type(entry.text) == "string" then entry.text else nil,
			image = if type(entry.image) == "string" then entry.image else nil,
			startsAt = if type(entry.startsAt) == "number" then entry.startsAt else nil,
			endsAt = if type(entry.endsAt) == "number" then entry.endsAt else nil,
		})
	end
	configured = entries
	refresh()
end

function EventController:Init() end

function EventController:Start()
	LobbyPanels.Register(PANEL_NAME, {
		open = function()
			local ui = view
			if ui then
				ui.root.Visible = true
			end
		end,
		close = function()
			local ui = view
			if ui then
				ui.root.Visible = false
			end
		end,
		root = function(): GuiObject?
			local ui = view
			return if ui then ui.root else nil
		end,
	})
	LiveEvents.OnClientEvent:Connect(applyConfig)
	PullRetry.Run(RequestLiveEvents, function(): boolean
		return configured ~= nil
	end, "LiveEvents")
	ClientReady.BindGui(GUI_NAME, bind)
	ClientReady.BindGui(HUD_GUI, bindHud)
	task.spawn(poll)
	task.spawn(autoShow)
end

return EventController
