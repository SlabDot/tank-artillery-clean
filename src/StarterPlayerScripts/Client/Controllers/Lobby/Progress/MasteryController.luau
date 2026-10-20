--!strict
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local MasteryConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/MasteryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local TextStyle = require("@game/ReplicatedStorage/Shared/Util/Ui/TextStyle")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local UiMotion = require("../../Core/Ui/UiMotion")
local UiFocus = require("../../Core/Ui/UiFocus")
local PopupShade = require("../../Core/Ui/PopupShade")
local RewardFly = require("../../Core/Ui/RewardFly")
local GrantCard = require("./GrantCard")

local MasteryState = Packet("MasteryState")
local ClaimMastery = Packet("ClaimMastery")

local GUI_NAME = "LobbyMastery"
local ROOT_NAME = "Mastery"
local FOCUS_KEY = "Mastery"
local ROW_NAME = "star_row"
local CHIP_NAME = "reward_chip"
local STAR_LIT = Color3.new(1, 1, 1)
local STAR_UNLIT = Color3.fromRGB(90, 96, 115)
local STAR_POP = 1.5
-- Each task's name is tinted by what it counts, so the two tasks in a row read apart at a glance.
local STAT_STYLES: { [string]: string } = { Uses = "Rare", Damage = "Red", Kills = "Epic" }
local LEVEL_MET_STYLE = "Green"
local IN_PROGRESS_STYLE = "Rare"
local LOCKED_STYLE = "Common"
-- A star whose weapon level isn't reached yet greys out (its tasks still count).
local LOCKED_FADE = 0.7
local LOCKED_CHIP_FADE = 0.4
local GREY = Color3.fromRGB(120, 124, 136)
local STAR_GREY = Color3.fromRGB(70, 72, 84)

type Progress = { stars: number, Uses: number, Damage: number, Kills: number }

local MasteryController = {}

local log = Log.new("MasteryController")
MasteryController.Changed = Signal.new()

local janitor = Janitor.new()
local weapons: { [string]: Progress } = {}
local root: GuiObject? = nil
local shade: PopupShade.Shade? = nil
local rows: { GuiObject } = {}
-- One authored reward chip, copied per reward into each row (the copies live and die with their row).
local chipTemplate: GuiObject? = nil
-- Each row's authored stroke thickness, so the star being worked on can be outlined thicker.
local strokeWidths: { [GuiObject]: number } = {}
-- Each bar fill's authored colour, put back when its row stops being greyed out.
local fillColors: { [ImageLabel]: Color3 } = setmetatable({}, { __mode = "k" }) :: any
local shownId: string? = nil

local function count(value: any): number
	return if type(value) == "number" and value == value then math.max(0, math.floor(value)) else 0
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

local function tasksDone(progress: Progress, star: MasteryConfig.Star): boolean
	for _, task in star.tasks do
		if (progress :: any)[task.stat] < task.goal then
			return false
		end
	end
	return true
end

function MasteryController:Get(weaponId: string): Progress?
	return weapons[weaponId]
end

-- Whether `weaponId`'s next star has both its tasks done (its weapon level aside).
function MasteryController:TasksDone(weaponId: string): boolean
	local progress = weapons[weaponId]
	local star = if progress then MasteryConfig.Stars[progress.stars + 1] else nil
	return progress ~= nil and star ~= nil and tasksDone(progress, star)
end

-- How far `weaponId` is toward its next star, 0 to 1 (its tasks averaged); 1 once every star is earned.
function MasteryController:NextFraction(weaponId: string): number
	local progress = weapons[weaponId]
	local star = MasteryConfig.Stars[(if progress then progress.stars else 0) + 1]
	if not star then
		return 1
	end
	if not progress or #star.tasks == 0 then
		return 0
	end
	local total = 0
	for _, task in star.tasks do
		total += math.min(((progress :: any)[task.stat] or 0) / task.goal, 1)
	end
	return total / #star.tasks
end

function MasteryController:Stars(weaponId: string): number
	local progress = weapons[weaponId]
	return if progress then progress.stars else 0
end

local function levelOf(weaponId: string): number
	local levels = Loader.WeaponLevelsController
	return if levels then levels:GetLevel(weaponId) else 1
end

-- 1 when `weaponId`'s next star has both tasks done, the weapon level it needs, and waits to be claimed.
function MasteryController:Claimable(weaponId: string): number
	local progress = weapons[weaponId]
	local star = if progress then MasteryConfig.Stars[progress.stars + 1] else nil
	local ready = progress and star and tasksDone(progress, star) and levelOf(weaponId) >= star.level
	return if ready then 1 else 0
end

function MasteryController:ClaimableCount(): number
	local total = 0
	for id in weapons do
		total += self:Claimable(id)
	end
	return total
end

local function paintTask(holder: Instance?, task: MasteryConfig.Task?, progress: Progress, earned: boolean, locked: boolean)
	if not holder or not holder:IsA("GuiObject") then
		return
	end
	holder.Visible = task ~= nil
	if not task then
		return
	end
	local have = math.min((progress :: any)[task.stat] or 0, task.goal)
	local done = earned or have >= task.goal
	-- Short numbers (25K) keep each task on one line.
	setText(holder, "task_text", string.upper(string.format(MasteryConfig.StatText[task.stat], Format.Short(task.goal))))
	local label = find(holder, "task_text")
	if label and label:IsA("TextLabel") then
		TextStyle.Apply(label, STAT_STYLES[task.stat])
	end
	setText(holder, "progress_text", if done then "COMPLETED" else `{Format.Short(have)}/{Format.Short(task.goal)}`)
	-- The fill is masked by a hard-edged UIGradient, so it keeps the bar's rounded ends: offset = fraction - 0.5.
	local fill = find(holder, "BarMoving")
	local mask = fill and fill:FindFirstChildOfClass("UIGradient")
	if mask then
		mask.Offset = Vector2.new((if done then 1 else have / task.goal) - 0.5, 0)
	end
	if fill and fill:IsA("ImageLabel") then
		fillColors[fill] = fillColors[fill] or fill.ImageColor3
		fill.ImageColor3 = if locked then GREY else fillColors[fill]
	end
	local frame = root
	local icon = find(holder, "task_icon")
	local art = if frame then frame:GetAttribute(`Icon_{task.stat}`) else nil
	if icon and icon:IsA("ImageLabel") and type(art) == "string" then
		icon.Image = art
	end
	local fade = if locked then LOCKED_FADE else 0
	for _, name in { "task_icon", "task_text", "progress_text" } do
		local part = find(holder, name)
		if part and part:IsA("ImageLabel") then
			part.ImageTransparency = fade
		elseif part and part:IsA("TextLabel") then
			part.TextTransparency = fade
		end
	end
end

local function paintChips(row: GuiObject, star: MasteryConfig.Star, locked: boolean)
	local frame = root
	local chips, template = find(row, "rewards"), chipTemplate
	if not chips or not template or not frame then
		return
	end
	for _, old in chips:GetChildren() do
		if old.Name == CHIP_NAME then
			old:Destroy()
		end
	end
	for order, grant in star.grants do
		local chip = template:Clone()
		chip.LayoutOrder = order
		local art = find(chip, "chip_icon")
		if art and art:IsA("ImageLabel") then
			art.Image = GrantCard.IconOf(frame, grant)
			art.ImageColor3 = if locked then GREY else Color3.new(1, 1, 1)
			art.ImageTransparency = if locked then LOCKED_CHIP_FADE else 0
		end
		setText(chip, "chip_text", GrantCard.Short(grant))
		local amount = find(chip, "chip_text")
		if amount and amount:IsA("TextLabel") then
			amount.TextTransparency = if locked then LOCKED_FADE else 0
		end
		chip.Parent = chips
	end
end

local function paintRow(row: GuiObject, index: number, progress: Progress, level: number)
	local star = MasteryConfig.Stars[index]
	row.Visible = star ~= nil
	if not star then
		return
	end
	local earned = index <= progress.stars
	local isNext = index == progress.stars + 1
	local leveled = level >= star.level
	-- Until the weapon reaches the star's level the whole row greys out under a padlock, with LEVEL UP to go get it.
	local levelLocked = not earned and not leveled
	local ready = isNext and leveled and tasksDone(progress, star)
	for slot = 1, 2 do
		paintTask(find(row, `task_{slot}`), star.tasks[slot], progress, earned, levelLocked)
	end
	paintChips(row, star, levelLocked)
	for _, name in { "lock_big", "lock_text", "lock_hit", "upgrade_button" } do
		show(row, name, levelLocked)
	end
	setText(row, "lock_text", `UNLOCKS AT WEAPON LV {star.level}`)
	setText(row, "star_text", tostring(index))
	local number = find(row, "star_text")
	if number and number:IsA("TextLabel") then
		number.TextTransparency = if levelLocked then LOCKED_CHIP_FADE else 0
	end
	local starIcon = find(row, "star_icon")
	if starIcon and starIcon:IsA("ImageLabel") then
		starIcon.ImageColor3 = if earned then STAR_LIT elseif levelLocked then STAR_GREY else STAR_UNLIT
	end
	show(row, "done_icon", earned)
	show(row, "claim_button", ready)
	show(row, "locked_text", not earned and not ready and not levelLocked)
	setText(row, "locked_text", if isNext then "IN PROGRESS" else "LOCKED")
	local status = find(row, "locked_text")
	if status and status:IsA("TextLabel") then
		TextStyle.Apply(status, if isNext then IN_PROGRESS_STYLE else LOCKED_STYLE)
	end
	local need = find(row, "level_text")
	if need and need:IsA("TextLabel") then
		need.Text = `LV {star.level}`
		TextStyle.Apply(need, if levelLocked then LOCKED_STYLE else LEVEL_MET_STYLE)
	end
	-- Earned stars turn their row green, the one being worked on keeps its colour with a bright outline, later ones
	-- dim, and a level-locked one goes grey.
	local frame = root
	local tintKey = if earned
		then "DoneColor"
		elseif levelLocked then "GreyColor"
		elseif isNext then "ActiveColor"
		else "LockedColor"
	local tint = frame and frame:GetAttribute(tintKey)
	if typeof(tint) == "Color3" and row:IsA("ImageLabel") then
		row.ImageColor3 = tint
	end
	local stroke = row:FindFirstChild("border")
	if stroke and stroke:IsA("UIStroke") then
		local width = strokeWidths[row] or stroke.Thickness
		strokeWidths[row] = width
		local glow = frame and frame:GetAttribute("ActiveStroke")
		local active = isNext and not levelLocked
		stroke.Thickness = if active then width * 3 else width
		stroke.Color = if active and typeof(glow) == "Color3" then glow else Color3.new(0, 0, 0)
	end
end

local function paint()
	local frame, id = root, shownId
	if not frame or not id then
		return
	end
	local weapon = WeaponConfig.Weapons[id]
	local progress = weapons[id] or { stars = 0, Uses = 0, Damage = 0, Kills = 0 }
	setText(frame, "weapon_name", string.upper(if weapon then weapon.name else id))
	local icon = find(frame, "weapon_icon")
	if icon and icon:IsA("ImageLabel") then
		IconArt.Apply(icon, ImagesConfig.Weapon(id))
	end
	local header = find(frame, "stars")
	for index = 1, #MasteryConfig.Stars do
		local star = find(header, `star_{index}`)
		if star and star:IsA("ImageLabel") then
			star.ImageColor3 = if index <= progress.stars then STAR_LIT else STAR_UNLIT
		end
	end
	for index, row in rows do
		paintRow(row, index, progress, levelOf(id))
	end
end

-- A star just claimed pops in the header and on its row.
local function celebrate(stars: number)
	local frame = root
	if not frame or not frame.Visible then
		return
	end
	for _, target in { find(find(frame, "stars"), `star_{stars}`), find(rows[stars], "star_icon") } do
		if target and target:IsA("GuiObject") then
			UiMotion.Pop(target, STAR_POP)
		end
	end
	Sfx.Play("Reveal_Chime")
end

local function close()
	local frame = root
	shownId = nil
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

function MasteryController:Open(weaponId: string)
	local frame = root
	if not frame or not WeaponConfig.Weapons[weaponId] then
		return
	end
	shownId = weaponId
	paint()
	UiFocus.Focus(FOCUS_KEY, close)
	if shade then
		shade.show()
	end
	UiMotion.Open(frame)
end

local function apply(data: any)
	if type(data) ~= "table" or type(data.weapons) ~= "table" then
		return
	end
	local before = if shownId then MasteryController:Stars(shownId) else 0
	table.clear(weapons)
	for id, entry in data.weapons do
		if type(id) == "string" and WeaponConfig.Weapons[id] and type(entry) == "table" then
			weapons[id] = {
				stars = math.clamp(count(entry.stars), 0, #MasteryConfig.Stars),
				Uses = count(entry.Uses),
				Damage = count(entry.Damage),
				Kills = count(entry.Kills),
			}
		end
	end
	paint()
	local after = if shownId then MasteryController:Stars(shownId) else 0
	if after > before then
		celebrate(after)
	end
	MasteryController.Changed:Fire()
end

local function bind(gui: Instance)
	janitor:Cleanup()
	table.clear(rows)
	local frame = gui:FindFirstChild(ROOT_NAME)
	if not frame or not frame:IsA("GuiObject") then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing; the mastery panel is not bound", GUI_NAME, ROOT_NAME)
		return
	end
	root = frame
	frame.Visible = false
	shade = PopupShade.Bind(gui, close, janitor)
	local road = find(frame, "road")
	local children: { Instance } = if road then road:GetChildren() else {}
	for _, row in children do
		if row.Name == ROW_NAME and row:IsA("GuiObject") then
			table.insert(rows, row)
		end
	end
	table.sort(rows, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	-- The authored sample chips are cleared; the first is kept as the template.
	for _, row in rows do
		local chips: { Instance } = (find(row, "rewards") or row):GetChildren()
		for _, chip in chips do
			if chip.Name == CHIP_NAME and chip:IsA("GuiObject") then
				if not chipTemplate then
					chipTemplate = chip:Clone()
				end
				chip:Destroy()
			end
		end
	end
	if chipTemplate then
		janitor:Add(chipTemplate, "Destroy")
	end
	for _, row in rows do
		for _, name in { "upgrade_button", "lock_hit" } do
			local button = find(row, name)
			if button and button:IsA("GuiButton") then
				janitor:Add(button.Activated:Connect(function()
					local id = shownId
					if id then
						Sfx.Play("UI_Pop")
						close()
						Loader.WeaponsPanelController:PointUpgrade(id)
					end
				end), "Disconnect")
			end
		end
		local claim = find(row, "claim_button")
		if claim and claim:IsA("GuiButton") then
			janitor:Add(claim.Activated:Connect(function()
				local id = shownId
				if id and MasteryController:Claimable(id) > 0 then
					Sfx.Play("UI_Pop")
					RewardFly.Claimed(row)
					ClaimMastery:Fire({ weaponId = id })
				end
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

function MasteryController:Init() end

function MasteryController:Start()
	MasteryState.OnClientEvent:Connect(apply)
	-- A weapon level-up can make a star claimable, so the popup and the badges follow it.
	Loader.WeaponLevelsController.Changed:Connect(function()
		paint()
		MasteryController.Changed:Fire()
	end)
	ClientReady.BindGui(GUI_NAME, bind)
end

return MasteryController
