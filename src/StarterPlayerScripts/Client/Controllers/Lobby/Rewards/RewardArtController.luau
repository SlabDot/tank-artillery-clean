--!strict
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local StickerConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/StickerConfig")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")

local CrateResult = Packet("CrateResult")

local BATCH_SIZE = 12
local BATCH_GAP = 0.2
-- The engine drops a preloaded texture that nothing on screen draws (ContentProvider docs; DevForum 4039525), so
-- art that must show the instant a reveal opens is kept drawn by an invisible label. Each 512px icon holds about
-- 1.3 MB of texture memory, so phones keep only the first few.
local RESIDENT_LIMIT = 64
local PHONE_RESIDENT_LIMIT = 16
-- A crate result keeps every icon its reel or cards can show drawn this long after the last result. A phone keeps
-- only what was won plus a few of the reel's icons: the reveal's drop-and-tap intro is time enough to load the rest
-- from disk, and a whole reel at once is tens of MB on a low-end phone.
local HOLD_SECONDS = 30
local PHONE_HOLD_EXTRA = 6
local KEEP_TRANSPARENCY = 0.99
local CACHE_GUI = "RewardArtCache"
local CACHE_DISPLAY_ORDER = -1000
local REVEAL_GUI = "LobbyReveal"
local WHEEL_ITEMS = { "WheelSpin", "LuckyWheel" }
-- Panels whose art is fetched to the disk cache before their first open, roughly in the order players open them.
local PANEL_GUIS = {
	"LobbyShop",
	"LobbyWeapons",
	"LobbyInventory",
	"LobbyLevelRewards",
	"LobbyDupePick",
	"LobbyTimeRewards",
	"LobbyQuests",
	"LobbyCollection",
	"LobbyMastery",
	"LobbyStarterPack",
	"LobbyVip",
	"StreakSave",
	"LobbyWinStreaks",
	"LobbyCampaign",
	"QueueGameModes",
	"LobbyStats",
	"LobbySettings",
}

type Collector = { ids: { string }, seen: { [string]: boolean } }

local log = Log.new("RewardArtController")

local RewardArtController = {}

local janitor = Janitor.new()
local held = Janitor.new()
local cache: ScreenGui? = nil
local drawn: { [string]: boolean } = {}
local holdToken = 0
local onPhone = false

local function collector(): Collector
	return { ids = {}, seen = {} }
end

local function add(list: Collector, value: any, source: string)
	if type(value) ~= "string" then
		return
	end
	-- A sheet icon loads its whole sheet, once for every icon on it.
	value = IconArt.Image(value)
	if list.seen[value] then
		return
	end
	local id = string.match(value, "^rbxassetid://(%d+)$") or string.match(value, "asset/%?id=(%d+)$")
	if not id or id == "0" then
		if string.find(value, "rbxassetid", 1, true) then
			log:WarnOnce(value, "malformed image id %q in %s", value, source)
		end
		return
	end
	list.seen[value] = true
	table.insert(list.ids, value)
end

local function addGroup(list: Collector, group: { [string]: string }, source: string)
	for _, id in group do
		add(list, id, source)
	end
end

local function addStickers(list: Collector)
	for _, sticker in StickerConfig.List do
		add(list, sticker.image, "StickerConfig")
	end
end

local function playerGui(): PlayerGui?
	return Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
end

local function addGui(list: Collector, name: string, attributesOnly: boolean?)
	local parent = playerGui()
	local gui = parent and parent:FindFirstChild(name)
	if not gui then
		log:Debug("no %s to warm", name)
		return
	end
	for _, item in gui:GetDescendants() do
		for _, value in item:GetAttributes() do
			add(list, value, name)
		end
		if attributesOnly then
			continue
		end
		if item:IsA("ImageButton") then
			add(list, item.Image, name)
			add(list, item.HoverImage, name)
			add(list, item.PressedImage, name)
		elseif item:IsA("ImageLabel") then
			add(list, item.Image, name)
		end
	end
	for _, value in gui:GetAttributes() do
		add(list, value, name)
	end
end

local function addWheels(list: Collector)
	for _, itemId in WHEEL_ITEMS do
		local item = CrateConfig.Items[itemId]
		local drops = item and item.drops
		if not drops then
			continue
		end
		for _, drop in drops do
			if drop.kind == "Weapon" or drop.kind == "WeaponXp" then
				add(list, ImagesConfig.Weapon(drop.id), "wheel")
			elseif drop.kind == "Skin" then
				add(list, ImagesConfig.Skin(drop.id), "wheel")
			elseif drop.kind == "Explosion" then
				add(list, ImagesConfig.Explosion(drop.id), "wheel")
			end
			add(list, ImagesConfig.Reward(drop.kind), "wheel")
		end
	end
end

-- What a crate roll, the wheel or Pick-a-Card shows the moment it opens.
local function addHotArt(list: Collector)
	addGroup(list, ImagesConfig.Rewards, "ImagesConfig.Rewards")
	addGroup(list, ImagesConfig.Crates, "ImagesConfig.Crates")
	addWheels(list)
	addGui(list, REVEAL_GUI, true)
	addGui(list, REVEAL_GUI)
end

local function addRewardArt(list: Collector)
	addGroup(list, ImagesConfig.Weapons, "ImagesConfig.Weapons")
	addGroup(list, ImagesConfig.Skins, "ImagesConfig.Skins")
	addGroup(list, ImagesConfig.Explosions, "ImagesConfig.Explosions")
	addStickers(list)
end

local function addPanelArt(list: Collector)
	addGroup(list, ImagesConfig.Tanks, "ImagesConfig.Tanks")
	addGroup(list, ImagesConfig.Ui, "ImagesConfig.Ui")
	addGroup(list, ImagesConfig.Crafting, "ImagesConfig.Crafting")
	addGroup(list, ImagesConfig.GamePasses, "ImagesConfig.GamePasses")
	addGroup(list, ImagesConfig.Terrain, "ImagesConfig.Terrain")
	for _, name in PANEL_GUIS do
		addGui(list, name)
	end
end

local function cacheGui(): ScreenGui?
	if cache then
		return cache
	end
	local parent = playerGui()
	if not parent then
		return nil
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = CACHE_GUI
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = CACHE_DISPLAY_ORDER
	gui.Parent = parent
	janitor:Add(gui, "Destroy")
	cache = gui
	return gui
end

local function draw(id: string): ImageLabel?
	local gui = cacheGui()
	if not gui then
		return nil
	end
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromOffset(1, 1)
	label.ImageTransparency = KEEP_TRANSPARENCY
	label.Image = id
	label.Parent = gui
	return label
end

local function keepDrawn(ids: { string }, limit: number)
	local count = 0
	for _, id in ids do
		if count >= limit then
			return
		end
		count += 1
		if not drawn[id] and draw(id) then
			drawn[id] = true
		end
	end
end

-- Fetches into the disk cache with Instances: PreloadAsync's docs take an array of Instances, and Roblox staff say
-- bare id strings are not reliably supported.
local function warm(ids: { string }, lastTry: boolean): { string }
	local timedOut: { string } = {}
	local function report(id: string, status: Enum.AssetFetchStatus)
		if status == Enum.AssetFetchStatus.Failure then
			log:WarnOnce(id, "image %s failed to load (deleted, moderated or not shared with this experience)", id)
		elseif status == Enum.AssetFetchStatus.TimedOut then
			if lastTry then
				log:WarnOnce(id, "image %s timed out twice", id)
			else
				table.insert(timedOut, id)
			end
		end
	end
	for first = 1, #ids, BATCH_SIZE do
		local decals: { Instance } = {}
		for index = first, math.min(first + BATCH_SIZE - 1, #ids) do
			local decal = Instance.new("Decal")
			decal.Texture = ids[index]
			table.insert(decals, decal)
		end
		local ok, err = pcall(ContentProvider.PreloadAsync, ContentProvider, decals, report)
		if not ok then
			log:Warn("preload failed: %s", tostring(err))
		end
		for _, decal in decals do
			decal:Destroy()
		end
		task.wait(BATCH_GAP)
	end
	return timedOut
end

-- The art of one reward as the reveal shows it (RewardRevealController's iconFor, without the screen fallbacks).
local function wonArt(list: Collector, reward: { [string]: any })
	local kind, id = tostring(reward.kind), tostring(reward.id)
	if reward.duplicate == true then
		add(list, ImagesConfig.Skin(id), "won")
		add(list, ImagesConfig.Explosion(id), "won")
		local sticker = StickerConfig.Get(id)
		add(list, if sticker then sticker.image else nil, "won")
	elseif kind == "Weapon" or kind == "WeaponXp" then
		add(list, ImagesConfig.Weapon(id), "won")
	elseif kind == "Skin" then
		add(list, ImagesConfig.Skin(id), "won")
	elseif kind == "Explosion" then
		add(list, ImagesConfig.Explosion(id), "won")
	elseif kind == "Sticker" then
		local sticker = StickerConfig.Get(id)
		add(list, if sticker then sticker.image else nil, "won")
	elseif kind == "Item" then
		add(list, ImagesConfig.Reward(id), "won")
	end
	add(list, ImagesConfig.Reward(kind), "won")
end

local function holdResult(data: any)
	if type(data) ~= "table" or data.ok ~= true or type(data.rewards) ~= "table" then
		return
	end
	local list = collector()
	for _, reward in data.rewards do
		if type(reward) == "table" then
			wonArt(list, reward)
		end
	end
	local limit = if onPhone then #list.ids + PHONE_HOLD_EXTRA else math.huge
	for _, reward in data.rewards do
		if type(reward) ~= "table" then
			continue
		end
		local kind = reward.kind
		if reward.duplicate == true then
			addGroup(list, ImagesConfig.Skins, "result")
			addGroup(list, ImagesConfig.Explosions, "result")
			addStickers(list)
		elseif kind == "Weapon" or kind == "WeaponXp" then
			addGroup(list, ImagesConfig.Weapons, "result")
		elseif kind == "Skin" then
			addGroup(list, ImagesConfig.Skins, "result")
		elseif kind == "Explosion" then
			addGroup(list, ImagesConfig.Explosions, "result")
		elseif kind == "Sticker" then
			addStickers(list)
		end
	end
	for index, id in list.ids do
		if index > limit then
			break
		end
		if not drawn[id] then
			local label = draw(id)
			if label then
				drawn[id] = true
				held:Add(label, "Destroy")
				held:Add(function()
					drawn[id] = nil
				end, true)
			end
		end
	end
	holdToken += 1
	local token = holdToken
	task.delay(HOLD_SECONDS, function()
		if token == holdToken then
			held:Cleanup()
		end
	end)
end

function RewardArtController:Init() end

function RewardArtController:Start()
	onPhone = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	janitor:Add(held, "Destroy")
	janitor:Add(CrateResult.OnClientEvent:Connect(holdResult), "Disconnect")
	task.spawn(function()
		ClientReady.WaitForLoadingDone()
		local list = collector()
		addHotArt(list)
		addRewardArt(list)
		keepDrawn(list.ids, if onPhone then PHONE_RESIDENT_LIMIT else RESIDENT_LIMIT)
		addPanelArt(list)
		local timedOut = warm(list.ids, false)
		if #timedOut > 0 then
			warm(timedOut, true)
		end
		log:Debug("warmed %d images, %d timed out once", #list.ids, #timedOut)
	end)
end

return RewardArtController
