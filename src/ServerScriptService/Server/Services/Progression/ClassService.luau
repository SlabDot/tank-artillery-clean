--!strict
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local ProgressionKit = require("@game/ServerScriptService/Modules/ProgressionKit")
local ClassesConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/ClassesConfig")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local ClassSnapshot = Packet("ClassSnapshot")
local RequestClasses = Packet("RequestClasses")
local EquipClass = Packet("EquipClass")
local UnlockClass = Packet("UnlockClass")
local ClassResult = Packet("ClassResult")
local ClassLeveledUp = Packet("ClassLeveledUp")
local Notify = Packet("Notify")

local DEFAULT_CLASS = "Standard"
local EQUIP_GAP = 0.3

local ClassService = {}

local log = Log.new("ClassService")
local byId: { [string]: ClassesConfig.Class } = {}
local classIds: { string } = {}
local lastEquip: { [Player]: number } = {}

for _, class in ClassesConfig.Classes do
	byId[class.id] = class
	table.insert(classIds, class.id)
end

local function profileData(player: Player): any
	return PlayerProfile.Get(player)
end

local tracks = ProgressionKit.Tracks.new({
	name = "Class",
	tracks = classIds,
	maxLevel = ClassesConfig.MaxLevel,
	xpForLevel = function(level: number): number
		return math.floor(ClassesConfig.XpBase * ClassesConfig.XpGrowth ^ (level - 1))
	end,
	getState = function(player: Player): any
		local data = profileData(player)
		if not data then
			return nil
		end
		if type(data.ClassXp) ~= "table" then
			data.ClassXp = {}
		end
		return data.ClassXp
	end,
	onChanged = function(player: Player)
		(ClassService :: any):SendSnapshot(player)
	end,
	onLevelUp = function(player: Player, classId: string, level: number)
		ClassLeveledUp:FireClient(player, { classId = classId, level = level })
		GameEvents.ClassLevelUp:Fire(player, classId :: any, level)
		Notify:FireClient(player, { text = `{byId[classId].name} reached level {level}!`, kind = "success" })
	end,
})

function ClassService:Owns(player: Player, classId: string): boolean
	local data = profileData(player)
	return data ~= nil and type(data.OwnedClasses) == "table" and data.OwnedClasses[classId] == true
end

function ClassService:Equipped(player: Player): string
	local data = profileData(player)
	local equipped = data and data.EquippedClass
	if type(equipped) == "string" and byId[equipped] and self:Owns(player, equipped) then
		return equipped
	end
	return DEFAULT_CLASS
end

function ClassService:Level(player: Player, classId: string?): number
	return tracks:GetLevel(player, classId or self:Equipped(player))
end

-- A perk of the player's equipped class at its current level. Multipliers default to 1 and
-- flat additions to 0, so a caller can always apply the result.
function ClassService:Perk(player: Player, perk: string): number
	local neutral = if string.sub(perk, -3) == "Mul" then 1 else 0
	local class = byId[self:Equipped(player)]
	if not class then
		return neutral
	end
	local base = (class.base :: any)[perk]
	if type(base) ~= "number" then
		return neutral
	end
	local perLevel = (class.perLevel :: any)[perk]
	local levels = tracks:GetLevel(player, class.id) - 1
	return base + (if type(perLevel) == "number" then perLevel * levels else 0)
end

function ClassService:AddXP(player: Player, amount: number): boolean
	local classId = self:Equipped(player)
	local ok = tracks:AddXP(player, classId, amount)
	if ok then
		GameEvents.ClassXP:Fire(player, classId :: any, amount)
	end
	return ok
end

function ClassService:Grant(player: Player, classId: string): boolean
	if not byId[classId] or not PlayerProfile.IsLoaded(player) then
		return false
	end
	if Loader.DataManager:SetValue(player, `OwnedClasses.{classId}`, true) == nil then
		log:Error("granting class %s to %s failed to save", classId, player.Name)
		return false
	end
	GameEvents.ClassUnlocked:Fire(player, classId :: any)
	self:SendSnapshot(player)
	return true
end

function ClassService:Equip(player: Player, classId: string): (boolean, string?)
	if not byId[classId] then
		return false, "UnknownClass"
	end
	if not self:Owns(player, classId) then
		return false, "NotOwned"
	end
	-- A tank is built from the equipped class when the round starts, so swapping mid-round would do nothing.
	if Loader.RoundService:IsInRound(player) then
		return false, "InRound"
	end
	if Loader.DataManager:SetValue(player, "EquippedClass", classId) == nil then
		log:Warn("equipping class %s for %s failed to save", classId, player.Name)
		return false, "NotLoaded"
	end
	GameEvents.ClassEquipped:Fire(player, classId :: any)
	self:SendSnapshot(player)
	return true, nil
end

function ClassService:SendSnapshot(player: Player)
	if not PlayerProfile.IsLoaded(player) then
		return
	end
	local ShopService = Loader.ShopService
	local equipped = self:Equipped(player)
	local list = {}
	for _, class in ClassesConfig.Classes do
		local progress = tracks:GetProgress(player, class.id)
		local entry = ShopService:FindEntry(class.id)
		local requirement = entry and entry.requirement
		table.insert(list, {
			id = class.id,
			name = class.name,
			blurb = class.blurb,
			owned = self:Owns(player, class.id),
			locked = requirement ~= nil and not ShopService:RequirementMet(player, requirement),
			requirement = if requirement then requirement.text else class.unlock.text,
			price = if entry then entry.price else (class.unlock.price or 0),
			level = progress.level,
			levelXp = progress.levelXp,
			nextXp = progress.nextXp,
		})
	end
	ClassSnapshot:FireClient(player, { equipped = equipped, classes = list })
end

function ClassService:Init() end

function ClassService:Start()
	PacketGuard.connect(RequestClasses, "RequestClasses", 1, function(player)
		self:SendSnapshot(player)
	end)

	EquipClass.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.classId) ~= "string" then
			return
		end
		local now = os.clock()
		if now - (lastEquip[player] or 0) < EQUIP_GAP then
			return
		end
		lastEquip[player] = now
		local ok, reason = self:Equip(player, data.classId)
		ClassResult:FireClient(player, { classId = data.classId, action = "Equip", ok = ok, reason = reason })
	end)

	UnlockClass.OnServerEvent:Connect(function(player: Player, data: any)
		if type(data) ~= "table" or type(data.classId) ~= "string" then
			return
		end
		local ok, reason = Loader.ShopService:Buy(player, data.classId)
		ClassResult:FireClient(player, { classId = data.classId, action = "Unlock", ok = ok, reason = reason })
	end)

	PlayerProfile.OnLoaded(function(player)
		local data = profileData(player)
		if data and type(data.OwnedClasses) == "table" and not data.OwnedClasses[DEFAULT_CLASS] then
			Loader.DataManager:SetValue(player, `OwnedClasses.{DEFAULT_CLASS}`, true)
		end
		self:SendSnapshot(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastEquip[player] = nil
	end)

	log:Debug("%d classes loaded", #classIds)
end

return ClassService
