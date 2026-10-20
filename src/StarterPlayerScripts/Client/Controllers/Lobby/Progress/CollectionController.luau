--!strict

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local CollectionConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/CollectionConfig")
local MasteryConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/MasteryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponUpgradeConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local ExplosionConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/ExplosionConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local UiMotion = require("../../Core/Ui/UiMotion")
local UiFocus = require("../../Core/Ui/UiFocus")
local PopupShade = require("../../Core/Ui/PopupShade")
local RewardFly = require("../../Core/Ui/RewardFly")
local GrantCard = require("./GrantCard")

local CollectionState = Packet("CollectionState")
local ClaimCollection = Packet("ClaimCollection")

local GUI_NAME = "LobbyCollection"
local ROOT_NAME = "Collection"
local FOCUS_KEY = "Collection"
local ROW_NAME = "level_row"
-- Levels the road shows past the player's current one.
local ROAD_AHEAD = 8
-- Claimed levels kept on the road above the first unclaimed one.
local ROAD_BEHIND = 2
-- Claimed rows fade back so the next reward stands out.
local CLAIMED_ROW_FADE = 0.7
local CLAIMED_CONTENT_FADE = 0.45
local WEAPON_COUNT = #WeaponConfig.Order

local function showCrates()
	Loader.LobbyShopController:ShowCrates()
end

local function showWeapons()
	Loader.WeaponsPanelController:Show("Weapons")
end

-- Each row's total, and where its GO button takes the player to collect more.
local CATEGORIES: { [string]: { total: number, go: () -> () } } = {
	Weapon = { total = WEAPON_COUNT, go = showCrates },
	WeaponLevel = { total = WEAPON_COUNT * (WeaponUpgradeConfig.MaxLevel - 1), go = showWeapons },
	WeaponStar = { total = WEAPON_COUNT * #MasteryConfig.Stars, go = showWeapons },
	Skin = { total = #SkinConfig.Skins, go = showCrates },
	Explosion = { total = #ExplosionConfig.Explosions, go = showCrates },
}

local CollectionController = {}

local log = Log.new("CollectionController")
CollectionController.Changed = Signal.new()

local janitor = Janitor.new()
local rowJanitor = Janitor.new()
local state = { points = 0, level = 1, claimed = 1, counts = {} :: { [string]: number }, received = false }
local root: GuiObject? = nil
local shade: PopupShade.Shade? = nil
local road: Instance? = nil
local rowTemplate: GuiObject? = nil
local categoryRows: { [string]: GuiObject } = {}

local function count(value: any, low: number): number
	return if type(value) == "number" and value == value then math.max(low, math.floor(value)) else low
end

local function find(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function setText(parent: Instance?, name: string, text: string)
	local label = find(parent, name)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

local function show(parent: Instance?, name: string, visible: boolean)
	local item = find(parent, name)
	if item and item:IsA("GuiObject") then
		item.Visible = visible
	end
end

-- The row bars are masked by a hard-edged UIGradient: an offset of fraction - 0.5 shows that much of the bar.
local function fillMask(bar: Instance?, fraction: number)
	local fill = find(bar, "BarMoving")
	local mask = fill and fill:FindFirstChildOfClass("UIGradient")
	if mask then
		mask.Offset = Vector2.new(math.clamp(fraction, 0, 1) - 0.5, 0)
	end
end

function CollectionController:Level(): number
	return state.level
end

function CollectionController:Claimable(): number
	return math.max(0, state.level - state.claimed)
end

local function close()
	local frame = root
	UiFocus.Unfocus(FOCUS_KEY)
	if shade then
		shade.hide()
	end
	if frame then
		UiMotion.Close(frame, function()
			frame.Visible = false
		end)
	end
end

-- One tap pays every level reached; the server claims them in order.
local function claimAll(from: GuiObject)
	if CollectionController:Claimable() <= 0 then
		return
	end
	Sfx.Play("UI_Pop")
	RewardFly.Claimed(from)
	ClaimCollection:Fire({})
end

local function fadeClaimed(row: GuiObject, claimed: boolean)
	if not claimed then
		return
	end
	row.BackgroundTransparency = CLAIMED_ROW_FADE
	local icon = find(row, "reward_icon")
	if icon and icon:IsA("ImageLabel") then
		icon.ImageTransparency = CLAIMED_CONTENT_FADE
	end
	for _, name in { "level_text", "reward_text" } do
		local label = find(row, name)
		if label and label:IsA("TextLabel") then
			label.TextTransparency = CLAIMED_CONTENT_FADE
		end
	end
end

local function paintRoad(frame: GuiObject)
	local parent, template = road, rowTemplate
	if not parent or not template then
		return
	end
	rowJanitor:Cleanup()
	for level = math.max(2, state.claimed + 1 - ROAD_BEHIND), state.level + ROAD_AHEAD do
		local grants = CollectionConfig.RewardFor(level)
		local claimed = level <= state.claimed
		local reached = level <= state.level
		local row = template:Clone()
		row.LayoutOrder = level
		row.Visible = true
		setText(row, "level_text", `LV {level}`)
		setText(row, "reward_text", GrantCard.Label(grants))
		local icon = find(row, "reward_icon")
		if icon and icon:IsA("ImageLabel") then
			icon.Image = GrantCard.Icon(frame, grants)
		end
		show(row, "done_icon", claimed)
		show(row, "claim_button", reached and not claimed)
		fadeClaimed(row, claimed)
		local glow = row:FindFirstChild("ready_glow")
		if glow and glow:IsA("UIStroke") then
			glow.Enabled = reached and not claimed
		end
		show(row, "locked_text", not reached)
		setText(row, "locked_text", `{CollectionConfig.PointsFor(level)} PTS`)
		local claim = find(row, "claim_button")
		if claim and claim:IsA("GuiButton") then
			rowJanitor:Add(claim.Activated:Connect(function()
				claimAll(row)
			end), "Disconnect")
		end
		row.Parent = parent
		rowJanitor:Add(row, "Destroy")
	end
	UiMotion.Buttons(parent)
end

local function paint()
	local frame = root
	if not frame then
		return
	end
	local level = state.level
	local floor, ceiling = CollectionConfig.PointsFor(level), CollectionConfig.PointsFor(level + 1)
	setText(frame, "level_text", `COLLECTION LEVEL {level}`)
	local bar = find(frame, "points_bar")
	setText(bar, "progress_text", `{state.points - floor}/{ceiling - floor}`)
	local fill = find(bar, "BarMoving")
	if fill and fill:IsA("GuiObject") then
		fill.Size = UDim2.fromScale(math.clamp((state.points - floor) / (ceiling - floor), 0, 1), 1)
	end
	local ready = CollectionController:Claimable()
	setText(
		frame,
		"next_text",
		if ready > 0
			then `{ready} REWARD{if ready == 1 then "" else "S"} TO CLAIM!`
			else `NEXT: {GrantCard.Label(CollectionConfig.RewardFor(level + 1))}`
	)
	for key, row in categoryRows do
		local category = CATEGORIES[key]
		local have = state.counts[key] or 0
		setText(row, "info_number", `{have}/{category.total}`)
		fillMask(find(row, "ProgressBar/barbkg"), have / math.max(1, category.total))
	end
	paintRoad(frame)
end

function CollectionController:Open()
	local frame = root
	if not frame then
		return
	end
	paint()
	UiFocus.Focus(FOCUS_KEY, close)
	if shade then
		shade.show()
	end
	UiMotion.Open(frame)
end

local function apply(data: any)
	if type(data) ~= "table" then
		return
	end
	local before = if state.received then state.points else nil
	state.points = count(data.points, 0)
	state.level = count(data.level, 1)
	state.claimed = count(data.claimed, 1)
	state.received = true
	table.clear(state.counts)
	if type(data.counts) == "table" then
		for key in CATEGORIES do
			state.counts[key] = count(data.counts[key], 0)
		end
	end
	paint()
	-- Anything newly collected says so, so the collection is felt outside its own popup.
	local gained = if before then state.points - before else 0
	local notifications = Loader.NotificationController
	if gained > 0 and notifications then
		if CollectionController:Claimable() > 0 then
			notifications:ShowAction(`+{gained} COLLECTION · LEVEL {state.level} REWARD READY!`, "success", "CLAIM", function()
				CollectionController:Open()
			end)
		else
			notifications:Show(`+{gained} COLLECTION`, "success")
		end
	end
	CollectionController.Changed:Fire()
end

local function bind(gui: Instance)
	janitor:Cleanup()
	rowJanitor:Cleanup()
	table.clear(categoryRows)
	local frame = gui:FindFirstChild(ROOT_NAME)
	if not frame or not frame:IsA("GuiObject") then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing; the collection panel is not bound", GUI_NAME, ROOT_NAME)
		return
	end
	root = frame
	frame.Visible = false
	shade = PopupShade.Bind(gui, close, janitor)
	road = find(frame, "levels")
	-- The authored sample rows stay in Studio; the first is kept as the template for the real road.
	local samples: { Instance } = if road then road:GetChildren() else {}
	for _, row in samples do
		if row.Name == ROW_NAME and row:IsA("GuiObject") then
			rowTemplate = rowTemplate or row
			row.Parent = nil
		end
	end
	if rowTemplate then
		janitor:Add(rowTemplate, "Destroy")
	end
	local holder = find(frame, "categories")
	local rows: { Instance } = if holder then holder:GetChildren() else {}
	for _, row in rows do
		local key = row:GetAttribute("Category")
		local category = if type(key) == "string" then CATEGORIES[key] else nil
		if not category or not row:IsA("GuiObject") then
			continue
		end
		categoryRows[key :: string] = row
		local go = find(row, "go_button")
		if go and go:IsA("GuiButton") then
			janitor:Add(go.Activated:Connect(function()
				close()
				category.go()
			end), "Disconnect")
		end
	end
	local closeButton = find(frame, "close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(close), "Disconnect")
	end
	UiMotion.Buttons(frame)
	paint()
end

function CollectionController:Init() end

function CollectionController:Start()
	CollectionState.OnClientEvent:Connect(apply)
	ClientReady.BindGui(GUI_NAME, bind)
end

return CollectionController
