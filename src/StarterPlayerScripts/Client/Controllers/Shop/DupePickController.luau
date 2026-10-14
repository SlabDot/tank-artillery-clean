--!strict

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Signal = require("@game/ReplicatedStorage/Packages/Signal")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local CrateConfig = require("@game/ReplicatedStorage/Shared/Config/Economy/CrateConfig")
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local Sfx = require("@game/ReplicatedStorage/Shared/Util/Ui/Sfx")
local IconArt = require("@game/ReplicatedStorage/Shared/Util/Ui/IconArt")
local UiMotion = require("../Core/Ui/UiMotion")
local UiFocus = require("../Core/Ui/UiFocus")
local PopupShade = require("../Core/Ui/PopupShade")

local DupeMeters = Packet("DupeMeters")
local ClaimDupeMeter = Packet("ClaimDupeMeter")
local CosmeticsSnapshot = Packet("CosmeticsSnapshot")

local GUI_NAME = "LobbyDupePick"
local ROOT_NAME = "DupePick"
local FOCUS_KEY = "DupePick"
local CARD_NAME = "item_card"

-- The duplicate meters on the cosmetic crates, and the pick a full one pays: any item from that crate not owned yet.
local DupePickController = {}
DupePickController.Changed = Signal.new()

local log = Log.new("DupePickController")
local janitor = Janitor.new()
local cardJanitor = Janitor.new()
local meters: { [string]: number } = {}
local owned: { [string]: { [string]: boolean } } = { Skin = {}, Explosion = {} }
local root: GuiObject? = nil
local shade: PopupShade.Shade? = nil
local holder: Instance? = nil
local template: GuiObject? = nil
local shownCrate: string? = nil

local function find(parent: Instance?, name: string): Instance?
	return if parent then parent:FindFirstChild(name, true) else nil
end

local function setText(parent: Instance?, name: string, text: string)
	local label = find(parent, name)
	if label and label:IsA("TextLabel") then
		label.Text = text
	end
end

function DupePickController:Meter(crateId: string): (number, number?)
	return meters[crateId] or 0, CrateConfig.DupeMeter[crateId]
end

local function missing(crate: CrateConfig.Crate): { CrateConfig.Drop }
	local list = {}
	for _, drop in crate.drops do
		local kind = owned[drop.kind]
		-- A jackpot item only ever rolls (CrateService refuses it from a meter too).
		if kind and not kind[drop.id] and not drop.jackpot then
			table.insert(list, drop)
		end
	end
	return list
end

local function close()
	local frame = root
	shownCrate = nil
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

local function fill(crate: CrateConfig.Crate)
	cardJanitor:Cleanup()
	local parent, sample = holder, template
	if not parent or not sample then
		return
	end
	for index, drop in missing(crate) do
		local card = sample:Clone()
		card.LayoutOrder = index
		card.Visible = true
		local icon = find(card, "item_icon")
		if icon and icon:IsA("ImageLabel") then
			IconArt.Apply(icon, if drop.kind == "Skin" then ImagesConfig.Skin(drop.id) else ImagesConfig.Explosion(drop.id))
		end
		setText(card, "item_name", string.upper(drop.name))
		local pick = find(card, "pick_button")
		if pick and pick:IsA("GuiButton") then
			cardJanitor:Add(pick.Activated:Connect(function()
				Sfx.Play("UI_Pop")
				ClaimDupeMeter:Fire({ crateId = crate.id, id = drop.id })
				close()
			end), "Disconnect")
		end
		card.Parent = parent
		cardJanitor:Add(card, "Destroy")
	end
	UiMotion.Buttons(parent)
end

function DupePickController:Open(crateId: string)
	local frame = root
	local crate = CrateConfig.Crates[crateId]
	local count: number, goal: number? = DupePickController:Meter(crateId)
	if not frame or not crate or not goal or count < goal then
		return
	end
	shownCrate = crateId
	setText(frame, "crate_name", `{string.upper(crate.name)} · {goal} DUPLICATES`)
	fill(crate)
	UiFocus.Focus(FOCUS_KEY, close)
	if shade then
		shade.show()
	end
	UiMotion.Open(frame)
end

local function applyMeters(data: any)
	if type(data) ~= "table" or type(data.meters) ~= "table" then
		return
	end
	table.clear(meters)
	for crateId, value in data.meters do
		if type(crateId) == "string" and CrateConfig.DupeMeter[crateId] and type(value) == "number" then
			meters[crateId] = math.max(0, math.floor(value))
		end
	end
	DupePickController.Changed:Fire()
end

local function applyOwned(data: any)
	if type(data) ~= "table" then
		return
	end
	local lists: { [string]: string } = { Skin = "skins", Explosion = "explosions" }
	for kind, key in lists do
		local rows = data[key]
		if type(rows) == "table" then
			table.clear(owned[kind])
			for _, row in rows do
				if type(row) == "table" and type(row.id) == "string" then
					owned[kind][row.id] = row.owned == true
				end
			end
		end
	end
	local crate = if shownCrate then CrateConfig.Crates[shownCrate] else nil
	if crate then
		fill(crate)
	end
end

local function bind(gui: Instance)
	janitor:Cleanup()
	cardJanitor:Cleanup()
	local frame = gui:FindFirstChild(ROOT_NAME)
	if not frame or not frame:IsA("GuiObject") then
		log:WarnOnce(ROOT_NAME, "%s/%s is missing", GUI_NAME, ROOT_NAME)
		return
	end
	root = frame
	frame.Visible = false
	shade = PopupShade.Bind(gui, close, janitor)
	holder = find(frame, "items")
	-- The authored sample cards stay in Studio; one is kept as the template for the real list.
	local sample: GuiObject? = nil
	local children: { Instance } = if holder then holder:GetChildren() else {}
	for _, card in children do
		if card.Name == CARD_NAME and card:IsA("GuiObject") then
			sample = sample or card
			card.Parent = nil
		end
	end
	template = sample
	if sample then
		janitor:Add(sample, "Destroy")
	end
	local closeButton = find(frame, "close")
	if closeButton and closeButton:IsA("GuiButton") then
		janitor:Add(closeButton.Activated:Connect(close), "Disconnect")
	end
	UiMotion.Buttons(frame)
end

function DupePickController:Init() end

function DupePickController:Start()
	DupeMeters.OnClientEvent:Connect(applyMeters)
	CosmeticsSnapshot.OnClientEvent:Connect(applyOwned)
	ClientReady.BindGui(GUI_NAME, bind)
end

return DupePickController
