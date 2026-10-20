--!strict
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local PlayerProfile = require("@game/ServerScriptService/Modules/Core/PlayerProfile")
local GameEvents = require("@game/ReplicatedStorage/Shared/GameEvents")
local WinStreakConfig = require("@game/ReplicatedStorage/Shared/Config/Progression/WinStreakConfig")
local GameModes = require("@game/ReplicatedStorage/Shared/Util/Match/GameModes")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local WinStreakBoard = Packet("WinStreakBoard")
local StreakSaveOffer = Packet("StreakSaveOffer")
local RequestWinStreaks = Packet("RequestWinStreaks")
local Notify = Packet("Notify")
local RestoreStreakWithMedals = Packet("RestoreStreakWithMedals")

local DAY_SECONDS = 86400

type Entry = { userId: number, name: string, streak: number }

local WinStreakService = {}

local log = Log.new("WinStreakService")
local store: OrderedDataStore? = nil
local storeRows: { Entry } = {}
-- Everyone who ever reaches the board lands here, so a long-lived server starts it over past this.
local NAME_CACHE_MAX = 500
local nameCache: { [number]: string } = {}
local nameCount = 0
local bestCache: { [Player]: number } = {}
local dirty: { [Player]: boolean } = {}
-- Each running match's players and the streak each brought in; a team match also waits for its winning side.
type Tracking = { players: { [Player]: number }, pending: GameEvents.RoundOutcome? }
local tracking: { [number]: Tracking } = {}

local function getUserName(userId: number): string
	local cached = nameCache[userId]
	if cached then
		return cached
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if not ok then
		log:Debug("name for %d failed: %s", userId, tostring(name))
	end
	local result = if ok and type(name) == "string" then name else `Player {userId}`
	if nameCount >= NAME_CACHE_MAX then
		table.clear(nameCache)
		nameCount = 0
	end
	nameCache[userId] = result
	nameCount += 1
	return result
end

local function readNumber(player: Player, path: string): number
	return tonumber(Loader.DataManager:GetValue(player, path)) or 0
end

local function saveBest(userId: number, best: number)
	local ordered = store
	if not ordered or userId <= 0 or best <= 0 then
		return
	end
	local ok, err = pcall(function()
		ordered:SetAsync(tostring(userId), math.floor(best))
	end)
	if not ok then
		log:Warn(
			"saving a best win streak to the ordered store failed: %s; the board keeps the old value",
			tostring(err)
		)
	end
end

local function flush(player: Player)
	if not dirty[player] then
		return
	end
	dirty[player] = nil
	saveBest(player.UserId, bestCache[player] or 0)
end

local function refresh()
	local ordered = store
	if not ordered then
		return
	end
	local ok, page = pcall(function()
		return ordered:GetSortedAsync(false, WinStreakConfig.BoardSize):GetCurrentPage()
	end)
	if not ok or type(page) ~= "table" then
		log:Info(
			"reading the win streak board failed: %s; keeping the last board until the next refresh",
			tostring(page)
		)
		return
	end
	local rows: { Entry } = {}
	for _, item in page do
		local userId = tonumber(item.key)
		local streak = tonumber(item.value)
		if userId and userId > 0 and streak and streak > 0 then
			table.insert(rows, { userId = userId, name = getUserName(userId), streak = streak })
		end
	end
	storeRows = rows
end

-- Live players are merged in so a fresh best shows before the next save and refresh land.
local function standings(): { Entry }
	local byUser: { [number]: Entry } = {}
	for _, row in storeRows do
		byUser[row.userId] = { userId = row.userId, name = row.name, streak = row.streak }
	end
	for player, best in bestCache do
		if player.UserId > 0 and best > 0 then
			local row = byUser[player.UserId]
			if row then
				row.streak = math.max(row.streak, best)
			else
				byUser[player.UserId] = { userId = player.UserId, name = player.Name, streak = best }
			end
		end
	end
	local list: { Entry } = {}
	for _, row in byUser do
		table.insert(list, row)
	end
	table.sort(list, function(a, b)
		if a.streak == b.streak then
			return a.userId < b.userId
		end
		return a.streak > b.streak
	end)
	while #list > WinStreakConfig.BoardSize do
		table.remove(list)
	end
	return list
end

function WinStreakService:SendBoard(player: Player)
	local rows = {}
	for rank, row in standings() do
		table.insert(rows, { rank = rank, userId = row.userId, name = row.name, streak = row.streak })
	end
	WinStreakBoard:FireClient(player, {
		rows = rows,
		mine = readNumber(player, "WinStreak"),
		best = readNumber(player, "BestWinStreak"),
	})
end

function WinStreakService:GetStreak(player: Player): number
	return readNumber(player, "WinStreak")
end

local function grantMilestone(player: Player, streak: number)
	for _, milestone in WinStreakConfig.Milestones do
		if milestone.Streak == streak and milestone.Medals > 0 then
			if Loader.InventoryService:AddMedals(player, milestone.Medals, "WinStreak") then
				local text = `{streak} win streak! +{milestone.Medals} Medals`
				Notify:FireClient(player, { text = text, kind = "success" })
			else
				log:Error("paying the %d win streak milestone (%d Medals) failed; not paid", streak, milestone.Medals)
			end
		end
	end
end

-- Milestones at or below `paidUpTo` were already paid on the way up, so a restored streak doesn't pay them again.
local function setStreak(player: Player, streak: number, paidUpTo: number?)
	if not Loader.DataManager:SetValue(player, "WinStreak", streak) then
		return
	end
	if streak > readNumber(player, "BestWinStreak") then
		Loader.DataManager:SetValue(player, "BestWinStreak", streak)
		bestCache[player] = streak
		dirty[player] = true
	end
	if streak > (paidUpTo or 0) then
		grantMilestone(player, streak)
	end
end

-- Streak Saves bought today; a count from an earlier day no longer counts.
local function savesToday(player: Player): number
	if readNumber(player, "StreakSavesDay") ~= os.time() // DAY_SECONDS then
		return 0
	end
	return readNumber(player, "StreakSavesToday")
end

-- The price step the next Streak Save costs, and its number (the last step repeats).
local function saveStep(player: Player): (WinStreakConfig.SaveStep, number)
	local steps = WinStreakConfig.Save.Steps
	local index = math.min(savesToday(player) + 1, #steps)
	return steps[index], index
end

-- Sends the open offer with today's prices, or closes it on the client when there is none.
local function sendOffer(player: Player)
	if not WinStreakService:CanRestore(player) then
		StreakSaveOffer:FireClient(player, { closed = true })
		return
	end
	local step, index = saveStep(player)
	StreakSaveOffer:FireClient(player, {
		streak = readNumber(player, "LostStreak"),
		expiresAt = readNumber(player, "LostStreakUntil"),
		medals = step.Medals,
		robux = step.Robux,
		step = index,
		steps = #WinStreakConfig.Save.Steps,
	})
end

local function offerSave(player: Player, lost: number)
	local save = WinStreakConfig.Save
	if lost < save.MinStreak then
		return
	end
	Loader.DataManager:SetValue(player, "LostStreak", lost)
	Loader.DataManager:SetValue(player, "LostStreakUntil", os.time() + save.Seconds)
	sendOffer(player)
end

local function settle(matchId: number, outcome: GameEvents.RoundOutcome, won: (Player) -> boolean)
	local entry = tracking[matchId]
	tracking[matchId] = nil
	if not entry then
		return
	end
	for player, previous in entry.players do
		if not player.Parent then
			continue
		end
		if outcome == "Abandoned" then
			Loader.DataManager:SetValue(player, "WinStreak", previous)
		elseif outcome == "Won" and won(player) then
			setStreak(player, previous + 1)
		else
			offerSave(player, previous)
		end
	end
end

local function onRoundStarted(matchId: number, players: { Player })
	local RoundService = Loader.RoundService
	-- Practice and custom games name no winner, so tracking them would cost every player their streak.
	if #players < 2 or RoundService:PracticeKind(matchId) ~= nil then
		return
	end
	local tracked: { [Player]: number } = {}
	tracking[matchId] = { players = tracked, pending = nil }
	for _, player in players do
		if RoundService:GetStatus(player) == "Alive" and PlayerProfile.IsLoaded(player) then
			tracked[player] = readNumber(player, "WinStreak")
			-- Zeroed now and restored on a win, so a player who disconnects mid-round is saved as a
			-- loss even though their profile is released before the round ends.
			Loader.DataManager:SetValue(player, "WinStreak", 0)
		end
	end
end

local function onRoundEnded(matchId: number, outcome: GameEvents.RoundOutcome, winner: Player?)
	local entry = tracking[matchId]
	if not entry then
		return
	end
	if GameModes.IsTeams(Loader.RoundService:GetMode(matchId)) then
		entry.pending = outcome
		return
	end
	settle(matchId, outcome, function(player)
		return player == winner
	end)
end

local function onTeamRoundEnded(matchId: number, winnerTeam: number?)
	local entry = tracking[matchId]
	if not entry then
		return
	end
	local RoundService = Loader.RoundService
	local outcome: GameEvents.RoundOutcome = entry.pending or (if winnerTeam then "Won" else "Draw")
	settle(matchId, outcome, function(player)
		return winnerTeam ~= nil
			and RoundService:GetTeam(player) == winnerTeam
			and RoundService:GetStatus(player, matchId) ~= "Left"
	end)
end

local function trackingOf(player: Player): Tracking?
	for _, entry in tracking do
		if entry.players[player] ~= nil then
			return entry
		end
	end
	return nil
end

function WinStreakService:CanRestore(player: Player): boolean
	return readNumber(player, "LostStreak") > 0 and os.time() <= readNumber(player, "LostStreakUntil")
end

-- What the next Streak Save costs this player today.
function WinStreakService:SaveStep(player: Player): WinStreakConfig.SaveStep
	return (saveStep(player))
end

-- A Streak Save: the lost streak comes back, plus any wins since, and the next save today costs a step more. Never
-- yields, so it is safe inside a receipt.
function WinStreakService:RestoreLost(player: Player): boolean
	if not self:CanRestore(player) then
		return false
	end
	local lost = readNumber(player, "LostStreak")
	local bought = savesToday(player) + 1
	Loader.DataManager:SetValue(player, "LostStreak", 0)
	Loader.DataManager:SetValue(player, "LostStreakUntil", 0)
	Loader.DataManager:SetValue(player, "StreakSavesDay", os.time() // DAY_SECONDS)
	Loader.DataManager:SetValue(player, "StreakSavesToday", bought)
	local entry = trackingOf(player)
	if entry then
		-- Mid-round the saved streak stays zeroed until settle writes it from what the player brought in, which
		-- would overwrite a restore written now, so the round carries the restored streak instead.
		entry.players[player] += lost
	else
		setStreak(player, lost + readNumber(player, "WinStreak"), lost)
	end
	sendOffer(player)
	return true
end

-- Admin testing: pretends a `lost` streak just ended and opens the offer; `resetPrices` puts today's price back to
-- the first step.
function WinStreakService:SimulateLoss(player: Player, lost: number, resetPrices: boolean?)
	if resetPrices then
		Loader.DataManager:SetValue(player, "StreakSavesToday", 0)
	end
	offerSave(player, math.max(lost, WinStreakConfig.Save.MinStreak))
end

-- Today's Medal price: taken only once the save is sure, and given back if the restore still fails.
local function restoreWithMedals(player: Player)
	if player:GetAttribute("DataLoaded") ~= true or not WinStreakService:CanRestore(player) then
		Notify:FireClient(player, { text = "There is no streak to save.", kind = "error" })
		return
	end
	local step = saveStep(player)
	if not Loader.CurrencyService:Spend(player, "Medals", step.Medals, "StreakSave") then
		Notify:FireClient(player, { text = "Not enough Medals", kind = "error" })
		return
	end
	if not WinStreakService:RestoreLost(player) then
		if not Loader.CurrencyService:Grant(player, "Medals", step.Medals, "StreakSaveRefund") then
			log:Error("refunding %d Medals for a failed streak save failed; the Medals are lost", step.Medals)
		end
		Notify:FireClient(player, { text = "The streak couldn't be saved, Medals refunded.", kind = "error" })
		return
	end
	Notify:FireClient(player, { text = "Streak saved!", kind = "success" })
end

function WinStreakService:Init() end

function WinStreakService:Start()
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(WinStreakConfig.StoreName, WinStreakConfig.StoreScope)
	end)
	if ok then
		store = result
	else
		log:Warn(
			"GetOrderedDataStore for win streaks failed: %s; the streak board is off on this server",
			tostring(result)
		)
	end

	PacketGuard.connect(RequestWinStreaks, "RequestWinStreaks", 1, function(player)
		self:SendBoard(player)
	end)
	-- An action, so it is never guard-dropped: restoreWithMedals checks the offer, price and balance itself.
	RestoreStreakWithMedals.OnServerEvent:Connect(restoreWithMedals)

	GameEvents.RoundStarted:Connect(onRoundStarted)
	GameEvents.RoundEnded:Connect(onRoundEnded)
	GameEvents.TeamRoundEnded:Connect(onTeamRoundEnded)

	PlayerProfile.OnLoaded(function(player)
		local best = readNumber(player, "BestWinStreak")
		if best > 0 then
			bestCache[player] = best
			dirty[player] = true
		end
		-- An offer still running when the player arrives (back from a match server) is shown again here.
		if self:CanRestore(player) then
			sendOffer(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		for _, entry in tracking do
			entry.players[player] = nil
		end
		task.spawn(function()
			flush(player)
			bestCache[player] = nil
		end)
	end)

	game:BindToClose(function()
		for player in dirty do
			flush(player)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(WinStreakConfig.SaveSeconds)
			for player in dirty do
				task.spawn(flush, player)
			end
		end
	end)

	task.spawn(function()
		while true do
			refresh()
			task.wait(WinStreakConfig.RefreshSeconds)
		end
	end)
end

return WinStreakService
