--!strict
-- Keeps one authored lobby panel open at a time. Each panel controller registers how it opens and
-- closes; the lobby HUD buttons and the panels themselves go through Open/Close here.
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

-- `root` returns the panel's frame, which then pops in and out and gets button feedback; a full-screen panel gives
-- `slides` instead, and its parts slide in and out from their edges. A `sharp` panel leaves the world unblurred, for
-- panels that show the lobby tank beside them.
export type Panel = {
	open: () -> (),
	close: () -> (),
	root: (() -> GuiObject?)?,
	slides: (() -> { UiMotion.Slide })?,
	sharp: boolean?,
}

local LobbyPanels = {}

local panels: { [string]: Panel } = {}
local animated: { [GuiObject]: boolean } = setmetatable({} :: any, { __mode = "k" })
local current: string? = nil

local function frameOf(panel: Panel): GuiObject?
	return if panel.root then panel.root() else nil
end

function LobbyPanels.Register(name: string, panel: Panel)
	panels[name] = panel
end

function LobbyPanels.Open(name: string)
	local panel = panels[name]
	if not panel then
		warn(`[LobbyPanels] no panel named {name}`)
		return
	end
	if current and current ~= name then
		LobbyPanels.Close(current)
	end
	current = name
	UiFocus.Focus(`Panel:{name}`, function()
		LobbyPanels.Close(name)
	end, panel.sharp)
	panel.open()
	local frame = frameOf(panel)
	if frame then
		if not animated[frame] then
			animated[frame] = true
			-- Panel art does not capture clicks by itself; without this a click on the header or an empty part
			-- of the panel falls through to the UiFocus shade behind it and closes the panel.
			frame.Active = true
			UiMotion.Buttons(frame)
		end
		if panel.slides then
			UiMotion.SlideIn(frame, panel.slides())
		else
			UiMotion.Open(frame)
		end
	end
end

-- The HUD only slides back once the panel has finished closing, so the two never move at once.
function LobbyPanels.Close(name: string?)
	local target = name or current
	local panel = if target then panels[target] else nil
	if target == current then
		current = nil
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

function LobbyPanels.Current(): string?
	return current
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
