--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local LevelConfig = require(ReplicatedStorage.Shared.Config.LevelConfig)
local ClientReady = require(ReplicatedStorage.Shared.Util.ClientReady)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local LevelUnlocks = require(ReplicatedStorage.Shared.Util.LevelUnlocks)
local PlayerLevel = require(ReplicatedStorage.Shared.Util.PlayerLevel)
local Sfx = require(ReplicatedStorage.Shared.Util.Sfx)
local LevelTrack = require(script.Parent:WaitForChild("LevelTrack"))
local LobbyPanels = require(script.Parent:WaitForChild("LobbyPanels"))
local UiMotion = require(script.Parent.Parent:WaitForChild("Core"):WaitForChild("UiMotion"))

local PANEL_NAME = "LevelRewards"
local GUI_NAME = "LobbyLevelRewards"
local ROOT_NAME = "Level_Rewards"
-- Other panels that open this one (the lobby HUD's UNLOCKS button is bound by LobbyHudController).
local OPENERS = {
	{ gui = "LobbyStats", path = { "Stats_2", "background", "player_background", "rewards_button" } },
}
-- The nameplate under the lobby tank always shows what playing earns next: the level coin, name, a chunky XP bar
-- that runs into the next level's reward. Tapping it opens this panel.
local HUD_GUI = "LobbyHud"
local HUD_ROOT = "HUD_3"
local LOADING_ATTRIBUTE = "LoadingScreenDone"
local ROAD_LENGTH = 1
-- The bar's mask (UIGradient transparency) turns clear here, so Offset = fill - MASK_EDGE.
local MASK_EDGE = 0.496
local FILL_SECONDS = 0.6
local ENTRANCE_FILL_DELAY = 0.5
local ENTRANCE_FILL_SECONDS = 0.9
local BADGE_POP = 1.25

type RoadNode = { root: GuiObject, icon: ImageLabel?, level: TextLabel? }

type HudProgress = {
	plate: Instance?,
	badge: GuiObject?,
	level: TextLabel?,
	shownLevel: number?,
	mask: UIGradient?,
	xpText: TextLabel?,
	road: { RoadNode },
}

local LevelRewardsController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local xpValue: NumberValue? = nil
local hud: HudProgress = { road = {} }

local function xp(): number
	return if xpValue then xpValue.Value else 0
end

local function connectButton(button: Instance?, onClick: () -> ())
	if not button or not button:IsA("GuiButton") then
		return
	end
	UiMotion.Button(button)
	janitor:Add(button.Activated:Connect(onClick), "Disconnect")
end

local function find(parent: Instance, path: { string }): Instance?
	local found: Instance? = parent
	for _, name in path do
		found = found and found:FindFirstChild(name)
	end
	return found
end

function LevelRewardsController:IsOpen(): boolean
	return root ~= nil and root.Visible
end

function LevelRewardsController:Open()
	local frame = root
	if not frame or frame.Visible then
		return
	end
	frame.Visible = true
	LevelTrack.Paint(xp(), true)
end

function LevelRewardsController:Close()
	LevelTrack.Stop()
	if root then
		root.Visible = false
	end
end

local function page(direction: number, button: Instance?)
	if LevelTrack.Page(direction) then
		Sfx.Play("UI_Pop")
	elseif button and button:IsA("GuiObject") then
		UiMotion.Shake(button)
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local frame = gui and gui:FindFirstChild(ROOT_NAME)
	local background = frame and frame:FindFirstChild("background")
	if not frame or not frame:IsA("GuiObject") or not background then
		warn(`[LevelRewardsController] {GUI_NAME}/{ROOT_NAME}/background is missing`)
		return false
	end
	frame.Visible = false
	root = frame
	LevelTrack.Bind(background)
	local left, right = background:FindFirstChild("left_button"), background:FindFirstChild("right_button")
	connectButton(left, function()
		page(-1, left)
	end)
	connectButton(right, function()
		page(1, right)
	end)
	connectButton(background:FindFirstChild("close"), function()
		LobbyPanels.Close(PANEL_NAME)
	end)
	return true
end

local function textIn(parent: Instance?, name: string): TextLabel?
	local found = parent and parent:FindFirstChild(name, true)
	return if found and found:IsA("TextLabel") then found else nil
end

-- The reward reaching `level` gives, as art: its render, else the plate's Icon_<kind|item> attribute.
local function rewardArt(level: number): string
	local unlocks = LevelUnlocks.At(level)
	local chosen = unlocks[1]
	for _, unlock in unlocks do
		if LevelUnlocks.IsPlayable(unlock) then
			chosen = unlock
			break
		end
	end
	local image = if chosen then LevelUnlocks.Image(chosen) else ""
	if image ~= "" or not hud.plate then
		return image
	end
	local key = if chosen and chosen.kind == "Item" and chosen.id then chosen.id elseif chosen then chosen.kind else "Default"
	local art = hud.plate:GetAttribute(`Icon_{key}`) or hud.plate:GetAttribute("Icon_Default")
	return if type(art) == "string" then art else ""
end

local function levelFraction(inLevel: number, need: number): number
	return inLevel / math.max(1, need)
end

local function fillOffset(fraction: number): Vector2
	return Vector2.new(math.clamp(fraction, 0, 1) - MASK_EDGE, 0)
end

local function popBadge()
	if hud.badge then
		UiMotion.Pop(hud.badge, BADGE_POP)
	end
end

-- A level-up runs the bar to the end, pops the star, then fills the new level from empty.
local function fillTo(mask: UIGradient, fraction: number, levelledUp: boolean)
	if not levelledUp then
		UiMotion.Fill(mask, fillOffset(fraction), FILL_SECONDS)
		return
	end
	UiMotion.Fill(mask, fillOffset(1), FILL_SECONDS)
	task.delay(FILL_SECONDS, function()
		popBadge()
		mask.Offset = fillOffset(0)
		UiMotion.Fill(mask, fillOffset(fraction), FILL_SECONDS)
	end)
end

local function paintHud(animate: boolean?)
	local level, inLevel, need = PlayerLevel.FromXp(xp())
	local levelledUp = hud.shownLevel ~= nil and level > hud.shownLevel
	hud.shownLevel = level
	if hud.level then
		hud.level.Text = tostring(level)
	end
	if hud.xpText then
		hud.xpText.Text = `{Format.Comma(inLevel)} / {Format.Comma(need)} XP`
	end
	local mask = hud.mask
	if mask then
		local fraction = levelFraction(inLevel, need)
		if animate then
			fillTo(mask, fraction, levelledUp)
		else
			mask.Offset = fillOffset(fraction)
		end
	end
	for index, node in hud.road do
		local reward = level + index
		node.root.Visible = reward <= LevelConfig.MaxLevel
		if node.icon then
			node.icon.Image = rewardArt(reward)
		end
		if node.level then
			node.level.Visible = node.root.Visible
			node.level.Text = `LV {reward}`
		end
	end
end

local function bindHud()
	task.spawn(function()
		local gui = ClientReady.WaitForGui(HUD_GUI)
		local root = gui and gui:FindFirstChild(HUD_ROOT)
		local plate = root and root:FindFirstChild("level_plate", true)
		if not plate then
			return
		end
		local moving = plate:FindFirstChild("BarMoving", true)
		local road: { RoadNode } = {}
		for index = 1, ROAD_LENGTH do
			local node = plate:FindFirstChild(`reward_{index}`)
			local icon = node and node:FindFirstChild("icon")
			if node and node:IsA("GuiObject") then
				table.insert(road, {
					root = node,
					icon = if icon and icon:IsA("ImageLabel") then icon else nil,
					level = textIn(plate, `level_{index}`),
				})
			end
		end
		local badge = plate:FindFirstChild("level_badge")
		hud = {
			plate = plate,
			badge = if badge and badge:IsA("GuiObject") then badge else nil,
			level = textIn(plate, "Number_label"),
			mask = moving and moving:FindFirstChildOfClass("UIGradient"),
			xpText = textIn(plate, "xp_text"),
			road = road,
		}
		local name = textIn(plate, "player_name")
		if name then
			name.Text = string.upper(Players.LocalPlayer.DisplayName)
		end
		connectButton(plate:FindFirstChildWhichIsA("GuiButton"), function()
			LobbyPanels.Open(PANEL_NAME)
		end)
		local next = road[1]
		if next then
			UiMotion.Breathe(next.root)
		end
		paintHud()
		local player = Players.LocalPlayer
		if player:GetAttribute(LOADING_ATTRIBUTE) ~= true then
			player:GetAttributeChangedSignal(LOADING_ATTRIBUTE):Wait()
		end
		local mask = hud.mask
		if mask then
			mask.Offset = fillOffset(0)
			task.delay(ENTRANCE_FILL_DELAY, function()
				local _, inLevel, need = PlayerLevel.FromXp(xp())
				UiMotion.Fill(mask, fillOffset(levelFraction(inLevel, need)), ENTRANCE_FILL_SECONDS)
				popBadge()
			end)
		end
	end)
end

local function bindOpeners()
	for _, opener in OPENERS do
		task.spawn(function()
			local gui = ClientReady.WaitForGui(opener.gui)
			connectButton(gui and find(gui, opener.path), function()
				LobbyPanels.Open(PANEL_NAME)
			end)
		end)
	end
end

function LevelRewardsController:Init() end

function LevelRewardsController:Start()
	if not bind() then
		return
	end
	LobbyPanels.Register(PANEL_NAME, {
		root = function()
			return root
		end,
		open = function()
			self:Open()
		end,
		close = function()
			self:Close()
		end,
		tabs = function(step: number)
			page(step)
		end,
	})
	bindOpeners()
	bindHud()
	ClientReady.BindPlayerData(function(data: Folder)
		local found = data:WaitForChild("Xp", 10)
		if not found or not found:IsA("NumberValue") then
			return
		end
		xpValue = found
		paintHud()
		janitor:Add(found.Changed:Connect(function()
			paintHud(true)
			if self:IsOpen() then
				LevelTrack.Paint(found.Value, false)
			end
		end), "Disconnect")
	end)
end

return LevelRewardsController
