--!strict
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Format = require("@game/ReplicatedStorage/Shared/Util/Ui/Format")
local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local PacketGuard = require("@game/ServerScriptService/Modules/Core/PacketGuard")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local LeaderboardSnapshot = Packet("LeaderboardSnapshot")
local RequestLeaderboard = Packet("RequestLeaderboard")

local SAVE_INTERVAL = 60
-- Ordered-store reads are budgeted at 5 + 2 x players a minute; four boards every 90 s stays well inside it.
local RENDER_INTERVAL = 90
local MAX_DISPLAYED = 25
local BOARDS_FOLDER = "Leaderboards"
-- The lobby leaderboard panel's tabs and the board behind each (the win streak tab is WinStreakService's).
local PANEL_BOARDS = { Wins = "Wins", Kills = "Kills", Medals = "Currency" }
local PANEL_TOP = GameConfig.Leaderboards.TopCount

-- Just above Roblox's default of 10, and enforced at runtime so a re-authored board can't
-- make the donate prompt follow players around again.
local DONATE_PROMPT_DISTANCE = 12

local BOARDS = {
	-- Keyed by the board's name in workspace.Leaderboards; it ranks lifetime Medals since the Coins merge.
	Currency = { ProfilePath = "TotalMedals", StoreScope = "TotalMedals_v1", Format = "short" },
	Playtime = { ProfilePath = "Playtime", StoreScope = "Playtime_v1", Format = "time" },
	Wins = { ProfilePath = "Stats.Wins", StoreScope = "Wins_v1", Format = "short" },
	Kills = { ProfilePath = "Stats.Kills", StoreScope = "Kills_v1", Format = "short" },
}

local LeaderboardService = {}

local log = Log.new("LeaderboardService")
local DataManager
local dataStores: { [string]: any } = {}
local boardCache: { [string]: { list: Instance, templates: { [number]: Instance }, default: Instance } } = {}
-- Skips the destroy+clone of every row when standings are unchanged; each rebuilt row
-- re-replicates to every client.
local lastRenderSig: { [string]: string } = {}
-- The ordered-store page per board, read at most every RENDER_INTERVAL and shared by the world board and the panel.
local storePages: { [string]: { at: number, rows: { { UserId: number, Value: number } } } } = {}
-- The value last written per "board:userId", so an unchanged stat is not written again.
local lastSaved: { [string]: number } = {}
-- Panel standings per board, rebuilt at most every RefreshSeconds: each rebuild is an ordered-store read.
local snapshots: { [string]: { at: number, rows: { { [string]: any } } } } = {}
-- Boards being fetched now: requests on a cold cache wait for the one fetch instead of each starting their own.
local fetching: { [string]: { thread } } = {}

local function dataReady(player: Player): boolean
	return player ~= nil and player.Parent ~= nil and player:GetAttribute("DataLoaded") == true
end

local function formatValue(kind: string, value: number): string
	if kind == "time" then
		local h = math.floor(value / 3600)
		local m = math.floor(value / 60) % 60
		if h > 0 then return ("%dh %dm"):format(h, m) end
		return ("%dm"):format(m)
	end
	return Format.Short(value)
end

function LeaderboardService:_getStore(boardName: string)
	local existing = dataStores[boardName]
	if existing then return existing end
	local cfg = BOARDS[boardName]
	if not cfg then return nil end
	local ok, store = pcall(function()
		return DataStoreService:GetOrderedDataStore("Leaderboard", cfg.StoreScope)
	end)
	if ok and store then
		dataStores[boardName] = store
		return store
	end
	log:WarnOnce(`store:{boardName}`, "ordered store for %s unavailable: %s", boardName, tostring(store))
	return nil
end

function LeaderboardService:_savePlayerStat(player: Player, boardName: string)
	if player.UserId <= 0 or not dataReady(player) then return end
	DataManager = DataManager or Loader.DataManager
	if not DataManager then return end
	local cfg = BOARDS[boardName]
	local value = DataManager:GetValue(player, cfg.ProfilePath)
	if type(value) ~= "number" or value <= 0 then return end
	local key = `{boardName}:{player.UserId}`
	if lastSaved[key] == math.floor(value) then return end
	local store = self:_getStore(boardName)
	if not store then return end
	local ok, err = pcall(function() store:SetAsync(player.UserId, math.floor(value)) end)
	if not ok then
		log:WarnOnce(`save:{boardName}`, "saving %s failed (further failures are not logged): %s", boardName, tostring(err))
	end
	-- The leaving save is the last one, so its entry goes with the player.
	lastSaved[key] = if ok and player.Parent then math.floor(value) else nil
end

function LeaderboardService:_saveAll()
	for _, player in ipairs(Players:GetPlayers()) do
		for boardName in pairs(BOARDS) do
			task.spawn(function() self:_savePlayerStat(player, boardName) end)
		end
	end
end

-- Fills in for the ordered store when it is empty or unreachable (Studio without API
-- access, a new game, the gap before the first save), and is fresher than it.
function LeaderboardService:_liveStandings(boardName: string)
	local cfg = BOARDS[boardName]
	if not cfg then return {} end
	DataManager = DataManager or Loader.DataManager
	if not DataManager then return {} end

	local out = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if player.UserId > 0 and dataReady(player) then
			local ok, value = pcall(function() return DataManager:GetValue(player, cfg.ProfilePath) end)
			if ok and type(value) == "number" and value > 0 then
				table.insert(out, { UserId = player.UserId, Value = math.floor(value) })
			end
		end
	end
	return out
end

function LeaderboardService:_storePage(boardName: string): { { UserId: number, Value: number } }
	local cached = storePages[boardName]
	if cached and os.clock() - cached.at < RENDER_INTERVAL then
		return cached.rows
	end
	local rows = {}
	local store = self:_getStore(boardName)
	if store then
		local ok, pages = pcall(function() return store:GetSortedAsync(false, math.max(MAX_DISPLAYED, PANEL_TOP)) end)
		if not ok then
			log:WarnOnce(`read:{boardName}`, "reading %s failed (further failures are not logged): %s", boardName, tostring(pages))
		end
		if ok and pages then
			local okPage, page = pcall(function() return pages:GetCurrentPage() end)
			if okPage and page then
				for _, entry in ipairs(page) do
					local userId = tonumber(entry.key)
					if userId and userId > 0 and type(entry.value) == "number" and entry.value > 0 then
						table.insert(rows, { UserId = userId, Value = entry.value })
					end
				end
			end
		end
	end
	storePages[boardName] = { at = os.clock(), rows = rows }
	return rows
end

function LeaderboardService:GetTop(boardName: string, n: number?)
	local cfg = BOARDS[boardName]
	if not cfg then return {} end
	local count = math.clamp(n or MAX_DISPLAYED, 1, math.max(MAX_DISPLAYED, PANEL_TOP))

	local results = {}
	for _, row in self:_storePage(boardName) do
		table.insert(results, table.clone(row))
	end

	local index = {}
	for i, e in ipairs(results) do index[e.UserId] = i end
	for _, live in ipairs(self:_liveStandings(boardName)) do
		local at = index[live.UserId]
		if at then
			results[at].Value = math.max(results[at].Value, live.Value)
		else
			table.insert(results, live)
			index[live.UserId] = #results
		end
	end

	table.sort(results, function(a, b)
		if a.Value == b.Value then return a.UserId < b.UserId end
		return a.Value > b.Value
	end)
	while #results > count do
		table.remove(results)
	end
	return results
end

-- Every player who ever reaches a board lands in these caches, so a long-lived server starts them over past this.
local USER_CACHE_MAX = 500

local nameCache: { [number]: string } = {}
local nameCount = 0
local function getUserName(userId: number): string
	if nameCache[userId] then return nameCache[userId] end
	local ok, name = pcall(function() return Players:GetNameFromUserIdAsync(userId) end)
	if not ok then
		log:Debug("name for %d failed: %s", userId, tostring(name))
	end
	local result = (ok and name) or ("Player " .. userId)
	if nameCount >= USER_CACHE_MAX then
		table.clear(nameCache)
		nameCount = 0
	end
	nameCache[userId] = result
	nameCount += 1
	return result
end

-- GetUserThumbnailAsync yields and is rate limited, so the render loop must not call it per row.
local iconCache: { [number]: string } = {}
local iconCount = 0
local function setIcon(iconFrame: Instance?, userId: number)
	if not iconFrame then return end
	local img = iconFrame:FindFirstChildWhichIsA("ImageLabel")
	if not img then return end
	local cached = iconCache[userId]
	if cached then
		img.Image = cached
		return
	end
	local ok, content, isReady = pcall(function()
		return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
	end)
	if ok and content then
		img.Image = content
		-- Only cache once Roblox reports the thumbnail is ready; otherwise retry next render.
		if isReady ~= false then
			if iconCount >= USER_CACHE_MAX then
				table.clear(iconCache)
				iconCount = 0
			end
			iconCache[userId] = content
			iconCount += 1
		end
	end
end

local function buildBoardCache(board: Instance)
	local gui = board:FindFirstChild("Leaderboard", true)
	local list = gui and gui:FindFirstChild("PlayerList")
	if not list then return nil end

	local templates = {}
	local default
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("Frame") then
			if child.Name == "FirstPlayerTemplate" then templates[1] = child
			elseif child.Name == "SecondPlayerTemplate" then templates[2] = child
			elseif child.Name == "ThirdPlayerTemplate" then templates[3] = child
			elseif child.Name == "PlayerTemplate" and not default then default = child end
		end
	end
	if not default then return nil end

	for _, tmpl in pairs(templates) do tmpl.Parent = nil end
	default.Parent = nil
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("Frame") then child:Destroy() end
	end

	return { list = list, templates = templates, default = default }
end

function LeaderboardService:_cacheBoard(boardName: string)
	if boardCache[boardName] then return boardCache[boardName] end

	local folder = workspace:FindFirstChild(BOARDS_FOLDER)
	local board = folder and folder:FindFirstChild(boardName)
	local cache = board and buildBoardCache(board)
	if not cache then
		if folder then
			log:WarnOnce(`board:{boardName}`, "%s.%s is missing or has no Leaderboard.PlayerList.PlayerTemplate", BOARDS_FOLDER, boardName)
		end
		return nil
	end

	local caches = { cache }
	boardCache[boardName] = caches
	return caches
end

function LeaderboardService:_renderBoard(boardName: string)
	local cfg = BOARDS[boardName]
	local caches = self:_cacheBoard(boardName)
	if not caches then return end

	local top = self:GetTop(boardName, MAX_DISPLAYED)

	local parts = table.create(#top)
	for i, e in ipairs(top) do
		parts[i] = e.UserId .. ":" .. e.Value
	end
	local sig = table.concat(parts, "|")
	if lastRenderSig[boardName] == sig then return end

	for _, cache in ipairs(caches) do
		for _, child in ipairs(cache.list:GetChildren()) do
			if child:IsA("Frame") and child.Name == "Row" then child:Destroy() end
		end

		for rank, entry in ipairs(top) do
			local tmpl = cache.templates[rank] or cache.default
			local row = tmpl:Clone()
			row.Name = "Row"
			row.LayoutOrder = rank
			row.Visible = true

			-- Older templates have no rank field, so the rank goes into the name instead.
			local rankLabel = row:FindFirstChild("PlayerPosition", true)
			local hasRankField = rankLabel ~= nil and rankLabel:IsA("TextLabel")
			if hasRankField then
				(rankLabel :: TextLabel).Text = "#" .. rank
			end
			local nameLabel = row:FindFirstChild("PlayerName", true)
			if nameLabel and nameLabel:IsA("TextLabel") then
				nameLabel.Text = hasRankField and getUserName(entry.UserId)
					or ("#" .. rank .. "  " .. getUserName(entry.UserId))
			end
			local valueLabel = row:FindFirstChild("Value", true)
			if valueLabel and valueLabel:IsA("TextLabel") then
				valueLabel.Text = formatValue(cfg.Format, entry.Value)
			end
			setIcon(row:FindFirstChild("PlayerIcon", true), entry.UserId)

			row.Parent = cache.list
		end
	end

	-- Committed only after a full successful render, so a mid-render error (caught by
	-- the pcall in _renderAll) retries next tick instead of leaving a half-built board.
	lastRenderSig[boardName] = sig
end

function LeaderboardService:_snapshot(boardName: string): { { [string]: any } }
	local cached = snapshots[boardName]
	if cached and os.clock() - cached.at < GameConfig.Leaderboards.RefreshSeconds then
		return cached.rows
	end
	local waiting = fetching[boardName]
	if waiting then
		table.insert(waiting, coroutine.running())
		coroutine.yield()
		local fresh = snapshots[boardName]
		return if fresh then fresh.rows else {}
	end
	fetching[boardName] = {}
	local rows = {}
	local ok, err = pcall(function()
		for rank, entry in ipairs(self:GetTop(boardName, PANEL_TOP)) do
			local name = getUserName(entry.UserId)
			table.insert(rows, { rank = rank, userId = entry.UserId, name = name, value = entry.Value })
		end
	end)
	if ok then
		snapshots[boardName] = { at = os.clock(), rows = rows }
	else
		log:Error(
			"building the %s panel snapshot threw: %s; sending what was built, the next request retries",
			boardName,
			tostring(err)
		)
	end
	local waiters = fetching[boardName]
	fetching[boardName] = nil
	for _, thread in waiters do
		task.spawn(thread)
	end
	return rows
end

-- One tab of the lobby panel: the top players, and the asker's own value and rank (nil when outside the top).
function LeaderboardService:SendPanel(player: Player, category: string)
	local boardName = PANEL_BOARDS[category]
	local cfg = boardName and BOARDS[boardName]
	if not boardName or not cfg then
		return
	end
	local rows = self:_snapshot(boardName)
	DataManager = DataManager or Loader.DataManager
	local mine = if DataManager and dataReady(player) then DataManager:GetValue(player, cfg.ProfilePath) else nil
	local myRank = nil
	for _, row in rows do
		if row.userId == player.UserId then
			myRank = row.rank
			break
		end
	end
	LeaderboardSnapshot:FireClient(player, {
		category = category,
		rows = rows,
		me = { value = if type(mine) == "number" then math.floor(mine) else 0, rank = myRank },
	})
end

function LeaderboardService:_renderAll()
	for boardName in pairs(BOARDS) do
		task.spawn(function()
			local ok, err = pcall(function() self:_renderBoard(boardName) end)
			if not ok then log:Error("rendering board %s threw: %s; retried next tick", boardName, tostring(err)) end
		end)
	end
end

function LeaderboardService:_normalizeDonatePrompts(): number
	local n = 0
	local folder = workspace:FindFirstChild(BOARDS_FOLDER)
	if not folder then return n end
	for _, d in ipairs(folder:GetDescendants()) do
		if d:IsA("ProximityPrompt") and d.MaxActivationDistance > DONATE_PROMPT_DISTANCE then
			d.MaxActivationDistance = DONATE_PROMPT_DISTANCE
			n += 1
		end
	end
	return n
end

function LeaderboardService:Init()
	DataManager = Loader.DataManager
end

function LeaderboardService:Start()
	for boardName in pairs(BOARDS) do
		self:_getStore(boardName)
	end

	-- The world streams in, so run once now and again once it has settled.
	task.spawn(function()
		self:_normalizeDonatePrompts()
		task.wait(10)
		self:_normalizeDonatePrompts()
	end)

	task.spawn(function()
		while true do
			task.wait(SAVE_INTERVAL)
			self:_saveAll()
		end
	end)

	task.spawn(function()
		task.wait(3)
		while true do
			self:_renderAll()
			task.wait(RENDER_INTERVAL)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		for boardName in pairs(BOARDS) do
			task.spawn(function() self:_savePlayerStat(player, boardName) end)
		end
	end)

	local function onReady(player: Player)
		if not player:GetAttribute("DataLoaded") then
			player:GetAttributeChangedSignal("DataLoaded"):Wait()
		end
		if not player.Parent then return end
		task.wait(5)
		for boardName in pairs(BOARDS) do
			task.spawn(function() self:_savePlayerStat(player, boardName) end)
		end
	end
	-- The panel asks for every tab at once (`categories`) so switching tabs never waits on the server.
	PacketGuard.connect(RequestLeaderboard, "RequestLeaderboard", 0.2, function(player: Player, data: any)
		if type(data) ~= "table" then
			return
		end
		local asked = if type(data.categories) == "table" then data.categories else { data.category }
		local sent: { [string]: boolean } = {}
		for _, category in asked do
			if type(category) == "string" and PANEL_BOARDS[category] and not sent[category] then
				sent[category] = true
				task.spawn(self.SendPanel, self, player, category)
			end
		end
	end)

	Players.PlayerAdded:Connect(function(player) task.spawn(onReady, player) end)
	for _, player in ipairs(Players:GetPlayers()) do task.spawn(onReady, player) end
end

return LeaderboardService
