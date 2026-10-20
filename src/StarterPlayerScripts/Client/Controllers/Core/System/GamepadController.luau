--!strict
-- Console menus: while the player is on a gamepad, something sensible is always selected. An open modal (a popup,
-- the reveal, the weapon picker) keeps the selection inside it, an open lobby panel likewise, and the idle lobby
-- comes back to PLAY. B goes back: it closes the top modal or the open panel, or leaves a queue search. Battle
-- controls live in ArenaInput; this only looks after the menus, and stays out of the arena unless a modal is up.
local ContextActionService = game:GetService("ContextActionService")
local GamepadService = game:GetService("GamepadService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local InputMode = require("./InputMode")
local UiFocus = require("../Ui/UiFocus")
local LobbyPanels = require("../../Lobby/LobbyPanels")
local ArenaContext = require("../../Arena/View/ArenaContext")
local HudConfirm = require("../../Arena/Hud/HudConfirm")
local HudWeapons = require("../../Arena/Hud/HudWeapons")

local BACK_ACTION = "GamepadBack"
-- The bumpers flip an open panel's tabs; bound only while one is open, so in battle they still switch weapons.
local TABS_ACTION = "GamepadTabs"
-- View/Select (Share or the touchpad on PlayStation) swaps button-to-button selection for a free cursor, for menus
-- that are easier to point at. It needs StarterGui.VirtualCursorMode = Enabled, which scripts cannot set.
local CURSOR_ACTION = "GamepadCursor"
-- Above the default bindings, so B reaches menus before anything else listens for it.
local BACK_PRIORITY = Enum.ContextActionPriority.High.Value
local KEEP_SECONDS = 0.2
local HUD_GUI = "LobbyHud"
local HOME_BUTTON = "play_button"
local HIGHLIGHT_GUI = "GamepadSelection"
local HIGHLIGHT_NAME = "highlight"
-- An ImageLabel with this attribute (a KeyCode name such as "ButtonA") shows that button's Xbox or PlayStation
-- glyph, and only while the player is on a gamepad.
local GLYPH_ATTRIBUTE = "PadKey"

-- `root` finds the modal's frame (nil while it does not exist); while it is shown the selection stays inside it.
-- `pick` says what to select now, and nil clears the selection so A reaches the modal's own tap handling. `back`
-- runs on B.
export type Modal = {
	key: string,
	root: () -> GuiObject?,
	pick: (root: GuiObject) -> GuiObject?,
	back: (() -> ())?,
}

local GamepadController = {}

local player = Players.LocalPlayer
local modals: { Modal } = {}
local glyphs: { [ImageLabel]: boolean } = setmetatable({} :: any, { __mode = "k" })
local nextKeep = 0

-- Every ancestor counts: the engine warns when the selection lands on a button inside a hidden frame.
local function shown(object: GuiObject?): boolean
	if not object or not object:IsDescendantOf(player.PlayerGui) then
		return false
	end
	local at: Instance? = object
	while at and at ~= player.PlayerGui do
		if at:IsA("GuiObject") and not at.Visible then
			return false
		end
		if at:IsA("LayerCollector") and not at.Enabled then
			return false
		end
		at = at.Parent
	end
	return true
end

-- The first shown GuiButton named `name` under `root`.
local function named(root: Instance, name: string): GuiObject?
	for _, item in root:GetDescendants() do
		if item.Name == name and item:IsA("GuiButton") and shown(item) then
			return item
		end
	end
	return nil
end

-- A modal's frame: `path` under the ScreenGui `guiName`.
local function at(guiName: string, path: string): () -> GuiObject?
	return function()
		local gui = player.PlayerGui:FindFirstChild(guiName)
		local found = gui and gui:FindFirstChild(path, true)
		return if found and found:IsA("GuiObject") then found else nil
	end
end

local function pickNamed(...: string): (GuiObject) -> GuiObject?
	local names = { ... }
	return function(root: GuiObject)
		for _, name in names do
			local found = named(root, name)
			if found then
				return found
			end
		end
		return nil
	end
end

-- The crate reveal: the wheel's hub, the face-down cards; nothing while it waits for a tap (A then opens the crate,
-- skips ahead or collects through RewardRevealController).
local function revealPick(root: GuiObject): GuiObject?
	local collect = root:FindFirstChild("collect_text", true)
	if collect and collect:IsA("GuiObject") and shown(collect) then
		return nil
	end
	local wheel = root:FindFirstChild("wheel", true)
	if wheel and wheel:IsA("GuiObject") and shown(wheel) then
		return named(wheel, "hub")
	end
	local cards = root:FindFirstChild("pick_cards", true)
	if cards and cards:IsA("GuiObject") and shown(cards) then
		return named(cards, "pick_card")
	end
	return nil
end

-- Later entries win when two are up at once.
local BUILT_IN: { Modal } = {
	{
		key = "WeaponGrid",
		root = at("MatchWeaponGrid", "Weapons_Bottom_frame"),
		pick = pickNamed("Hit"),
		back = function()
			HudWeapons.SetGridOpen(false)
		end,
	},
	{
		key = "Stickers",
		root = at("MatchStickers", "Stickers"),
		pick = pickNamed("sticker", "close"),
		back = function()
			Loader.StickerController:Close()
		end,
	},
	{
		key = "Scoreboard",
		root = at("MatchScoreboard", "Match_Stats"),
		pick = pickNamed("close"),
		back = function()
			Loader.MatchStatsController:Close()
		end,
	},
	{ key = "Draft", root = at("MatchWeaponRoll", "Weapon_Rolling"), pick = pickNamed("Hit", "all_button") },
	{ key = "Results", root = at("MatchResults", "Results"), pick = pickNamed("play_button") },
	{ key = "LeaveMatch", root = at("MatchLeaveConfirm", "Confirm"), pick = pickNamed("stay_button"), back = HudConfirm.Close },
	{ key = "PartyInvite", root = at("LobbyParty", "Invite"), pick = pickNamed("accept_button") },
	{ key = "PartyLeave", root = at("LobbyParty", "LeaveConfirm"), pick = pickNamed("stay_button") },
	{ key = "StreakSave", root = at("StreakSave", "Backdrop"), pick = pickNamed("Skip") },
	{ key = "Reveal", root = at("LobbyReveal", "Reveal"), pick = revealPick },
}

local function topModal(): (Modal?, GuiObject?)
	for index = #modals, 1, -1 do
		local modal = modals[index]
		local root = modal.root()
		if root and shown(root) then
			return modal, root
		end
	end
	return nil, nil
end

local function inside(root: GuiObject): boolean
	local selected = GuiService.SelectedObject
	return selected ~= nil and selected:IsDescendantOf(root) and shown(selected)
end

local function choose(object: GuiObject?)
	if object and not (object.Selectable and shown(object)) then
		object = nil
	end
	if GuiService.SelectedObject ~= object then
		GuiService.SelectedObject = object
	end
end

local function homeButton(): GuiObject?
	local hud = player.PlayerGui:FindFirstChild(HUD_GUI)
	local button = hud and hud:FindFirstChild(HOME_BUTTON, true)
	return if button and button:IsA("GuiObject") then button else nil
end

local function keep()
	if not InputMode.IsGamepad() then
		return
	end
	local modal, root = topModal()
	if GamepadService.GamepadCursorEnabled then
		-- In battle the stick aims, so the cursor only stays while a modal is up.
		if ArenaContext.inArena and not modal then
			GamepadService:DisableGamepadCursor()
		end
		return
	end
	if modal and root then
		local target = modal.pick(root)
		if target == nil then
			choose(nil)
		elseif not inside(root) then
			choose(target)
		end
		return
	end
	local panel = LobbyPanels.CurrentRoot()
	if panel and shown(panel) then
		if not inside(panel) then
			GuiService:Select(panel)
		end
		return
	end
	if ArenaContext.inArena or UiFocus.IsFocused() or player:GetAttribute("InMatch") == true then
		return
	end
	local selected = GuiService.SelectedObject
	if not selected or not shown(selected) then
		choose(homeButton())
	end
end

local function back(): boolean
	local modal = topModal()
	if modal then
		if modal.back then
			modal.back()
		end
		return true
	end
	if LobbyPanels.Current() then
		LobbyPanels.Close()
		return true
	end
	local queue = Loader.QueueController
	if queue and queue:IsSearching() then
		queue:CancelSearch()
		return true
	end
	return false
end

local function onBack(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	-- The top bar handles B itself while one of its icons is selected.
	local selected = GuiService.SelectedObject
	if selected and selected:GetAttribute("CorrespondingIconUID") then
		return Enum.ContextActionResult.Pass
	end
	return if back() then Enum.ContextActionResult.Sink else Enum.ContextActionResult.Pass
end

local function onTabs(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if state ~= Enum.UserInputState.Begin or topModal() then
		return Enum.ContextActionResult.Pass
	end
	local step = if input.KeyCode == Enum.KeyCode.ButtonR1 then 1 else -1
	return if LobbyPanels.StepTabs(step) then Enum.ContextActionResult.Sink else Enum.ContextActionResult.Pass
end

local function onCursor(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	if GamepadService.GamepadCursorEnabled then
		GamepadService:DisableGamepadCursor()
		nextKeep = 0
		return Enum.ContextActionResult.Sink
	end
	if ArenaContext.inArena and not topModal() then
		return Enum.ContextActionResult.Pass
	end
	-- The cursor starts on the selected button, so switching never makes the player hunt for it.
	local selected = GuiService.SelectedObject
	local start = if selected and shown(selected) then selected else nil
	choose(nil)
	GamepadService:EnableGamepadCursor(start :: any)
	return Enum.ContextActionResult.Sink
end

local function onPanelChanged(name: string?)
	nextKeep = 0
	if name then
		ContextActionService:BindActionAtPriority(
			TABS_ACTION,
			onTabs,
			false,
			BACK_PRIORITY,
			Enum.KeyCode.ButtonL1,
			Enum.KeyCode.ButtonR1
		)
	else
		ContextActionService:UnbindAction(TABS_ACTION)
	end
end

local function paintGlyph(label: ImageLabel)
	local name = label:GetAttribute(GLYPH_ATTRIBUTE)
	-- Indexing an Enum with a name it does not have throws.
	local ok, key = pcall(function()
		return (Enum.KeyCode :: any)[name]
	end)
	key = if ok and typeof(key) == "EnumItem" then key else nil
	if key then
		label.Image = UserInputService:GetImageForKeyCode(key)
	end
	label.Visible = key ~= nil and InputMode.IsGamepad()
end

local function watchGlyph(item: Instance)
	if item:IsA("ImageLabel") and item:GetAttribute(GLYPH_ATTRIBUTE) ~= nil then
		glyphs[item] = true
		paintGlyph(item)
	end
end

local function paintGlyphs()
	for label in glyphs do
		paintGlyph(label)
	end
end

-- Adds a modal (see Modal); a key added again replaces the old one.
function GamepadController:AddModal(modal: Modal)
	for index = #modals, 1, -1 do
		if modals[index].key == modal.key then
			table.remove(modals, index)
		end
	end
	table.insert(modals, modal)
	nextKeep = 0
end

-- Selects `object` (or the first button in it) if the player is on a gamepad: the lobby guide pointing at a button.
function GamepadController:Offer(object: GuiObject?)
	if not InputMode.IsGamepad() or not object then
		return
	end
	local button: Instance? = if object:IsA("GuiButton") then object else nil
	if not button then
		for _, item in object:GetDescendants() do
			if item:IsA("GuiButton") and not item:GetAttribute("ClickBlock") then
				button = item
				break
			end
		end
	end
	choose((button or object) :: any)
end

function GamepadController:Init() end

function GamepadController:Start()
	for _, modal in BUILT_IN do
		self:AddModal(modal)
	end
	local highlight = StarterGui:FindFirstChild(HIGHLIGHT_GUI)
	local template = highlight and highlight:FindFirstChild(HIGHLIGHT_NAME)
	if template and template:IsA("GuiObject") then
		-- The authored template stays hidden, or it rings the whole screen; only the selection's copy shows.
		local ring = template:Clone()
		ring.Visible = true
		player:WaitForChild("PlayerGui").SelectionImageObject = ring
	end
	ContextActionService:BindActionAtPriority(BACK_ACTION, onBack, false, BACK_PRIORITY, Enum.KeyCode.ButtonB)
	ContextActionService:BindActionAtPriority(CURSOR_ACTION, onCursor, false, BACK_PRIORITY, Enum.KeyCode.ButtonSelect)
	InputMode.Changed:Connect(function(mode: InputMode.Mode)
		if mode ~= "Gamepad" then
			choose(nil)
		end
		nextKeep = 0
		paintGlyphs()
	end)
	-- A different pad (an Xbox one after a PlayStation one) has different glyphs.
	UserInputService.GamepadConnected:Connect(paintGlyphs)
	GamepadService:GetPropertyChangedSignal("GamepadCursorEnabled"):Connect(function()
		nextKeep = 0
	end)
	local playerGui = player:WaitForChild("PlayerGui")
	for _, item in playerGui:GetDescendants() do
		watchGlyph(item)
	end
	playerGui.DescendantAdded:Connect(watchGlyph)
	LobbyPanels.Changed:Connect(onPanelChanged)
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now >= nextKeep then
			nextKeep = now + KEEP_SECONDS
			keep()
		end
	end)
end

return GamepadController
