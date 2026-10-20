--!strict
-- Walks a new player through the lobby after their first match, one step of FirstMatchConfig.LobbyFlow at a time:
-- claim the level-up crate on the level road, equip its skin, claim the victory crate from the Supply Drop and upgrade
-- its weapon, claim the first Beginner quests and buy a crate with their Medals, then PLAY. The server names the current
-- step in the LobbyGuide attribute and moves it on when a step is reported done (TutorialStep), so it picks up where
-- they left off on any server. The server pauses it on a step whose button the player has not unlocked yet
-- (LobbyPaceConfig.GuideSteps), so it spreads over their first few lobby visits. Each step spotlights its button (the
-- lobby greys out around it), counts as STEP n of the flow and ends on NICE!. While it runs, items wait to auto-open
-- and toasts wait for its hint to go.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local FirstMatchConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FirstMatchConfig")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local GuideHand = require("../../Core/Guide/GuideHand")
local GuideSkip = require("../../Core/Guide/GuideSkip")
local InputMode = require("../../Core/System/InputMode")
local GuidePointer = require("../../Core/Guide/GuidePointer")
local UiFocus = require("../../Core/Ui/UiFocus")
local UiMotion = require("../../Core/Ui/UiMotion")
local LobbyPanels = require("../LobbyPanels")
local ArenaContext = require("../../Arena/View/ArenaContext")

local TutorialStep = Packet("TutorialStep")
local CrateResult = Packet("CrateResult")
local UpgradeResult = Packet("UpgradeResult")

local GUI_NAME = "LobbyGuide"
local ROOT_NAME = "Hint"
local HUD_GUI = "LobbyHud"
local HUD_ROOT = "HUD_3"
local GUIDE_ATTRIBUTE = "LobbyGuide"
-- Reported to end the whole tutorial (FirstMatchService).
local SKIP_STEP = "Skip"
-- The guide, paused until more matches unlock its next step, points at PLAY under this name (FirstMatchService).
local PLAY_NUDGE = "PlayNow"
local PAID_RANDOM_ATTRIBUTE = "PaidRandomAllowed"
local POLL_SECONDS = 0.2
local GARAGE_PANEL = "Weapons"
local LEVELS_PANEL = "LevelRewards"
local QUESTS_PANEL = "Quests"
local QUESTS_BUTTON = "tasks_button"
local BEGINNER_BOARD = "Beginner"
-- How long a claimed quest's coins get to fly before the guide closes the panel.
local COINS_WAIT = 0.8
local SHOP_PANEL = "Shop"
local PARTY_PANEL = "Party"
local PARTY_GUI = "LobbyParty"
local CLOSE_BUTTON = "close"
local GARAGE_GUI = "LobbyWeapons"
local SHOP_GUI = "LobbyShop"
local SHOP_CLOSE = "Close_button"
-- The level whose road reward is the guide's level-up crate (RewardsConfig.LevelRewards[2]), and the mirrored
-- folder of claimed level rewards.
local GUIDE_LEVEL = 2
local CLAIMED_LEVELS = "ClaimedLevelRewards"
-- Hints over an open panel that is the point, so it is never greyed out.
local UNDIMMED: { [string]: boolean } = { InviteParty = true }
-- Hints over a panel that sit at the top of the screen, over its header, rather than beside what they ring, so they
-- never cover the panel's content.
local TOP_HINTS: { [string]: boolean } = { InviteParty = true, Close = true }
-- Steps that never offer SKIP: claiming what the player has earned is no chore to skip.
local NO_SKIP: { [string]: boolean } = { Complete = true }
local PARTY_INVITE = "invite_friends_button"
-- The HUD party card, and the clear button over it that opens the party panel.
local PARTY_CARD = "party_background"
local PARTY_OPEN = "open_button"
-- A step that keeps failing to start (its button missing from the HUD) is reported done after this many tries, so the
-- guide never sits on it hiding the lobby's offers for good.
local MAX_TRIES = 15
-- Steps up to PLAY are counted; the invite comes a match later.
local COUNTED_STEPS = table.find(FirstMatchConfig.LobbyFlow, "Play") or #FirstMatchConfig.LobbyFlow
local TANKS_BUTTON = "customize_button"
local WEAPONS_BUTTON = "weapons_button"
local CRATES_BUTTON = "crates_button"
local LEVEL_PLATE = "level_plate"
local PLAY_BUTTON = "play_button"
local STARTER_PANEL = "StarterPack"
local STARTER_GUI = "LobbyStarterPack"
local STARTER_ATTRIBUTE = "StarterOfferEndsAt"
local MODES_PANEL = "GameModes"
local MODES_GUI = "QueueGameModes"
local DAILY_TAB = "tab_daily"
-- The Play menu's home page and its parts the guide points at.
local MODES_HOME = "home_page"
local HOME_PLAY = "play_background"
local HOME_DAILY = "link_daily"
local DAILY_PAGE = "daily_page"
-- How long the shop gets to paint its crate cards before the guide points at one.
local CARDS_WAIT = 3
-- Over a panel the hint leaves the top of the screen (where panel headers are) and sits by what it rings, or near
-- the bottom when it rings nothing. The gap, in hint heights, leaves room for the STEP line above it.
local CALLOUT_GAP = 0.45
local CALLOUT_BOTTOM = 0.97
-- How long a step waits for the server to move the guide on (a rematch that never started) before trying again.
local STEP_TIMEOUT = 12
-- How long a crate's reveal gets to take the screen after the crate is asked for.
local REVEAL_WAIT = 4
-- How long CLAIM on the Supply Drop waits for a press before the guide claims it for them.
local CLAIM_WAIT = 20
local SUPPLY_OPENED = "SupplyOpened"
local SUPPLY_EARNED = "SupplyEarned"
local SUPPLY_PRIZES = "SupplyPrizes"

type Parts = {
	root: GuiObject,
	title: TextLabel,
	keys: TextLabel,
	step: TextLabel?,
	home: UDim2,
	homeAnchor: Vector2,
}

local LobbyGuideController = {}

local log = Log.new("LobbyGuideController")

local player = Players.LocalPlayer
local parts: Parts? = nil
local pointer: GuidePointer.Pointer? = nil
local hand: GuideHand.Hand? = nil
local skip: GuideSkip.Skip? = nil
local guide = Janitor.new()
-- What one step listens to, dropped when the step ends or the guide is cut off mid-step.
local stepJanitor = Janitor.new()
local running = false
-- SKIP shows only on the first step the guide shows each time it starts (a new player, or one back mid-guide).
local skipStep: string? = nil
-- The hint on screen, so it can be drawn again for a different input device.
local shownArgs: { name: string?, target: GuidePointer.Target?, number: number? } = {}

local function current(): string?
	local step = player:GetAttribute(GUIDE_ATTRIBUTE)
	return if type(step) == "string" then step else nil
end

-- InMatch clears as the result screen opens, so the arena itself and the doors back to the lobby are checked too.
local function wanted(): boolean
	local doors = Loader.TransitionController
	return current() ~= nil
		and player:GetAttribute("InMatch") ~= true
		and not ArenaContext.inArena
		and (doors == nil or doors:IsOpen())
end

-- The lobby is free for a hint: no panel, no reveal or other focus, not in a match.
local function clear(): boolean
	return wanted() and LobbyPanels.Current() == nil and not UiFocus.IsFocused()
end

-- At its authored spot over the lobby, beside what it rings over a panel.
local function placeHint(view: Parts)
	local root = view.root
	-- Next to whatever is ringed, so on a small screen it never lands on the top bar or the medal counter.
	local guide = pointer
	local hole = guide and guide.hole
	local screen = guide and guide.screen.AbsoluteSize
	if not guide or not hole or not screen then
		if LobbyPanels.Current() == nil then
			root.AnchorPoint, root.Position = view.homeAnchor, view.home
		else
			root.AnchorPoint = Vector2.new(0.5, 1)
			root.Position = UDim2.fromScale(0.5, CALLOUT_BOTTOM)
		end
		return
	end
	local size = root.AbsoluteSize
	local gap = size.Y * CALLOUT_GAP
	if shownArgs.name and TOP_HINTS[shownArgs.name] then
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.Position = UDim2.fromOffset(screen.X / 2, GuiService.TopbarInset.Max.Y + gap * 0.25)
		return
	end
	local hud = player:WaitForChild("PlayerGui"):FindFirstChild(HUD_GUI)
	local safe = hud and hud:FindFirstChild(HUD_ROOT)
	local x = GuidePointer.ClampX(
		(hole.Min.X + hole.Max.X) / 2,
		size.X,
		guide.screen,
		if safe and safe:IsA("GuiObject") then safe else nil
	)
	-- Above it only when that stays clear of Roblox's top-bar buttons.
	local top = GuiService.TopbarInset.Max.Y + gap
	if hole.Min.Y - gap - size.Y >= top then
		root.AnchorPoint = Vector2.new(0.5, 1)
		root.Position = UDim2.fromOffset(x, hole.Min.Y - gap)
	else
		root.AnchorPoint = Vector2.new(0.5, 0)
		root.Position = UDim2.fromOffset(x, hole.Max.Y + gap)
	end
end

-- SKIP is offered on the guide's first step, and on any counted step whose hint sits alone at its centre spot.
local function skipWanted(): boolean
	local counted = shownArgs.number ~= nil and shownArgs.number <= COUNTED_STEPS
	local centred = not (pointer and pointer.hole) and LobbyPanels.Current() == nil
	local step = current()
	return not (step and NO_SKIP[step]) and (step == skipStep or (counted and centred))
end

-- Each frame the hint is up. SKIP rides on the hint's far side from what it rings (a hint anchored by its bottom sits
-- above its target), so it never covers the button the step asks for.
local function place()
	local view = parts
	if not view or not view.root.Visible then
		return
	end
	placeHint(view)
	if skip then
		GuideSkip.Show(skip, skipWanted())
		GuideSkip.Follow(skip, view.root, view.root.AnchorPoint.Y == 1, GuiService.TopbarInset.Max.Y)
	end
end

-- Writes a hint label and its `<name>_shadow` copy (the headline drop shadow, docs/UI_STYLE.md) together.
local function setText(label: TextLabel, text: string, visible: boolean)
	label.Text = text
	label.Visible = visible
	local shadow = label.Parent and label.Parent:FindFirstChild(`{label.Name}_shadow`)
	if shadow and shadow:IsA("TextLabel") then
		shadow.Text = text
		shadow.Visible = visible
	end
end

-- Shows hint `name` (step `number` of the guide, if counted) spotlighting `target`, or hides everything with nil.
local function show(name: string?, target: GuidePointer.Target?, number: number?)
	local view = parts
	if not view then
		return
	end
	local hint = if name then FirstMatchConfig.LobbyHints[name] else nil
	shownArgs = { name = name, target = target, number = number }
	if pointer then
		GuidePointer.Show(pointer, if hint then target else nil, not (name and UNDIMMED[name]))
	end
	-- Every lobby step is a tap on what it rings; on a gamepad what it rings is selected instead, ready for A.
	local gamepad = InputMode.IsGamepad()
	if hand then
		if hint and target and not gamepad then
			GuideHand.Tap(hand, target)
		else
			GuideHand.Stop(hand)
		end
	end
	if hint and gamepad and target and typeof(target) == "Instance" then
		Loader.GamepadController:Offer(target :: GuiObject)
	end
	if hint and skipStep == nil then
		skipStep = current()
	end
	if skip and not hint then
		GuideSkip.Show(skip, false)
	end
	if not hint then
		view.root.Visible = false
		return
	end
	local changed = view.title.Text ~= hint.title or not view.root.Visible
	setText(view.title, hint.title, true)
	local mode = InputMode.Get()
	local keys = (if mode == "Gamepad" then hint.pad elseif mode == "Touch" then hint.touch else nil) or hint.keys or ""
	setText(view.keys, keys, keys ~= "")
	if view.step then
		local counted = number ~= nil and number <= COUNTED_STEPS
		setText(view.step, if counted then `STEP {number}/{COUNTED_STEPS}` else "", counted)
	end
	view.root.Visible = true
	place()
	if changed then
		local big = name == "Nice" or name == "Complete"
		UiMotion.Pop(view.root, if big then 1.4 else 1.2)
		if big then
			Sfx.Play("Success", 0.6)
		else
			Sfx.Play("UI_Pop", 0.7, 1.1)
		end
	end
end

local function waitUntil(check: () -> boolean, timeout: number?): boolean
	local giveUp = os.clock() + (timeout or math.huge)
	while running and not check() and os.clock() < giveUp do
		task.wait(POLL_SECONDS)
	end
	return running and check()
end

local function nice()
	show("Nice")
	task.wait(FirstMatchConfig.NiceSeconds)
	show(nil)
end

local function report(step: string)
	TutorialStep:Fire({ step = step })
end

local function findIn(guiName: string, name: string): GuiObject?
	local gui = player:WaitForChild("PlayerGui"):FindFirstChild(guiName)
	local button = gui and gui:FindFirstChild(name, true)
	return if button and button:IsA("GuiObject") then button else nil
end

local function findButton(name: string): GuiObject?
	local hud = player:WaitForChild("PlayerGui"):FindFirstChild(HUD_GUI)
	local root = hud and hud:FindFirstChild(HUD_ROOT)
	local button = root and root:FindFirstChild(name, true)
	return if button and button:IsA("GuiObject") then button else nil
end

local function panelOpened(): boolean
	return LobbyPanels.Current() ~= nil or not wanted()
end

-- Spotlights a HUD button with hint `name` until some panel opens; true when it is `panel`. A button still being
-- bound as the lobby comes back is waited for, so it never uses up the step's tries.
local function pressButton(name: string, button: string, panel: string, number: number): boolean
	local target: GuiObject? = nil
	waitUntil(function()
		target = findButton(button)
		return target ~= nil
	end, REVEAL_WAIT)
	if not target then
		return false
	end
	show(name, target, number)
	waitUntil(panelOpened)
	show(nil)
	return running and LobbyPanels.Current() == panel
end

local TAP_INPUTS: { [Enum.UserInputType]: boolean } = {
	[Enum.UserInputType.MouseButton1] = true,
	[Enum.UserInputType.Touch] = true,
}

-- Holds a hint up for `seconds`, or until the player taps (or presses A) to move on at once, or `still` turns false.
local function holdOrTap(seconds: number, still: (() -> boolean)?)
	local tapped = false
	local connection = UserInputService.InputBegan:Connect(function(input: InputObject)
		if TAP_INPUTS[input.UserInputType] or input.KeyCode == Enum.KeyCode.ButtonA then
			tapped = true
		end
	end)
	local giveUp = os.clock() + seconds
	while running and not tapped and os.clock() < giveUp and (still == nil or still()) do
		task.wait(POLL_SECONDS)
	end
	connection:Disconnect()
end

-- Waits out a crate reveal that is about to take the screen, until it is claimed.
local function awaitReveal()
	if waitUntil(UiFocus.IsFocused, REVEAL_WAIT) then
		waitUntil(function()
			return not UiFocus.IsFocused()
		end)
	end
end

-- The victory crate is still waiting in the Supply Drop, next to open.
local function victoryWaiting(): boolean
	local prizes = player:GetAttribute(SUPPLY_PRIZES)
	local opened = tonumber(player:GetAttribute(SUPPLY_OPENED)) or 0
	local earned = tonumber(player:GetAttribute(SUPPLY_EARNED)) or 0
	local next = if type(prizes) == "string" then string.split(prizes, ",")[opened + 1] else nil
	return next == FirstMatchConfig.VictoryCrate and earned > opened
end

-- Rings the Supply Drop's CLAIM until its waiting prize opens into the usual reveal. Left alone a while, the guide
-- claims it for them, unless a panel has the screen.
local function claimFromDrop(number: number)
	local before = player:GetAttribute(SUPPLY_OPENED)
	local drop = Loader.SupplyDropController
	local button: GuiObject? = nil
	waitUntil(function()
		button = if drop then drop:ClaimButton() else nil
		return button ~= nil
	end, REVEAL_WAIT)
	local function opened(): boolean
		return player:GetAttribute(SUPPLY_OPENED) ~= before
	end
	if button then
		report("DropClaim")
		show("Claim", button, number)
		waitUntil(function()
			return opened() or not wanted()
		end, CLAIM_WAIT)
		show(nil)
		if drop and not opened() and clear() then
			drop:Claim()
		end
	elseif drop and victoryWaiting() and clear() then
		-- Its CLAIM never showed (the HUD card still hidden, say): the crate is claimed for them rather than left.
		drop:Claim()
	end
	awaitReveal()
end

-- The win pays into the Supply Drop: its hint, then the server fills the drop's next prize with the victory crate
-- and the guide has them claim it there.
local function claimDrop(step: string, number: number, seconds: number): boolean
	show(step, nil, number)
	-- A panel opened over it (the level road, say) takes the screen; the hint steps aside rather than sit on top.
	holdOrTap(seconds, clear)
	show(nil)
	report(step)
	claimFromDrop(number)
	return true
end

local function levelClaimed(level: number): boolean
	local data = player:FindFirstChild("PlayerData")
	local claimed = data and data:FindFirstChild(CLAIMED_LEVELS)
	return claimed ~= nil and claimed:FindFirstChild(tostring(level)) ~= nil
end

-- The level-up reward: the level plate opens the road, CLAIM on its level takes the crate, the road closes and the
-- server opens the crate into the usual reveal. Closing the road unclaimed still counts (the server claims it).
local function claimLevelCrate(number: number): boolean
	if not levelClaimed(GUIDE_LEVEL) then
		if not pressButton("Crate", LEVEL_PLATE, LEVELS_PANEL, number) then
			return false
		end
		report("CrateOpen")
		local rewards = Loader.LevelRewardsController
		local button: GuiObject? = nil
		waitUntil(function()
			button = if rewards then rewards:ClaimButton(GUIDE_LEVEL) else nil
			return button ~= nil or levelClaimed(GUIDE_LEVEL) or LobbyPanels.Current() ~= LEVELS_PANEL
		end, CARDS_WAIT)
		show("Claim", button, number)
		waitUntil(function()
			return levelClaimed(GUIDE_LEVEL) or LobbyPanels.Current() ~= LEVELS_PANEL
		end)
		show(nil)
		if LobbyPanels.Current() == LEVELS_PANEL then
			LobbyPanels.Close()
		end
	end
	report("Crate")
	awaitReveal()
	return true
end

-- Lets the player look around an open panel: true once they have gone idle there, stayed too long in all, or `done`
-- turned true, with the panel still open.
local function lingered(open: () -> boolean, done: (() -> boolean)?): boolean
	local lastInput = os.clock()
	local giveUp = lastInput + FirstMatchConfig.CloseNudgeMaxSeconds
	local connection = UserInputService.InputBegan:Connect(function()
		lastInput = os.clock()
	end)
	waitUntil(function()
		local now = os.clock()
		return not open()
			or (done ~= nil and done())
			or now - lastInput >= FirstMatchConfig.CloseNudgeSeconds
			or now >= giveUp
	end)
	connection:Disconnect()
	return running and open()
end

-- ALL DONE HERE! rings the panel's close button until it closes, so the next step (which starts from the lobby) is
-- never held up by a panel nobody closes.
local function ringClose(open: () -> boolean, guiName: string, closeName: string, number: number?)
	show("Close", findIn(guiName, closeName), number)
	waitUntil(function()
		return not open()
	end)
	show(nil)
end

-- A step done with its panel still open: once the player has looked around it a while, they are shown how to close it.
local function closeWhenDone(panel: string, guiName: string, closeName: string, number: number)
	local function open(): boolean
		return LobbyPanels.Current() == panel and wanted()
	end
	if open() and lingered(open) then
		ringClose(open, guiName, closeName, number)
	end
end

-- The garage on the crate's skin, with EQUIP spotlighted until it is on their tank, then its close button: the step
-- counts once the garage closes, since the next one starts from the lobby.
local function equipSkin(number: number): boolean
	if not pressButton("Tanks", TANKS_BUTTON, GARAGE_PANEL, number) then
		return false
	end
	report("TanksOpen")
	local garage = Loader.WeaponsPanelController
	garage:Show("Tanks", FirstMatchConfig.CrateSkin)
	local function equipped(): boolean
		return player:GetAttribute("SkinId") == FirstMatchConfig.CrateSkin
	end
	local equip: GuiObject? = nil
	waitUntil(function()
		equip = garage:ActionButton()
		return equip ~= nil or LobbyPanels.Current() ~= GARAGE_PANEL
	end, CARDS_WAIT)
	show("Equip", equip, number)
	waitUntil(function()
		return equipped() or LobbyPanels.Current() ~= GARAGE_PANEL
	end)
	show(nil)
	if equipped() then
		report("TanksEquipped")
		nice()
	end
	closeWhenDone(GARAGE_PANEL, GARAGE_GUI, CLOSE_BUTTON, number)
	report("Tanks")
	return true
end

-- The new weapon in the weapons panel, with UPGRADE spotlighted (the server filled its XP), then its close button; it
-- counts once the panel closes, upgraded or not, so a missing upgrade never strands the guide.
local function upgradeWeapon(number: number): boolean
	-- The weapon comes out of the victory crate: one left unclaimed in the drop is claimed first.
	if victoryWaiting() then
		claimFromDrop(number)
		if not waitUntil(clear, STEP_TIMEOUT) then
			return false
		end
	end
	if not pressButton("Weapons", WEAPONS_BUTTON, GARAGE_PANEL, number) then
		return false
	end
	report("WeaponsOpen")
	local garage = Loader.WeaponsPanelController
	garage:Show("Weapons", FirstMatchConfig.CrateWeapon)
	local upgraded = false
	stepJanitor:Add(UpgradeResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.ok == true and data.weaponId == FirstMatchConfig.CrateWeapon then
			upgraded = true
		end
	end), "Disconnect")
	local upgrade: GuiObject? = nil
	waitUntil(function()
		upgrade = garage:UpgradeButton()
		return upgrade ~= nil or LobbyPanels.Current() ~= GARAGE_PANEL
	end, CARDS_WAIT)
	show("Upgrade", upgrade, number)
	waitUntil(function()
		return upgraded or LobbyPanels.Current() ~= GARAGE_PANEL
	end)
	stepJanitor:Cleanup()
	show(nil)
	if upgraded then
		report("WeaponsUpgraded")
		nice()
	end
	closeWhenDone(GARAGE_PANEL, GARAGE_GUI, CLOSE_BUTTON, number)
	report("Weapons")
	return true
end

-- CRATES, then the Skin Crate's Medal button until they buy one (or close the shop), and its reveal.
local function buyCrate(number: number): boolean
	-- Where paid random items are barred the shop hides its crates; the server skips this step, but an admin can
	-- flip the policy while it is up.
	if player:GetAttribute(PAID_RANDOM_ATTRIBUTE) == false then
		report("BuyCrate")
		return true
	end
	if not pressButton("Shop", CRATES_BUTTON, SHOP_PANEL, number) then
		return false
	end
	report("ShopOpen")
	local shop = Loader.LobbyShopController
	local bought = false
	stepJanitor:Add(CrateResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.ok == true and data.crateId == FirstMatchConfig.BuyCrate then
			bought = true
		end
	end), "Disconnect")
	local button: GuiObject? = nil
	waitUntil(function()
		button = shop:PackButton(FirstMatchConfig.BuyCrate)
		return button ~= nil or LobbyPanels.Current() ~= SHOP_PANEL
	end, CARDS_WAIT)
	show("Buy", button, number)
	waitUntil(function()
		return bought or LobbyPanels.Current() ~= SHOP_PANEL
	end)
	stepJanitor:Cleanup()
	show(nil)
	report("BuyCrate")
	if bought then
		awaitReveal()
		nice()
	end
	closeWhenDone(SHOP_PANEL, SHOP_GUI, SHOP_CLOSE, number)
	if LobbyPanels.Current() ~= SHOP_PANEL then
		report("ShopClosed")
	end
	return true
end

-- The first match finished the first Beginner quests, and their rewards are the Medals the next step spends: QUESTS
-- is spotlit, then CLAIM on each finished one until none is left (or the panel closes), then TRAINING DONE!.
local function claimQuests(number: number): boolean
	local quests = Loader.QuestController
	if quests and quests:ClaimableOn(BEGINNER_BOARD) > 0 then
		if not pressButton("Quests", QUESTS_BUTTON, QUESTS_PANEL, number) then
			return false
		end
		report("QuestsOpen")
		quests:SelectBoard(BEGINNER_BOARD)
		local function open(): boolean
			return LobbyPanels.Current() == QUESTS_PANEL
		end
		while running and open() and quests:ClaimableOn(BEGINNER_BOARD) > 0 do
			quests:SelectBoard(BEGINNER_BOARD)
			local left = quests:ClaimableOn(BEGINNER_BOARD)
			local button: GuiObject? = nil
			waitUntil(function()
				button = quests:ClaimButton()
				return button ~= nil or not open()
			end, CARDS_WAIT)
			if not button then
				break
			end
			show("Claim", button, number)
			if not waitUntil(function()
				return quests:ClaimableOn(BEGINNER_BOARD) < left or not open()
			end, CLAIM_WAIT) then
				break
			end
		end
		show(nil)
		if open() then
			task.wait(COINS_WAIT)
			LobbyPanels.Close()
		end
	end
	waitUntil(clear, STEP_TIMEOUT)
	show("Complete", nil, number)
	holdOrTap(FirstMatchConfig.CompleteSeconds)
	show(nil)
	report("Complete")
	return true
end

-- After their first real match: the party card's INVITE, then the party panel explained until it closes.
local function invite(): boolean
	local card = findButton(PARTY_CARD)
	local open = card and card:FindFirstChild(PARTY_OPEN)
	local target = if open and open:IsA("GuiObject") and GuidePointer.Shown(open) then open else nil
	if not target then
		report("Invite")
		return true
	end
	show("Invite", target)
	waitUntil(panelOpened)
	show(nil)
	if LobbyPanels.Current() ~= PARTY_PANEL then
		return false
	end
	-- INVITE A FRIEND first; once they have invited someone, or looked around a while, how to close it.
	local function partyOpen(): boolean
		return LobbyPanels.Current() == PARTY_PANEL and wanted()
	end
	local inviteButton = findIn(PARTY_GUI, PARTY_INVITE)
	local invited = false
	if inviteButton and inviteButton:IsA("GuiButton") then
		stepJanitor:Add(inviteButton.Activated:Connect(function()
			invited = true
		end), "Disconnect")
	end
	show("InviteParty", inviteButton)
	if lingered(partyOpen, function()
		return invited
	end) then
		ringClose(partyOpen, PARTY_GUI, CLOSE_BUTTON)
	end
	stepJanitor:Cleanup()
	show(nil)
	report("Invite")
	return true
end

-- The Starter Pack opens as a popup (the server started its clock with this step); once they have looked at it a while
-- its close button is rung like any panel's. It counts once it closes, bought or not, and is skipped when it can't open.
local function starterPack(): boolean
	local packs = Loader.StarterPackPanelController
	local function onOffer(): boolean
		local endsAt = player:GetAttribute(STARTER_ATTRIBUTE)
		return type(endsAt) == "number" and endsAt > os.time()
	end
	if packs and waitUntil(onOffer, CARDS_WAIT) and packs:OfferOnce() then
		report("StarterShown")
		local function open(): boolean
			return LobbyPanels.Current() == STARTER_PANEL and wanted()
		end
		if lingered(open) then
			ringClose(open, STARTER_GUI, CLOSE_BUTTON)
		end
		waitUntil(function()
			return LobbyPanels.Current() ~= STARTER_PANEL
		end)
	end
	report("StarterPack")
	return true
end

-- The last step: PLAY, then the Play menu's DAILY tab, then what it holds, until the player taps or moves on.
local function daily(): boolean
	local target = findButton(PLAY_BUTTON)
	if not target then
		report("Daily")
		return true
	end
	show("Daily", target)
	waitUntil(panelOpened)
	show(nil)
	if LobbyPanels.Current() ~= MODES_PANEL then
		return false
	end
	local page = findIn(MODES_GUI, DAILY_PAGE)
	local function onDaily(): boolean
		return page ~= nil and page.Visible and LobbyPanels.Current() == MODES_PANEL
	end
	if not onDaily() then
		local home = findIn(MODES_GUI, MODES_HOME)
		show("DailyTab", findIn(MODES_GUI, if home and home.Visible then HOME_DAILY else DAILY_TAB))
		waitUntil(function()
			return onDaily() or LobbyPanels.Current() ~= MODES_PANEL
		end)
		show(nil)
	end
	if onDaily() then
		show("DailyDone")
		holdOrTap(FirstMatchConfig.CompleteSeconds * 2, onDaily)
		show(nil)
	end
	report("Daily")
	return true
end

-- READY? on PLAY: the guide's own last step (counted), or the nudge a paused guide gives instead of going quiet.
local function play(step: string, number: number?): boolean
	local target = findButton(PLAY_BUTTON)
	if not target then
		return false
	end
	show("Play", target, number)
	waitUntil(panelOpened)
	show(nil)
	if LobbyPanels.Current() == MODES_PANEL then
		report("PlayOpen")
		-- The menu opens on its home page with the right mode already picked: one more PLAY queues it.
		local home = findIn(MODES_GUI, MODES_HOME)
		local menuPlay = findIn(MODES_GUI, HOME_PLAY)
		if home and home.Visible and menuPlay then
			show("Play", menuPlay, number)
			waitUntil(function()
				return LobbyPanels.Current() ~= MODES_PANEL or not wanted()
			end)
			show(nil)
		end
	end
	report(step)
	return true
end

-- Runs one step; true once it has been reported to the server.
local function runStep(step: string, number: number): boolean
	if step == "Crate" then
		return claimLevelCrate(number)
	elseif step == "WeaponCrate" then
		return claimDrop(step, number, FirstMatchConfig.CrateHintSeconds)
	elseif step == "Complete" then
		return claimQuests(number)
	elseif step == "Tanks" then
		return equipSkin(number)
	elseif step == "Weapons" then
		return upgradeWeapon(number)
	elseif step == "BuyCrate" then
		return buyCrate(number)
	elseif step == "Play" then
		return play(step, number)
	elseif step == PLAY_NUDGE then
		return play(step, nil)
	elseif step == "StarterPack" then
		return starterPack()
	elseif step == "Invite" then
		return invite()
	elseif step == "Daily" then
		return daily()
	end
	return false
end

-- A step that errors is retried like one that never started, instead of ending the guide's thread for the session.
local function runStepSafely(step: string, number: number): boolean
	local ok, result = pcall(runStep, step, number)
	if ok then
		return result
	end
	log:Error("guide step %s threw: %s; it will be retried", step, tostring(result))
	stepJanitor:Cleanup()
	show(nil)
	return false
end

local function finish()
	running = false
	stepJanitor:Cleanup()
	guide:Cleanup()
	show(nil)
end

local function run()
	if running then
		return
	end
	running = true
	skipStep = nil
	guide:Add(task.spawn(function()
		ClientReady.WaitForLoadingDone(FirstMatchConfig.ClaimWaitSeconds)
		local settled = false
		local triedStep: string? = nil
		local tries = 0
		while running do
			local step = current()
			if not step then
				break
			end
			if not waitUntil(clear) then
				continue
			end
			-- The beat comes once the lobby is clear, so the first hint never lands while the HUD is still sliding in.
			if not settled then
				settled = true
				task.wait(FirstMatchConfig.LobbyGuideDelay)
				continue
			end
			if current() ~= step then
				continue
			end
			local number = table.find(FirstMatchConfig.LobbyFlow, step) or 1
			tries = if step == triedStep then tries + 1 else 1
			triedStep = step
			-- The PLAY nudge comes back every time the Play menu closes without a queue, so its repeats are expected.
			if tries > MAX_TRIES and step ~= PLAY_NUDGE then
				log:Warn("guide step %s did not start after %d tries; skipping it", step, MAX_TRIES)
				report(step)
				waitUntil(function()
					return current() ~= step or not wanted()
				end, STEP_TIMEOUT)
			elseif runStepSafely(step, number) and step ~= PLAY_NUDGE then
				waitUntil(function()
					return current() ~= step or not wanted()
				end, STEP_TIMEOUT)
			else
				task.wait(POLL_SECONDS)
			end
		end
		-- Ended from inside its own thread, so the thread is left to return rather than cancelled.
		running = false
		show(nil)
	end), true)
end

local function onGuideChanged()
	if current() then
		run()
	elseif running then
		finish()
	end
end

local function bind(): boolean
	local gui = ClientReady.WaitForGui(GUI_NAME)
	local root = gui:FindFirstChild(ROOT_NAME)
	local title = root and root:FindFirstChild("title_text")
	local keys = root and root:FindFirstChild("keys_text")
	if not root or not root:IsA("GuiObject") or not title or not title:IsA("TextLabel") or not keys or not keys:IsA("TextLabel") then
		log:WarnOnce(
			ROOT_NAME,
			"%s/%s with title_text and keys_text TextLabels is missing; the lobby guide has no hint",
			GUI_NAME,
			ROOT_NAME
		)
		return false
	end
	local stepLabel = root:FindFirstChild("step_text")
	root.Visible = false
	parts = {
		root = root,
		title = title,
		keys = keys,
		step = if stepLabel and stepLabel:IsA("TextLabel") then stepLabel else nil,
		home = root.Position,
		homeAnchor = root.AnchorPoint,
	}
	pointer = if gui:IsA("ScreenGui") then GuidePointer.Bind(gui) else nil
	hand = if gui:IsA("ScreenGui") then GuideHand.Bind(gui) else nil
	skip = if gui:IsA("ScreenGui")
		then GuideSkip.Bind(gui, function()
			TutorialStep:Fire({ step = SKIP_STEP })
			finish()
		end)
		else nil
	RunService.RenderStepped:Connect(place)
	return true
end

-- True while a guide hint is on screen.
function LobbyGuideController:IsShowing(): boolean
	return parts ~= nil and parts.root.Visible
end

function LobbyGuideController:Init() end

function LobbyGuideController:Start()
	if not bind() then
		return
	end
	player:GetAttributeChangedSignal(GUIDE_ATTRIBUTE):Connect(onGuideChanged)
	InputMode.Changed:Connect(function()
		if shownArgs.name then
			show(shownArgs.name, shownArgs.target, shownArgs.number)
		end
	end)
	onGuideChanged()
end

return LobbyGuideController
