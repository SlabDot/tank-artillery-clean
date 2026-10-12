--!strict
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local UiMotion = require("../../Core/Ui/UiMotion")
local WeaponsPanelEntries = require("./WeaponsPanelEntries")
local Kit = require("./WeaponsPanelKit")

local TAG_POP = 0.6
local MASK_NAMES = { "mask_top", "mask_bottom", "mask_left", "mask_right" }
-- Set on range_view in Studio: the pixel size of the masks' backdrop picture.
local ART_SIZE_ATTRIBUTE = "ArtSize"

type Entry = WeaponsPanelEntries.Entry

local WeaponsPanelRange = {}

local root: GuiObject? = nil
local panelName = ""
-- While the range plays it shows through `range_window`, the rest of the screen covered by `range_view`'s backdrop.
local rangeView: GuiObject? = nil
local rangeWindow: GuiObject? = nil
local rangeShown = false

-- The masks around the live preview each show their own slice of one backdrop picture spread over all of them
-- (cropped to cover, like a background), so its grid runs on unbroken across their seams.
local function fitMasks(view: GuiObject, janitor: Janitor.Janitor)
	local art = view:GetAttribute(ART_SIZE_ATTRIBUTE)
	if typeof(art) ~= "Vector2" then
		return
	end
	local masks: { ImageLabel } = {}
	for _, name in MASK_NAMES do
		local mask = view:FindFirstChild(name)
		if mask and mask:IsA("ImageLabel") then
			table.insert(masks, mask)
		end
	end
	local function fit()
		local low, high = Vector2.new(math.huge, math.huge), Vector2.new(-math.huge, -math.huge)
		for _, mask in masks do
			low = low:Min(mask.AbsolutePosition)
			high = high:Max(mask.AbsolutePosition + mask.AbsoluteSize)
		end
		local span = high - low
		if span.X <= 0 or span.Y <= 0 then
			return
		end
		local scale = math.max(span.X / art.X, span.Y / art.Y)
		local origin = (art - span / scale) / 2
		for _, mask in masks do
			mask.ImageRectOffset = origin + (mask.AbsolutePosition - low) / scale
			mask.ImageRectSize = mask.AbsoluteSize / scale
		end
	end
	for _, mask in masks do
		janitor:Add(mask:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit), "Disconnect")
	end
	janitor:Add(view:GetPropertyChangedSignal("Visible"):Connect(fit), "Disconnect")
	fit()
end

local function showRangeView(on: boolean)
	local view = rangeView
	if not view or rangeShown == on then
		return
	end
	rangeShown = on
	-- Shown at once, so nothing behind it flashes while the camera cuts to the range; it fades on the way out.
	UiMotion.Reveal(view, on, if on then 0 else nil)
	local tag = if on and rangeWindow then rangeWindow:FindFirstChild("live_tag") else nil
	if tag and tag:IsA("GuiObject") then
		UiMotion.Pop(tag, TAG_POP)
	end
end

-- While the lobby range plays the selection (a weapon's shot, an explosion's blast or an emote's pop), the info card
-- drops its showcase.
function WeaponsPanelRange.Live(): boolean
	local range = Loader.WeaponRangeController
	local frame = root
	return frame ~= nil and frame.Visible and range ~= nil and range:Available()
end

function WeaponsPanelRange.Sync(entry: Entry?, tab: string)
	local range = Loader.WeaponRangeController
	if not range then
		return
	end
	local live = entry ~= nil and WeaponsPanelRange.Live()
	-- A tank fills the open middle of the screen, so the window and its backdrop step aside for it.
	showRangeView(live and tab ~= "Tanks")
	if not entry or not live then
		range:Hide(panelName)
	elseif tab == "Explosions" then
		range:ShowExplosion(panelName, entry.id, rangeWindow)
	elseif tab == "Emotes" then
		range:ShowEmote(panelName, entry.id, rangeWindow)
	elseif tab == "Tanks" then
		range:ShowTank(panelName, entry.id, nil)
	else
		range:Show(panelName, entry.id, rangeWindow)
	end
end

function WeaponsPanelRange.Bind(frame: GuiObject, panel: string, janitor: Janitor.Janitor)
	root = frame
	panelName = panel
	rangeView = Kit.GuiOf(frame, "range_view")
	rangeWindow = Kit.GuiOf(frame, "range_window")
	local view = rangeView
	if view then
		view.Visible = false
		fitMasks(view, janitor)
	end
end

return WeaponsPanelRange
