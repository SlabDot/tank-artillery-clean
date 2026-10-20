--!strict
-- Keeps one authored lobby panel open at a time. Each panel controller registers how it opens and
-- closes; the lobby HUD buttons and the panels themselves go through Open/Close here.

local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local UiFocus = require("../Core/Ui/UiFocus")
local UiMotion = require("../Core/Ui/UiMotion")

-- `root` returns the panel's frame, which then pops in and out and gets button feedback; a full-screen panel gives
-- `slides` instead, and its parts slide in and out from their edges. A `sharp` panel leaves the world unblurred, for
-- panels that show the lobby tank beside them. `tabs` moves to the next (1) or previous (-1) tab or page, for a
-- gamepad's bumpers.
export type Panel = {
	open: () -> (),
	close: () -> (),
	root: (() -> GuiObject?)?,
	slides: (() -> { UiMotion.Slide })?,
	sharp: boolean?,
	tabs: ((step: number) -> ())?,
}

local LobbyPanels = {}

-- Fires with the open panel's name (nil once none is) whenever that changes.
LobbyPanels.Changed = Signal.new()

local log = Log.new("LobbyPanels")
local panels: { [string]: Panel } = {}
local animated: { [GuiObject]: boolean } = setmetatable({} :: any, { __mode = "k" })
local current: string? = nil

local function frameOf(panel: Panel): GuiObject?
	return if panel.root then panel.root() else nil
end

-- One-time setup of a panel's frame. A big panel has hundreds of buttons, so this runs when the panel registers
-- (under the loading screen) rather than as a hitch on its first open.
local function prepare(frame: GuiObject)
	if animated[frame] then
		return
	end
	animated[frame] = true
	-- Panel art does not capture clicks by itself; without this a click on the header or an empty part of the panel
	-- falls through to the UiFocus shade behind it and closes the panel.
	frame.Active = true
	UiMotion.Buttons(frame)
end

function LobbyPanels.Register(name: string, panel: Panel)
	panels[name] = panel
	task.defer(function()
		local frame = frameOf(panel)
		if frame then
			prepare(frame)
		end
	end)
end

function LobbyPanels.Open(name: string)
	local panel = panels[name]
	if not panel then
		log:WarnOnce(`open_{name}`, "Open(%s): no panel is registered under that name; nothing opens", name)
		return
	end
	if current and current ~= name then
		LobbyPanels.Close(current)
	end
	current = name
	UiFocus.Focus(`Panel:{name}`, function()
		LobbyPanels.Close(name)
	end, panel.sharp, frameOf(panel))
	panel.open()
	local frame = frameOf(panel)
	if not frame and panel.root then
		log:WarnOnce(name, "panel %s opened without its authored frame", name)
	end
	if frame then
		prepare(frame)
		if panel.slides then
			UiMotion.SlideIn(frame, panel.slides())
		else
			UiMotion.Open(frame)
		end
	end
	LobbyPanels.Changed:Fire(name)
end

-- The HUD only slides back once the panel has finished closing, so the two never move at once.
function LobbyPanels.Close(name: string?)
	local target = name or current
	local panel = if target then panels[target] else nil
	if target == current then
		current = nil
		LobbyPanels.Changed:Fire(nil)
	end
	if not target then
		return
	end
	local key = `Panel:{target}`
	local frame = if panel then frameOf(panel) else nil
	if panel and frame then
		local function done()
			panel.close()
			UiFocus.Unfocus(key)
		end
		if panel.slides then
			UiMotion.SlideOut(frame, panel.slides(), done)
		else
			UiMotion.Close(frame, done)
		end
		return
	end
	if panel then
		panel.close()
	end
	UiFocus.Unfocus(key)
end

function LobbyPanels.Toggle(name: string)
	if current == name then
		LobbyPanels.Close(name)
	else
		LobbyPanels.Open(name)
	end
end

-- A full-screen panel slides its parts in from the edges instead of popping a window.
function LobbyPanels.IsFullScreen(name: string?): boolean
	local panel = if name then panels[name] else nil
	return panel ~= nil and panel.slides ~= nil
end

function LobbyPanels.Current(): string?
	return current
end

-- Moves the open panel to its next or previous tab; false when it has none.
function LobbyPanels.StepTabs(step: number): boolean
	local panel = if current then panels[current] else nil
	local tabs = panel and panel.tabs
	if not tabs then
		return false
	end
	tabs(step)
	return true
end

-- The id `step` places after `current` in `ids`, wrapping round and skipping any `usable` turns down.
function LobbyPanels.Step(ids: { string }, current: string, step: number, usable: ((string) -> boolean)?): string
	local list = {}
	for _, id in ids do
		if not usable or usable(id) then
			table.insert(list, id)
		end
	end
	if #list == 0 then
		return current
	end
	local index = table.find(list, current) or 1
	return list[(index - 1 + step) % #list + 1]
end

-- The open panel's frame, if it has one.
function LobbyPanels.CurrentRoot(): GuiObject?
	local panel = if current then panels[current] else nil
	return if panel then frameOf(panel) else nil
end

-- Tucks the open panel away (or brings it back) without closing it, for a full-screen moment drawn over it.
function LobbyPanels.SetHidden(hidden: boolean)
	local panel = if current then panels[current] else nil
	local frame = if panel then frameOf(panel) else nil
	if frame then
		frame.Visible = not hidden
	end
end

return LobbyPanels
