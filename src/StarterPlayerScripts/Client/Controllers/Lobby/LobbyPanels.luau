--!strict
-- Keeps one authored lobby panel open at a time. Each panel controller registers how it opens and
-- closes; the lobby HUD buttons and the panels themselves go through Open/Close here.
local UiFocus = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiFocus"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

-- `root` returns the panel's frame, which then pops in and out and gets button feedback.
export type Panel = { open: () -> (), close: () -> (), root: (() -> GuiObject?)? }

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
	end)
	panel.open()
	local frame = frameOf(panel)
	if frame then
		if not animated[frame] then
			animated[frame] = true
			UiMotion.Buttons(frame)
		end
		UiMotion.Open(frame)
	end
end

function LobbyPanels.Close(name: string?)
	local target = name or current
	local panel = if target then panels[target] else nil
	if panel then
		local frame = frameOf(panel)
		if frame then
			UiMotion.Close(frame, panel.close)
		else
			panel.close()
		end
	end
	if target then
		UiFocus.Unfocus(`Panel:{target}`)
	end
	if target == current then
		current = nil
	end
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

return LobbyPanels
