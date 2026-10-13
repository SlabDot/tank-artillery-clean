--!strict
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local LevelConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/LevelConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local LevelUnlocks = require("@game/ReplicatedStorage/Shared/Util/Data/LevelUnlocks")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local LevelTrack = require("./LevelTrack")
local LobbyPanels = require("../LobbyPanels")
local RewardFly = require("../../Core/Ui/RewardFly")
local Badge = require("../../Core/Ui/Badge")
local UiMotion = require("../../Core/Ui/UiMotion")
local XpPop = require("../../Core/Ui/XpPop")

local ClaimLevelReward = Packet("ClaimLevelReward")
local ClaimAllLevelRewards = Packet("ClaimAllLevelRewards")
local ClaimVipReward = Packet("ClaimVipReward")
local ClaimAllVipRewards = Packet("ClaimAllVipRewards")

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
local CLAIM_SPACING = 0.3
local CLAIM_SOUND_GAP = 0.25
local PLATE_HOVER = 1.04
local PLATE_PRESS = 0.95
local PLATE_SECONDS = 0.15
local LEVEL_UP_POP = 1.45
local LEVEL_UP_BAR_POP = 1.1
local TITLE_POP = 1.2
local CLAIM_ALL_POP = 1.3
local CLAIM_ALL_FADE = 0.2
-- The panel's fixed parts pop in one after another as it slides up, in this order.
local OPEN_STAGGER = { "free_header", "vip_header", "level_progress", "claim_all_button", "vip_button", "club_chip" }
-- Owning VIP or the loot-box policy changing repaints the VIP row.
local REPAINT_ATTRIBUTES = { "VipPerksActive", "PaidRandomAllowed", "ClubMember" }

type RoadNode = { root: GuiObject, icon: ImageLabel?, level: TextLabel? }

type HudProgress = {
	plate: Instance?,
	badge: GuiObject?,
	newBadge: GuiObject?,
	level: TextLabel?,
	shownLevel: number?,
	mask: UIGradient?,
	xpText: TextLabel?,
	bar: GuiObject?,
	road: { RoadNode },
	waitingIcon: GuiObject?,
}

local LevelRewardsController = {}

local janitor = Janitor.new()
local root: GuiObject? = nil
local xpValue: NumberValue? = nil
local hud: HudProgress = { road = {} }
local claimAll: GuiButton? = nil
-- Badges on the buttons elsewhere that open this panel (the Profile's REWARDS), counting the same rewards.
local openerBadges: { GuiObject } = {}
local hint: GuiObject? = nil
local title: GuiObject? = nil
local openParts: { GuiObject } = {}
local claimAllShown = false
local claimAllSwell: { Tween } = {}
local nextClaimAt = 0
local shownPending = 0
local claimSoundAt = 0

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
	if title then
		UiMotion.Pop(title, TITLE_POP)
	end
	UiMotion.Stagger(openParts)
end

function LevelRewardsController:Close()
	LevelTrack.Stop()
	if root then
		root.Visible = false
	end
end

local function currentLevel(): number
	return (PlayerLevel.FromXp(xp()))
end

local function pendingCount(): number
	local current = currentLevel()
	return #LevelTrack.Pending(current) + #LevelTrack.VipPending(current)
end

function LevelRewardsController:ClaimButton(level: number): GuiObject?
	return LevelTrack.ClaimButton(level)
end

-- Something reached is still waiting to be claimed, on either row.
function LevelRewardsController:HasClaimable(): boolean
	return pendingCount() > 0
end

function LevelRewardsController:PendingCount(): number
	return pendingCount()
end

-- Every reward waiting, as "free:<level>" / "vip:<level>", so a caller can tell the new ones from those already shown.
function LevelRewardsController:PendingKeys(): { string }
	local current = currentLevel()
	local keys: { string } = {}
	for _, level in LevelTrack.Pending(current) do
		table.insert(keys, `free:{level}`)
	end
	for _, level in LevelTrack.VipPending(current) do
		table.insert(keys, `vip:{level}`)
	end
	return keys
end

-- The player's level, or nil until their XP has arrived.
function LevelRewardsController:Level(): number?
	return if xpValue then currentLevel() else nil
end

-- CLAIM ALL wiggles with the waiting cards and its label swells, like the Supply Drop's CLAIM!; the button's own scale
-- is left to its hover and press feedback.
local function exciteClaimAll(button: GuiButton, on: boolean)
	UiMotion.Wiggle(button, on)
	for _, swell in claimAllSwell do
		swell:Cancel()
	end
	table.clear(claimAllSwell)
	for _, name in { "button_text", "button_text_shadow" } do
		local label = button:FindFirstChild(name)
		if not label or not label:IsA("GuiObject") then
			continue
		end
		if on then
			table.insert(claimAllSwell, UiMotion.Breathe(label))
		else
			local scale = label:FindFirstChildOfClass("UIScale")
			if scale then
				scale.Scale = 1
			end
		end
	end
end

local function showClaimAll(waiting: boolean)
	if waiting == claimAllShown then
		return
	end
	claimAllShown = waiting
	local button = claimAll
	if button then
		exciteClaimAll(button, waiting)
		UiMotion.Reveal(button, waiting, CLAIM_ALL_FADE)
	end
	if hint then
		UiMotion.Reveal(hint, not waiting, CLAIM_ALL_FADE)
	end
end

-- The HUD plate's badge counts what is waiting and its next-reward icon gets excited; the panel's CLAIM ALL follows
-- it, taking the hint line's spot.
local function paintClaims()
	local count = pendingCount()
	local waiting = count > 0
	Badge.Set(hud.newBadge, count)
	for _, badge in openerBadges do
		Badge.Set(badge, count)
	end
	if hud.waitingIcon then
		UiMotion.Excite(hud.waitingIcon, waiting)
	end
	showClaimAll(waiting)
end

-- The server drops claims closer together than its guard's gap, so quick taps on several cards are spaced out.
local function sendClaim(send: () -> ())
	local at = math.max(os.clock(), nextClaimAt)
	nextClaimAt = at + CLAIM_SPACING
	if at <= os.clock() then
		send()
	else
		task.delay(at - os.clock(), send)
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
	local hintText = background:FindFirstChild("hint_text")
	hint = if hintText and hintText:IsA("GuiObject") then hintText else nil
	if hint then
		hint.Visible = true
	end
	local titleText = background:FindFirstChild("title")
	title = if titleText and titleText:IsA("GuiObject") then titleText else nil
	for _, name in OPEN_STAGGER do
		local part = background:FindFirstChild(name)
		if part and part:IsA("GuiObject") then
			table.insert(openParts, part)
		end
	end
	local all = background:FindFirstChild("claim_all_button")
	if all and all:IsA("GuiButton") then
		claimAll = all
		all.Visible = false
		connectButton(all, function()
			if not claimAllShown then
				return
			end
			Sfx.Play("UI_Pop")
			RewardFly.Claimed(all)
			UiMotion.Pop(all, CLAIM_ALL_POP)
			local current = currentLevel()
			if #LevelTrack.Pending(current) > 0 then
				sendClaim(function()
					ClaimAllLevelRewards:Fire({})
				end)
			end
			if #LevelTrack.VipPending(current) > 0 then
				sendClaim(function()
					ClaimAllVipRewards:Fire({})
				end)
			end
		end)
	end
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
	local own = ImagesConfig.Reward(key)
	if own ~= "" then
		return own
	end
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

local function celebrateLevelUp()
	local star = hud.badge
	if star then
		UiMotion.Pop(star, LEVEL_UP_POP)
		UiMotion.Shake(star)
	end
	local bar = hud.bar and hud.bar.Parent
	if bar and bar:IsA("GuiObject") then
		UiMotion.Pop(bar, LEVEL_UP_BAR_POP)
	end
	local upcoming = hud.road[1]
	if upcoming then
		UiMotion.Pop(upcoming.root)
	end
end

-- A level-up runs the bar to the end, pops and shakes the star, then fills the new level from empty.
local function fillTo(mask: UIGradient, fraction: number, levelledUp: boolean)
	if not levelledUp then
		UiMotion.Fill(mask, fillOffset(fraction), FILL_SECONDS)
		return
	end
	UiMotion.Fill(mask, fillOffset(1), FILL_SECONDS)
	task.delay(FILL_SECONDS, function()
		celebrateLevelUp()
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
			IconArt.Apply(node.icon, rewardArt(reward))
		end
		if node.level then
			node.level.Visible = node.root.Visible
			node.level.Text = `LV {reward}`
		end
	end
end

-- The plate's button is an invisible cover, so its own hover and press feedback showed nothing: the whole plate grows
-- under the pointer and squashes on a press, and the level star and the next reward pop as it is reached.
local function plateFeedback(plate: GuiObject, button: GuiButton, pops: { GuiObject })
	local scale = Instance.new("UIScale")
	scale.Name = "PlateFeedback"
	scale.Parent = plate
	local hovered, pressed = false, false
	local function settle()
		local target = if pressed then PLATE_PRESS elseif hovered then PLATE_HOVER else 1
		local style = if pressed then Enum.EasingStyle.Quad else Enum.EasingStyle.Back
		TweenService:Create(scale, TweenInfo.new(PLATE_SECONDS, style, Enum.EasingDirection.Out), { Scale = target }):Play()
	end
	local function enter()
		hovered = true
		for _, target in pops do
			UiMotion.Pop(target)
		end
		settle()
	end
	local function leave()
		hovered, pressed = false, false
		settle()
	end
	janitor:Add(button.MouseEnter:Connect(enter), "Disconnect")
	janitor:Add(button.SelectionGained:Connect(enter), "Disconnect")
	janitor:Add(button.MouseLeave:Connect(leave), "Disconnect")
	janitor:Add(button.SelectionLost:Connect(leave), "Disconnect")
	janitor:Add(button.MouseButton1Down:Connect(function()
		pressed = true
		settle()
	end), "Disconnect")
	janitor:Add(button.MouseButton1Up:Connect(function()
		pressed = false
		settle()
	end), "Disconnect")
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
		local newBadge = plate:FindFirstChild("badge")
		if newBadge and newBadge:IsA("GuiObject") then
			newBadge.Visible = false
		end
		hud = {
			plate = plate,
			badge = if badge and badge:IsA("GuiObject") then badge else nil,
			newBadge = if newBadge and newBadge:IsA("GuiObject") then newBadge else nil,
			level = textIn(plate, "Number_label"),
			mask = moving and moving:FindFirstChildOfClass("UIGradient"),
			xpText = textIn(plate, "xp_text"),
			bar = if moving and moving:IsA("GuiObject") then moving else nil,
			road = road,
		}
		local name = textIn(plate, "player_name")
		if name then
			name.Text = string.upper(Players.LocalPlayer.DisplayName)
		end
		local cover = plate:FindFirstChildWhichIsA("GuiButton")
		connectButton(cover, function()
			LobbyPanels.Open(PANEL_NAME)
		end)
		local next = road[1]
		if cover and plate:IsA("GuiObject") then
			local pops: { GuiObject } = {}
			if hud.badge then
				table.insert(pops, hud.badge)
			end
			if next then
				table.insert(pops, next.root)
			end
			plateFeedback(plate, cover, pops)
		end
		hud.waitingIcon = next and next.icon
		paintHud()
		paintClaims()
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
			local button = gui and find(gui, opener.path)
			connectButton(button, function()
				LobbyPanels.Open(PANEL_NAME)
			end)
			local badge = button and button:FindFirstChild("badge")
			if badge and badge:IsA("GuiObject") then
				badge.Visible = false
				table.insert(openerBadges, badge)
				paintClaims()
			end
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
		local function changed()
			local pending = pendingCount()
			-- CLAIM ALL lands as one mark per level in the same moment: one sound for the lot.
			if self:IsOpen() and pending < shownPending and os.clock() - claimSoundAt > CLAIM_SOUND_GAP then
				claimSoundAt = os.clock()
				Sfx.Play("Claim")
			end
			shownPending = pending
			paintClaims()
			if self:IsOpen() then
				LevelTrack.Refresh(xp())
			end
		end
		local function watch(folder: Instance)
			janitor:Add(folder.ChildAdded:Connect(function(mark)
				if mark:IsA("BoolValue") then
					janitor:Add(mark.Changed:Connect(changed), "Disconnect")
				end
				changed()
			end), "Disconnect")
			for _, mark in folder:GetChildren() do
				if mark:IsA("BoolValue") then
					janitor:Add(mark.Changed:Connect(changed), "Disconnect")
				end
			end
		end
		task.spawn(function()
			local folder = data:WaitForChild("ClaimedVipRewards", 10)
			if not folder then
				return
			end
			LevelTrack.SetVipClaims(folder, function(level: number)
				Sfx.Play("UI_Pop")
				sendClaim(function()
					ClaimVipReward:Fire({ level = level })
				end)
			end, function()
				local vip = Loader.VipPanelController
				if vip then
					vip:Show()
				end
			end)
			watch(folder)
			for _, name in REPAINT_ATTRIBUTES do
				janitor:Add(Players.LocalPlayer:GetAttributeChangedSignal(name):Connect(changed), "Disconnect")
			end
			changed()
		end)
		task.spawn(function()
			local folder = data:WaitForChild("ClaimedLevelRewards", 10)
			if not folder then
				return
			end
			LevelTrack.SetClaims(folder, function(level: number)
				Sfx.Play("UI_Pop")
				sendClaim(function()
					ClaimLevelReward:Fire({ level = level })
				end)
			end)
			watch(folder)
			changed()
		end)
		local found = data:WaitForChild("Xp", 10)
		if not found or not found:IsA("NumberValue") then
			return
		end
		xpValue = found
		paintHud()
		local lastXp = found.Value
		janitor:Add(found.Changed:Connect(function()
			local gained = found.Value - lastXp
			lastXp = found.Value
			if gained > 0 and hud.bar then
				XpPop.Play(hud.bar, gained)
			end
			local before = hud.shownLevel
			paintHud(true)
			shownPending = pendingCount()
			paintClaims()
			local prompt = Loader.LevelRoadPromptController
			if before and currentLevel() > before and prompt then
				prompt:Prompt()
			end
			if self:IsOpen() then
				LevelTrack.Paint(found.Value, false)
			end
		end), "Disconnect")
	end)
end

return LevelRewardsController
