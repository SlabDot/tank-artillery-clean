--!strict
local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local RandomItemPolicy = require("@game/ServerScriptService/Modules/Economy/RandomItemPolicy")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local SupplyDropConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/SupplyDropConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local SAVE_KEY = "SupplyDrop"
-- What the HUD reads (SupplyDropController); prizes are a comma-joined list of item ids.
local ATTRIBUTES = {
	prizes = "SupplyPrizes",
	earned = "SupplyEarned",
	opened = "SupplyOpened",
	points = "SupplyPoints",
	goal = "SupplyGoal",
	lockedUntil = "SupplyLockedUntil",
	-- Set once on load when the drop moved since the lobby last showed it (a match on another server paid in), so
	-- the HUD can animate the gain from there.
	fromEarned = "SupplyFromEarned",
	fromPoints = "SupplyFromPoints",
}

type State = {
	Prizes: { string },
	Earned: number,
	Opened: number,
	Points: number,
	LockedUntil: number,
	-- Where the drop stood the last time this player's profile loaded.
	ShownEarned: number,
	ShownPoints: number,
}

local SupplyDropService = {}

local log = Log.new("SupplyDropService")

local function setSize(): number
	return #SupplyDropConfig.Costs
end

local function pick(rolls: { SupplyDropConfig.Roll }): string
	local total = 0
	for _, entry in rolls do
		total += entry.weight
	end
	local roll = math.random() * total
	for _, entry in rolls do
		roll -= entry.weight
		if roll <= 0 then
			return entry.id
		end
	end
	return rolls[1].id
end

local function newSet(): ({ string }, number)
	local prizes = {}
	for slot = 1, setSize() do
		table.insert(prizes, pick(SupplyDropConfig.Prizes[slot] or SupplyDropConfig.Prizes[1]))
	end
	return prizes, SupplyDropConfig.Costs[1] * SupplyDropConfig.HeadStart
end

-- Turns full bars into earned prizes. Every change to the points runs it: a new set starting on points banked from
-- the last showed a full bar (20 / 20) that nothing could claim until the next match added more.
local function settle(state: State)
	local size = setSize()
	while state.Earned < size and state.Points >= SupplyDropConfig.Costs[state.Earned + 1] do
		state.Points -= SupplyDropConfig.Costs[state.Earned + 1]
		state.Earned += 1
	end
	if state.Earned >= size then
		state.Points = math.min(state.Points, SupplyDropConfig.Costs[1])
	end
end

local function read(player: Player): State
	local saved = Loader.DataManager:GetValue(player, SAVE_KEY)
	local raw: any = if type(saved) == "table" then saved else {}
	local size = setSize()
	local points = tonumber(raw.Points) or 0
	local state: State = {
		Prizes = {},
		Earned = math.clamp(math.floor(tonumber(raw.Earned) or 0), 0, size),
		Opened = math.clamp(math.floor(tonumber(raw.Opened) or 0), 0, size),
		Points = if points == points then math.max(0, points) else 0,
		LockedUntil = tonumber(raw.LockedUntil) or 0,
		ShownEarned = 0,
		ShownPoints = 0,
	}
	state.ShownEarned = tonumber(raw.ShownEarned) or state.Earned
	state.ShownPoints = tonumber(raw.ShownPoints) or state.Points
	if type(raw.Prizes) == "table" then
		for _, id in raw.Prizes do
			-- An id dropped from CrateConfig since it was rolled would jam the set, so the set is rolled again.
			if type(id) == "string" and CrateConfig.Items[id] then
				table.insert(state.Prizes, id)
			end
		end
	end
	if #state.Prizes ~= size then
		state.Prizes, state.Points = newSet()
		state.Earned, state.Opened = 0, 0
	end
	settle(state)
	state.Opened = math.min(state.Opened, state.Earned)
	if state.LockedUntil <= os.time() then
		state.LockedUntil = 0
	end
	return state
end

local function publish(player: Player, state: State)
	local goal = SupplyDropConfig.Costs[state.Earned + 1]
	player:SetAttribute(ATTRIBUTES.prizes, table.concat(state.Prizes, ","))
	player:SetAttribute(ATTRIBUTES.earned, state.Earned)
	player:SetAttribute(ATTRIBUTES.opened, state.Opened)
	player:SetAttribute(ATTRIBUTES.points, math.floor(state.Points))
	player:SetAttribute(ATTRIBUTES.goal, goal or 0)
	player:SetAttribute(ATTRIBUTES.lockedUntil, state.LockedUntil)
end

local function write(player: Player, state: State)
	Loader.DataManager:SetValue(player, SAVE_KEY, {
		Prizes = table.clone(state.Prizes),
		Earned = state.Earned,
		Opened = state.Opened,
		Points = state.Points,
		LockedUntil = state.LockedUntil,
		ShownEarned = state.ShownEarned,
		ShownPoints = state.ShownPoints,
	})
	publish(player, state)
end

-- Fills the bar; a full bar earns the next prize. With every prize of the set earned, play banks up to one first
-- prize's worth toward the next set.
function SupplyDropService:AddPoints(player: Player, points: number)
	-- Written as "not >" so a NaN is refused too: saved once, it would stall the bar for good.
	if not (points > 0) or not PlayerProfile.IsLoaded(player) then
		if points ~= points then
			log:Error("AddPoints got NaN supply points; ignored")
		end
		return
	end
	local state = read(player)
	state.Points += points
	settle(state)
	write(player, state)
end

-- The lobby guide's prize (FirstMatchService): it becomes the next one to open, filled and unlocked, so the guide
-- can have the player CLAIM it here. A prize already waiting stays, one place further back; the same prize already
-- next is left as it is. False when every prize is already filled.
function SupplyDropService:GuidePrize(player: Player, itemId: string): boolean
	if not PlayerProfile.IsLoaded(player) or not CrateConfig.Items[itemId] then
		return false
	end
	local state = read(player)
	local slot = state.Opened + 1
	if state.Prizes[slot] == itemId and state.Earned >= slot and state.LockedUntil == 0 then
		return true
	end
	if state.Earned >= setSize() then
		return false
	end
	if state.Earned >= slot then
		table.insert(state.Prizes, slot, itemId)
		table.remove(state.Prizes)
		state.Earned = math.min(state.Earned + 1, setSize())
	else
		state.Prizes[slot] = itemId
		state.Earned = slot
	end
	if state.Earned >= setSize() then
		state.Points = math.min(state.Points, SupplyDropConfig.Costs[1])
	end
	state.LockedUntil = 0
	write(player, state)
	return true
end

function SupplyDropService:IsLocked(player: Player): boolean
	return PlayerProfile.IsLoaded(player) and read(player).LockedUntil > 0
end

-- Paying to open prize crates sooner is a paid random item, so accounts that can't buy those can't skip.
function SupplyDropService:CanSkip(player: Player): boolean
	if not PlayerProfile.IsLoaded(player) or not RandomItemPolicy.IsAllowed(player) then
		return false
	end
	local state = read(player)
	return state.LockedUntil > 0 and state.Earned > state.Opened
end

-- Ends the recharge (the skip product); false when there was nothing locked to open. Runs inside a receipt, so the
-- policy is read from the cache (an account not looked up yet counts as restricted).
function SupplyDropService:Skip(player: Player): boolean
	if not PlayerProfile.IsLoaded(player) then
		return false
	end
	if not RandomItemPolicy.Cached(player) then
		log:Warn("Supply Drop skip bought by an account without paid random items allowed; refused")
		return false
	end
	local state = read(player)
	if state.LockedUntil <= 0 or state.Earned <= state.Opened then
		return false
	end
	state.LockedUntil = 0
	write(player, state)
	log:Info("%s skipped the recharge", player.Name)
	return true
end

-- Opens the next earned prize; opening the set's last one rolls the next set and starts the recharge.
function SupplyDropService:Claim(player: Player): (boolean, string?)
	if not PlayerProfile.IsLoaded(player) then
		return false, "Loading"
	end
	local state = read(player)
	if state.LockedUntil > 0 then
		return false, "Recharging"
	end
	if state.Opened >= state.Earned then
		return false, "NotReady"
	end
	local before = read(player)
	local itemId = state.Prizes[state.Opened + 1]
	state.Opened += 1
	if state.Opened >= setSize() then
		local banked = state.Points
		state.Prizes, state.Points = newSet()
		state.Points = math.max(state.Points, banked)
		state.Earned, state.Opened = 0, 0
		state.LockedUntil = os.time() + SupplyDropConfig.RechargeSeconds
		settle(state)
	end
	write(player, state)
	if not Loader.InventoryService:AddItem(player, itemId, 1) then
		log:Error("giving supply prize %s failed; the drop is rolled back", tostring(itemId))
		write(player, before)
		return false, "Failed"
	end
	log:Info("%s opened a supply %s", player.Name, itemId)
	-- The prize is already in the inventory; if it can't be opened here it stays there to open later.
	local opened, reason = Loader.CrateService:OpenItem(player, itemId, 1)
	if not opened then
		log:Warn("supply prize %s did not open: %s; it stays in the inventory to open later", itemId, tostring(reason))
	end
	return true
end

-- Admin /supply: moves the drop to any state to check the HUD. Returns the reply text, or nil and an error.
function SupplyDropService:Admin(player: Player, action: string, value: number?): (string?, string?)
	if not PlayerProfile.IsLoaded(player) then
		return nil, "Profile not loaded"
	end
	local state = read(player)
	local size = setSize()
	if action == "add" then
		self:AddPoints(player, value or 5)
		state = read(player)
	elseif action == "match" then
		-- What a lobby join after a match elsewhere looks like: the gain replays from where the drop stands now.
		player:SetAttribute(ATTRIBUTES.fromEarned, nil)
		player:SetAttribute(ATTRIBUTES.fromPoints, nil)
		player:SetAttribute(ATTRIBUTES.fromEarned, state.Earned)
		player:SetAttribute(ATTRIBUTES.fromPoints, math.floor(state.Points))
		self:AddPoints(player, value or 12)
		state = read(player)
	elseif action == "fill" then
		if state.Earned >= size then
			return nil, "Every prize is already filled"
		end
		self:AddPoints(player, SupplyDropConfig.Costs[state.Earned + 1] - state.Points)
		state = read(player)
	elseif action == "all" then
		state.Earned, state.Points = size, 0
		write(player, state)
	elseif action == "lock" then
		state.LockedUntil = os.time() + math.floor(value or SupplyDropConfig.RechargeSeconds)
		write(player, state)
	elseif action == "unlock" then
		state.LockedUntil = 0
		write(player, state)
	elseif action == "reroll" then
		state.Prizes = newSet()
		write(player, state)
	elseif action == "reset" then
		state.Prizes, state.Points = newSet()
		state.Earned, state.Opened, state.LockedUntil = 0, 0, 0
		write(player, state)
	elseif action ~= "" then
		return nil, "Usage: /supply [add n|match n|fill|all|lock [seconds]|unlock|reroll|reset]"
	end
	local locked = if state.LockedUntil > 0 then ` locked {state.LockedUntil - os.time()}s` else ""
	return `Supply {table.concat(state.Prizes, ", ")}: earned {state.Earned}, opened {state.Opened}, `
		.. `{math.floor(state.Points)}/{SupplyDropConfig.Costs[state.Earned + 1] or 0}{locked}`
end

-- Boosted Medals count only BoostShare of their extra, so a boost speeds the bar up a little, not double.
local function pointsFor(player: Player, medals: number): number
	local RewardService = Loader.RewardService
	local multiplier = if RewardService then math.max(1, RewardService:MedalMultiplier(player)) else 1
	local base = medals / multiplier
	-- Boosts are bought with Robux, so where paid random items are restricted they never bring a prize sooner.
	if not RandomItemPolicy.Cached(player) then
		return base
	end
	return base + (medals - base) * SupplyDropConfig.BoostShare
end

function SupplyDropService:Init() end

function SupplyDropService:Start()
	for slot, prizes in SupplyDropConfig.Prizes do
		for _, prize in prizes do
			if not CrateConfig.Items[prize.id] then
				log:Error("Prizes[%d] names unknown item %s", slot, prize.id)
			end
		end
	end
	PlayerProfile.OnLoaded(function(player: Player)
		local state = read(player)
		local gained = state.Earned > state.ShownEarned
			or (state.Earned == state.ShownEarned and state.Points > state.ShownPoints)
		if gained then
			player:SetAttribute(ATTRIBUTES.fromEarned, state.ShownEarned)
			player:SetAttribute(ATTRIBUTES.fromPoints, math.floor(state.ShownPoints))
		end
		state.ShownEarned, state.ShownPoints = state.Earned, state.Points
		write(player, state)
	end)
	GameEvents.CurrencyEarned:Connect(function(player: Player, amount: number, source: string)
		if source == SupplyDropConfig.Source then
			self:AddPoints(player, pointsFor(player, amount))
		end
	end)
end

return SupplyDropService
