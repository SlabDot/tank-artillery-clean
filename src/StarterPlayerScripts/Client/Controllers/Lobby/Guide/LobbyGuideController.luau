--!strict
-- Walks a new player through the lobby after their first match, one step of FirstMatchConfig.LobbyFlow at a time:
-- claim the level-up crate on the level road, equip its skin, open the victory crate and upgrade its weapon, beat the
-- Rookie Bot again with it, open the Training Chest and buy a crate with it, then PLAY. The server names the current
-- step in the LobbyGuide attribute and moves it on when a step is reported done (TutorialStep), so it picks up where
-- they left off on any server. Each step spotlights its button (the lobby greys out around it), counts as STEP n of
-- the flow and ends on NICE!. While it runs, items wait to auto-open and toasts wait for its hint to go.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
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
local PAID_RANDOM_ATTRIBUTE = "PaidRandomAllowed"
local POLL_SECONDS = 0.2
local GARAGE_PANEL = "Weapons"
local LEVELS_PANEL = "LevelRewards"
local SHOP_PANEL = "Shop"
local PARTY_PANEL = "Party"
local STARTER_PANEL = "StarterPack"
local PARTY_GUI = "LobbyParty"
local CLOSE_BUTTON = "close"
-- The level whose road reward is the guide's level-up crate (RewardsConfig.LevelRewards[2]), and the mirrored
-- folder of claimed level rewards.
local GUIDE_LEVEL = 2
local CLAIMED_LEVELS = "ClaimedLevelRewards"
local STARTER_WAIT = 3
-- Hints over an open panel that ring its close button: the panel is the point, so it is never greyed out.
local UNDIMMED: { [string]: boolean } = { InviteParty = true }
local INVITE_BUTTON = "invite_button"
-- Steps up to PLAY are counted; the invite comes a match later.
local COUNTED_STEPS = table.find(FirstMatchConfig.LobbyFlow, "Play") or #FirstMatchConfig.LobbyFlow
local TANKS_BUTTON = "customize_button"
local WEAPONS_BUTTON = "weapons_button"
local CRATES_BUTTON = "crates_button"
local LEVEL_PLATE = "level_plate"
local PLAY_BUTTON = "play_button"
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

type Parts = {
	root: GuiObject,
	title: TextLabel,
	keys: TextLabel,
	step: TextLabel?,
	home: UDim2,
	homeAnchor: Vector2,
}

local LobbyGuideController = {}

local player = Players.LocalPlayer
local parts: Parts? = nil
local pointer: GuidePointer.Pointer? = nil
local hand: GuideHand.Hand? = nil
local skip: GuideSkip.Skip? = nil
local guide = Janitor.new()
-- What one step listens to, dropped when the step ends or the guide is cut off mid-step.
local stepJanitor = Janitor.new()
local running = false
-- While the rematch step is up, PLAY starts the rematch instead of opening the mode picker.
local takingPlay = false
local playTaken = false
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

-- Each frame the hint is up: at its authored spot over the lobby, beside what it rings over a panel.
local function place()
	local view = parts
	if not view or not view.root.Visible then
		return
	end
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
	if skip then
		GuideSkip.Show(skip, hint ~= nil)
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

-- Spotlights a HUD button with hint `name` until some panel opens; true when it is `panel`.
local function pressButton(name: string, button: string, panel: string, number: number): boolean
	local target = findButton(button)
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

-- The crate the level (or the rematch) paid: the hint, then the server opens it into the usual reveal.
local function openCrate(step: string, number: number): boolean
	show(step, nil, number)
	-- A panel opened over it (the level road, say) takes the screen; the hint steps aside rather than sit on top.
	holdOrTap(FirstMatchConfig.CrateHintSeconds, clear)
	show(nil)
	report(step)
	awaitReveal()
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

-- The garage on the crate's skin, with EQUIP spotlighted until it is on their tank.
local function equipSkin(number: number): boolean
	if not pressButton("Tanks", TANKS_BUTTON, GARAGE_PANEL, number) then
		return false
	end
	local garage = Loader.WeaponsPanelController
	garage:Show("Tanks", FirstMatchConfig.CrateSkin)
	local function equipped(): boolean
		return player:GetAttribute("SkinId") == FirstMatchConfig.CrateSkin
	end
	show("Equip", garage:ActionButton(), number)
	waitUntil(function()
		return equipped() or LobbyPanels.Current() ~= GARAGE_PANEL
	end)
	show(nil)
	-- Closing the garage counts too, so a player without the skin is never held here.
	report("Tanks")
	if equipped() then
		nice()
	end
	return true
end

-- PLAY, but into the rematch: the press is taken before the mode picker opens, and the server sends them to the
-- Rookie Bot.
local function rematch(number: number): boolean
	local target = findButton(PLAY_BUTTON)
	if not target then
		return false
	end
	playTaken, takingPlay = false, true
	show("Rematch", target, number)
	waitUntil(function()
		return playTaken or panelOpened()
	end)
	takingPlay = false
	show(nil)
	if not playTaken then
		return false
	end
	report("Rematch")
	return true
end

-- The new weapon in the weapons panel, with UPGRADE spotlighted (the server filled its XP); it counts once the
-- panel closes, upgraded or not, so a missing upgrade never strands the guide.
local function upgradeWeapon(number: number): boolean
	if not pressButton("Weapons", WEAPONS_BUTTON, GARAGE_PANEL, number) then
		return false
	end
	local garage = Loader.WeaponsPanelController
	garage:Show("Weapons", FirstMatchConfig.CrateWeapon)
	local upgraded = false
	stepJanitor:Add(UpgradeResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.ok == true and data.weaponId == FirstMatchConfig.CrateWeapon then
			upgraded = true
		end
	end), "Disconnect")
	show("Upgrade", garage:UpgradeButton(), number)
	waitUntil(function()
		return upgraded or LobbyPanels.Current() ~= GARAGE_PANEL
	end)
	stepJanitor:Cleanup()
	show(nil)
	report("Weapons")
	if upgraded then
		nice()
	end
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
	return true
end

-- TRAINING COMPLETE!, then the server opens the Training Chest into a jackpot reveal.
local function complete(number: number): boolean
	show("Complete", nil, number)
	holdOrTap(FirstMatchConfig.CompleteSeconds)
	show(nil)
	report("Complete")
	awaitReveal()
	return true
end

-- After their first real match: the party card's INVITE, then the party panel explained until it closes.
local function invite(): boolean
	local target = findIn(PARTY_GUI, INVITE_BUTTON)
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
	show("InviteParty", findIn(PARTY_GUI, CLOSE_BUTTON))
	waitUntil(function()
		return LobbyPanels.Current() ~= PARTY_PANEL
	end)
	show(nil)
	report("Invite")
	return true
end

-- Once training is over, the Starter Pack gets its one showing before the player heads into real matches. The panel
-- decides whether it can be offered at all (bought, expired, barred by policy) and says so.
local function offerStarterPack()
	local panel = Loader.StarterPackPanelController
	if not panel or type(panel.OfferOnce) ~= "function" then
		return
	end
	-- The server starts the offer as this step begins; its end time can replicate a moment after the step does.
	if not waitUntil(function()
		return panel:OfferOnce()
	end, STARTER_WAIT) then
		return
	end
	waitUntil(function()
		return LobbyPanels.Current() ~= STARTER_PANEL
	end)
	waitUntil(clear)
end

local function play(number: number): boolean
	offerStarterPack()
	local target = findButton(PLAY_BUTTON)
	if not target then
		return false
	end
	show("Play", target, number)
	waitUntil(panelOpened)
	show(nil)
	report("Play")
	return true
end

-- Runs one step; true once it has been reported to the server.
local function runStep(step: string, number: number): boolean
	if step == "Crate" then
		return claimLevelCrate(number)
	elseif step == "WeaponCrate" then
		return openCrate(step, number)
	elseif step == "Complete" then
		return complete(number)
	elseif step == "Tanks" then
		return equipSkin(number)
	elseif step == "Rematch" then
		return rematch(number)
	elseif step == "Weapons" then
		return upgradeWeapon(number)
	elseif step == "BuyCrate" then
		return buyCrate(number)
	elseif step == "Play" then
		return play(number)
	elseif step == "Invite" then
		return invite()
	end
	return false
end

local function finish()
	running = false
	takingPlay, playTaken = false, false
	stepJanitor:Cleanup()
	guide:Cleanup()
	show(nil)
end

local function run()
	if running then
		return
	end
	running = true
	guide:Add(task.spawn(function()
		ClientReady.WaitForLoadingDone(FirstMatchConfig.ClaimWaitSeconds)
		task.wait(FirstMatchConfig.LobbyGuideDelay)
		while running do
			local step = current()
			if not step then
				break
			end
			if not waitUntil(clear) then
				continue
			end
			if current() ~= step then
				continue
			end
			local number = table.find(FirstMatchConfig.LobbyFlow, step) or 1
			if runStep(step, number) then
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
		warn(`[LobbyGuideController] {GUI_NAME}/{ROOT_NAME} with title_text and keys_text is missing`)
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

-- Called by the lobby's PLAY button first; true when the guide has taken the press.
function LobbyGuideController:TakePlay(): boolean
	if not takingPlay then
		return false
	end
	playTaken = true
	return true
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
