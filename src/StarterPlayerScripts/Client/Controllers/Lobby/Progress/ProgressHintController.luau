--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local MasteryConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/MasteryConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local WeaponLevel = require("@game/ReplicatedStorage/Shared/Util/Data/WeaponLevel")
local ArenaContext = require("../../Arena/View/ArenaContext")

-- Hints wait for the player to be back in the lobby, checked this often.
local LOBBY_POLL_SECONDS = 1
-- Mastery opens once the Weapons panel has finished opening.
local MASTERY_OPEN_DELAY = 0.4
local IN_MATCH_ATTRIBUTE = "InMatch"

-- Nudges toward the next step of a weapon's progression, each said once: a star ready to claim, a star's tasks done
-- but its weapon level missing, a weapon ready to upgrade. Each toast's button goes straight there.
local ProgressHintController = {}

type Hint = { key: string, text: string, label: string, run: () -> () }

-- What has been hinted, by "<kind>:<weapon>:<step>". Filled silently from the first data, so a join doesn't
-- replay every hint the player has already had the chance to see.
local hinted: { [string]: boolean } = {}
local seeded = { levels = false, mastery = false }
local waiting: { Hint } = {}
local pumping = false

local function nameOf(weaponId: string): string
	local weapon = WeaponConfig.Weapons[weaponId]
	return string.upper(if weapon then weapon.name else weaponId)
end

local function openMastery(weaponId: string)
	Loader.WeaponsPanelController:ShowWeapon(weaponId)
	task.delay(MASTERY_OPEN_DELAY, function()
		Loader.MasteryController:Open(weaponId)
	end)
end

local function pointUpgrade(weaponId: string)
	Loader.WeaponsPanelController:PointUpgrade(weaponId)
end

local function inLobby(): boolean
	return not ArenaContext.inArena and Players.LocalPlayer:GetAttribute(IN_MATCH_ATTRIBUTE) ~= true
end

local function pump()
	if pumping then
		return
	end
	pumping = true
	task.spawn(function()
		while #waiting > 0 do
			if not inLobby() then
				task.wait(LOBBY_POLL_SECONDS)
				continue
			end
			local hint = table.remove(waiting, 1) :: Hint
			Loader.NotificationController:ShowAction(hint.text, "success", hint.label, hint.run)
		end
		pumping = false
	end)
end

local function offer(hint: Hint, silent: boolean)
	if hinted[hint.key] then
		return
	end
	hinted[hint.key] = true
	if not silent then
		table.insert(waiting, hint)
		pump()
	end
end

local function checkLevels()
	local levels = Loader.WeaponLevelsController
	if not levels:HasData() then
		return
	end
	local silent = not seeded.levels
	seeded.levels = true
	for id in WeaponConfig.Weapons do
		local level = levels:GetLevel(id)
		local needed = WeaponLevel.XpForNext(level)
		if needed and levels:GetXp(id) >= needed then
			offer({
				key = `upgrade:{id}:{level + 1}`,
				text = `{nameOf(id)} CAN UPGRADE TO LV {level + 1}!`,
				label = "UPGRADE",
				run = function()
					pointUpgrade(id)
				end,
			}, silent)
		end
	end
end

local function checkMastery(silent: boolean)
	local mastery, levels = Loader.MasteryController, Loader.WeaponLevelsController
	for id in WeaponConfig.Weapons do
		local progress = mastery:Get(id)
		local stars = if progress then progress.stars else 0
		local star = MasteryConfig.Stars[stars + 1]
		if not progress or not star or not mastery:TasksDone(id) then
			continue
		end
		local name, next = nameOf(id), stars + 1
		if levels:GetLevel(id) >= star.level then
			offer({
				key = `claim:{id}:{next}`,
				text = `★{next} READY ON {name}!`,
				label = "CLAIM",
				run = function()
					openMastery(id)
				end,
			}, silent)
		else
			offer({
				key = `level:{id}:{next}`,
				text = `★{next} TASKS DONE! UPGRADE {name} TO LV {star.level}`,
				label = "LEVEL UP",
				run = function()
					pointUpgrade(id)
				end,
			}, silent)
		end
	end
end

function ProgressHintController:Init() end

function ProgressHintController:Start()
	Loader.WeaponLevelsController.Changed:Connect(function()
		checkLevels()
		if seeded.mastery then
			checkMastery(false)
		end
	end)
	Loader.MasteryController.Changed:Connect(function()
		local silent = not seeded.mastery
		seeded.mastery = true
		checkMastery(silent)
	end)
end

return ProgressHintController
