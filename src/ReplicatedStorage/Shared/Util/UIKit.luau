--!strict
--[[
	UIKit — shared helpers for the UI kit (place-authored ScreenGuis).

	WHY THIS EXISTS
	Every piece of text in this kit is authored as a TWO-LAYER PAIR: an outer
	TextLabel holding the dark drop-shadow, and a direct TextLabel CHILD holding
	the light front face (usually with a UIGradient/UIStroke on it). Both carry
	the SAME string.

		Currencys.Bananas.Quantity            TextLabel  TextColor3 = black
		  └─ TextLabel                        TextLabel  TextColor3 = white  <- the one you read

	Writing only the outer label leaves the old value visibly stacked on top of
	the new one. So NEVER set .Text directly on kit labels — go through
	UIKit.SetText, which writes the whole stack.

	The same doubling applies to buttons: ButtonExit.TextLabel.TextLabel. Use
	UIKit.SetButtonText for those.

	PANEL SHELL
	Every popup panel is its own ScreenGui with a uniform shell:

		<Panel>                     ScreenGui
		  └─ Frame                  the window
		       ├─ Header            FrameName / ButtonExit / (panel extras)
		       └─ Content           the panel's actual body

	UIKit.Panel resolves that shell in one call so controllers stop hand-rolling
	nil-guarded FindFirstChild chains.
--]]

local UIKit = {}

--[[
	Set text on a kit label, including its shadow/front twin.

	Accepts the OUTER label (the usual case) and mirrors the string down into a
	direct TextLabel child if one exists. Passing the inner label directly also
	works — it just has no children to mirror into.
]]
function UIKit.SetText(label: Instance?, text: string)
	if not label or not label:IsA("TextLabel") then return end
	label.Text = text
	for _, child in ipairs(label:GetChildren()) do
		if child:IsA("TextLabel") then
			child.Text = text
		end
	end
end

--[[
	Set the caption on a kit button. The label inside a button is itself a
	two-layer pair, so the real path is Button.TextLabel.TextLabel — this walks
	whichever depth the author used.
]]
function UIKit.SetButtonText(button: Instance?, text: string)
	if not button then return end
	local label = button:FindFirstChild("TextLabel")
	if label and label:IsA("TextLabel") then
		UIKit.SetText(label, text)
	end
end

--[[
	Recolour a kit label and its twin. Only the FRONT layer takes the colour —
	the outer shadow layer stays dark, otherwise the text loses its outline.
	Returns the labels touched so a caller can tween them back.
]]
function UIKit.SetFrontColor(label: Instance?, color: Color3): { TextLabel }
	local touched: { TextLabel } = {}
	if not label or not label:IsA("TextLabel") then return touched end

	local front: TextLabel? = nil
	for _, child in ipairs(label:GetChildren()) do
		if child:IsA("TextLabel") then
			front = child
			break
		end
	end

	-- No twin: this label IS the visible face, so colour it directly.
	local target = front or label
	target.TextColor3 = color
	table.insert(touched, target)
	return touched
end

--[[
	The visible front face of a kit label — the layer whose colour a caller
	should tween. Falls back to the label itself when it has no twin.
]]
function UIKit.FrontLabel(label: Instance?): TextLabel?
	if not label or not label:IsA("TextLabel") then return nil end
	for _, child in ipairs(label:GetChildren()) do
		if child:IsA("TextLabel") then
			return child
		end
	end
	return label
end

--[[
	Put an asset id into an item icon, correctly.

	⚠️ EVERY `ItemImage` IN THE KIT IS AUTHORED `ScaleType.Crop`. Crop scales an image
	to COVER its frame and cuts off the overflow, so a wide render (wider than it is
	tall) was being zoomed in until the frame was full and then trimmed — the icon
	read as blurry (upscaled well past its native size) and clipped (you never saw
	the whole image). The one icon that looked right, the HUD Starter Pack slot, is
	the one authored `Fit`.

	So every code path that writes an icon goes through here and forces `Fit`: the
	whole image, letterboxed, never upscaled past the frame. Fixing it at write time
	rather than only in the place file means a newly authored card — or a template
	someone copies from an old one — cannot bring the bug back.

	Returns true when an icon was actually shown, so callers can fall back to a 3D
	render on an empty id.
]]
function UIKit.SetIcon(image: Instance?, assetId: string?): boolean
	if not (image and image:IsA("ImageLabel")) then return false end
	if type(assetId) ~= "string" or assetId == "" then
		image.Visible = false
		return false
	end
	image.Image = assetId
	image.ScaleType = Enum.ScaleType.Fit
	image.Visible = true
	return true
end

--[[
	Walk an ordered path of child names, falling back to a recursive search for
	the LAST segment when the strict path is missing. Returns nil rather than
	erroring so a controller can warn-and-continue on a renamed frame.
]]
function UIKit.Resolve(root: Instance?, path: { string }): Instance?
	if not root then return nil end

	local node: Instance? = root
	for _, name in ipairs(path) do
		if not node then break end
		node = node:FindFirstChild(name)
	end
	if node then return node end

	local last = path[#path]
	return last and root:FindFirstChild(last, true) or nil
end

function UIKit.ResolveLabel(root: Instance?, path: { string }): TextLabel?
	local found = UIKit.Resolve(root, path)
	return (found and found:IsA("TextLabel")) and found or nil
end

function UIKit.ResolveButton(root: Instance?, path: { string }): GuiButton?
	local found = UIKit.Resolve(root, path)
	return (found and found:IsA("GuiButton")) and found or nil
end

export type Panel = {
	Gui: ScreenGui,
	Frame: GuiObject,
	Header: Instance?,
	Content: Instance?,
	ButtonExit: GuiButton?,
}

--[[
	Resolve the standard panel shell out of a PlayerGui by ScreenGui name.
	Yields (bounded) for the ScreenGui so it works from a Start() that races the
	first replication of StarterGui.
]]
--[[
	Resolve a panel, whichever of the TWO kits it belongs to.

	  1. OWN SCREENGUI (the imported shop kit):
	         PlayerGui.<name>.Frame  { Header.ButtonExit, Content }
	  2. HUD CENTRE (the "Swift" centre set):
	         PlayerGui.HUD.Center.<name>  { BACKGROUND.Close, HOLDER }
	  3. MAIN (the in-match kit):
	         PlayerGui.Main.<name>        { Close.TextButton, ScrollingFrame }

	Panels get MOVED between these homes (Settings and DailyRewards were both
	relocated into HUD.Center on 2026-08-24), and every consumer of this function
	nil-guards and goes headless when it returns nil — so a move silently turned
	those features off with only a warn to show for it. Resolving both shapes here
	means the move is a non-event for callers.

	`Gui` is the ScreenGui to toggle: the panel's own for (1), the HUD for (2) —
	so never disable `Gui` for a centre panel, toggle `Frame.Visible` instead.
]]
function UIKit.Panel(playerGui: Instance?, name: string, timeout: number?): Panel?
	if not playerGui then return nil end

	-- A timeout of 0 is a non-yielding probe (callers retry it); WaitForChild rejects 0 outright.
	local mayWait = timeout == nil or timeout > 0
	local gui: Instance? = nil
	local frame: Instance? = nil

	-- (1) its own ScreenGui, already present
	local own = playerGui:FindFirstChild(name)
	if own and own:IsA("ScreenGui") then
		gui = own
		frame = own:FindFirstChild("Frame")
	end

	-- (2) a plain Frame parked under HUD.Center
	if not frame then
		local hud = playerGui:FindFirstChild("HUD") or (mayWait and playerGui:WaitForChild("HUD", 5) or nil)
		local centre = hud and (hud:FindFirstChild("Center") or hud:FindFirstChild("Centre"))
		local f = centre and centre:FindFirstChild(name)
		if f and f:IsA("GuiObject") then
			gui, frame = hud, f
		end
	end

	-- (3) a plain Frame under the Main ScreenGui (the in-match kit)
	if not frame then
		local main = playerGui:FindFirstChild("Main") or (mayWait and playerGui:WaitForChild("Main", 5) or nil)
		local f = main and main:FindFirstChild(name)
		if f and f:IsA("GuiObject") then
			gui, frame = main, f
		end
	end

	-- (4) none yet — it may still be replicating; wait for the ScreenGui form.
	if not frame then
		if not mayWait then return nil end
		gui = playerGui:WaitForChild(name, timeout or 30)
		if not gui or not gui:IsA("ScreenGui") then return nil end
		frame = gui:FindFirstChild("Frame")
	end
	if not frame or not frame:IsA("GuiObject") then return nil end

	-- Header/Content/exit are named differently in the two kits; accept both.
	local header = frame:FindFirstChild("Header") or frame:FindFirstChild("BACKGROUND")
	local content = frame:FindFirstChild("Content") or frame:FindFirstChild("HOLDER")

	--[[
		⚠️ MAKE EVERY SCROLL LIST ACTUALLY CLIP.

		The imported kit ships its ScrollingFrames with ClipsDescendants = FALSE, so
		every panel built from it inherits the fault.
		A scroller that does not clip keeps PAINTING its cards after they
		have scrolled out of the scroll window, so item art bleeds past the bottom of
		the list and floats over the panel behind it. It reads like a ZIndex fault and
		is not one — clipping and draw order are independent, and no amount of ZIndex
		will crop something whose container refuses to crop it.

		It is only bounded at all because `Content` above DOES clip, which is why the
		spill stops at the panel edge instead of covering the screen.

		Fixed here rather than in six controllers because all six resolve their panel
		through this function, and a seventh panel added later gets it for free. It is
		also idempotent, so repeat Panel() calls cost nothing.

		⚠️ ONLY the scrollers, and only under Content. The CARD frames are deliberately
		   non-clipping — their sunbursts and oversized item art are drawn to spill
		   outside the card — and clipping those would crop the art the kit intends.
	]]
	if content then
		for _, d in ipairs(content:GetDescendants()) do
			if d:IsA("ScrollingFrame") and not d.ClipsDescendants then
				d.ClipsDescendants = true
			end
		end
		if content:IsA("ScrollingFrame") and not content.ClipsDescendants then
			content.ClipsDescendants = true
		end
	end

	return {
		Gui = gui :: any,
		Frame = frame :: any,
		Header = header,
		Content = content,
		ButtonExit = UIKit.ResolveButton(header or frame, { "ButtonExit" })
			or UIKit.ResolveButton(header or frame, { "Close" }),
	}
end

--[[
	Let authored UIGradients render at the colours they were actually drawn in.

	⚠️ A UIGradient MULTIPLIES its host's colour — it does not replace it. So a
	   vivid rainbow ColorSequence sitting on a Frame whose BackgroundColor3 is
	   (104,104,104) renders at 104/255 = 41% brightness: muddy, desaturated, grey.
	   WorldLabel.Text documents the same trap for text ("a gold gradient over an
	   already-gold TextColor3 comes out muddy") and forces white there for exactly
	   this reason.

	The whole Store kit is authored that way — every card shell is (104,104,104) at
	25% opacity under a gradient — which is why the shop read as grey however bright
	the gradients themselves were.

	This walks `root` and, for every GuiObject carrying a UIGradient:
	  * sets the background (and an image's ImageColor3) to WHITE, so the gradient
	    shows at full authored strength, and
	  * if the host is washed out — more transparent than `minOpacity` — brings it up
	    to that, because a vivid gradient at 25% opacity is still a pale one.

	⚠️ BACKGROUNDS ONLY. This used to whiten ImageColor3 on gradient-bearing images
	   too, and that was wrong: the decorative overlays in this kit (`Pattern`,
	   `SunBurst`) are deliberately TINTED and deliberately faded — one SunBurst is
	   authored at (0,255,0) — so whitening them threw away authored art direction
	   and made outlines and glows read wrong. A muddy CARD is the problem being
	   solved here; a tinted overlay is not.

	DELIBERATELY SKIPS fully-transparent hosts (BackgroundTransparency >= 0.99). Their
	gradient is there to tint an Image or a UIStroke, not a fill, and forcing a
	background onto them would paint slabs the kit never authored.

	UIStroke colours are never touched either: several cards use a gradient over a
	near-black stroke as their OUTLINE, and whitening that would erase it.

	Returns how many hosts it changed, so a caller can log a no-op rather than
	silently doing nothing when a kit is re-authored.
]]
function UIKit.UnmuteGradients(root: Instance?, minOpacity: number?): number
	if not root then return 0 end
	local floor = math.clamp(tonumber(minOpacity) or 0.85, 0, 1)
	local white = Color3.new(1, 1, 1)
	local touched = 0

	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("UIGradient") then
			local host = d.Parent
			if host and host:IsA("GuiObject") then
				local changed = false
				if host.BackgroundTransparency < 0.99 then
					if host.BackgroundColor3 ~= white then
						host.BackgroundColor3 = white
						changed = true
					end
					if (1 - host.BackgroundTransparency) < floor then
						host.BackgroundTransparency = 1 - floor
						changed = true
					end
				end

				if changed then touched += 1 end
			end
		end
	end
	return touched
end

return UIKit
