--!strict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local Janitor = require("@game/ReplicatedStorage/Packages/Janitor")
local Maps = require("@game/ReplicatedStorage/Shared/Util/Match/Maps")
local PlayerLevel = require("@game/ReplicatedStorage/Shared/Util/Data/PlayerLevel")
local SkinConfig = require("@game/ReplicatedStorage/Shared/Config/Cosmetics/SkinConfig")
local TankModel = require("../../Arena/View/TankModel")
local LobbyRig = require("./LobbyRig")

local PartyState = Packet("PartyState")

local IN_MATCH_ATTRIBUTE = "InMatch"
local SKIN_ATTRIBUTE = "SkinId"
local AVATAR_SPOT = "Avatar"
local NAMEPLATE = "Nameplate"
-- Studs a slot raises its member's nameplate, so a back-row name clears the front-row name below it.
local NAMEPLATE_LIFT_ATTRIBUTE = "NameplateLift"
-- Set by the admin /lineup command (CommandService) to show where every tank and avatar stands.
local MARKERS_ATTRIBUTE = "ShowLobbyMarkers"
local MARKER_SHOWN_TRANSPARENCY = 0.4
local DROP_HEIGHT = 20
local DROP_SECONDS = 0.5
local RAISE_SECONDS = 0.6
local REST_ANGLE = 4
local AIM_ANGLE = 30
local AIM_SWAY = 4
local AIM_SPEED = 0.25
local FADE_SECONDS = 0.25
-- Each member waves as their tank lands, then mostly just idles, with the odd wave or glance around.
local GESTURES = { LobbyRig.Wave, LobbyRig.LookAround }
local GESTURE_GAP_MIN = 30
local GESTURE_GAP_MAX = 55
-- Members who land together wave one after another, this far apart, never in sync.
local LANDING_WAVE_STAGGER = 0.9
local PLATE_POP = TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local PLATE_DELAY = 0.15

type Member = { userId: number, name: string }
type Seat = {
	userId: number,
	name: string,
	janitor: Janitor.Janitor,
	tank: TankModel.Model,
	joinedAt: number,
	plate: BillboardGui?,
}

local LobbyPartyController = {}

local janitor = Janitor.new()
local slots: { BasePart } = {}
local seats: { [number]: Seat } = {}
local others: { Member } = {}
local leaderId: number? = nil

local function easeIn(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return clamped * clamped
end

local function easeOut(t: number): number
	return 1 - (1 - math.clamp(t, 0, 1)) ^ 3
end

local function skinOf(userId: number): string
	local other = Players:GetPlayerByUserId(userId)
	local id = other and other:GetAttribute(SKIN_ATTRIBUTE)
	return if SkinConfig.Exists(id) then id :: string else SkinConfig.Default
end

local function xpValue(userId: number): NumberValue?
	local player = Players:GetPlayerByUserId(userId)
	local data = player and player:FindFirstChild("PlayerData")
	local xp = data and data:FindFirstChild("Xp")
	return if xp and xp:IsA("NumberValue") then xp else nil
end

local function vacate(index: number)
	local seat = seats[index]
	if seat then
		seats[index] = nil
		seat.janitor:Destroy()
	end
end

-- The level star sits just left of the name however long the name is.
local function hugName(plate: BillboardGui)
	local row = plate:FindFirstChild("plate")
	local name = row and row:FindFirstChild("name_text")
	local badge = row and row:FindFirstChild("level_badge")
	if not row or not row:IsA("GuiObject") or not name or not name:IsA("TextLabel") or not badge then
		return
	end
	if not badge:IsA("GuiObject") or row.AbsoluteSize.X <= 0 then
		return
	end
	local centre = name.AbsolutePosition.X + name.AbsoluteSize.X / 2 - row.AbsolutePosition.X
	local left = (centre - name.TextBounds.X / 2) / row.AbsoluteSize.X
	local gap = badge:GetAttribute("Gap")
	badge.Position = UDim2.fromScale(left - (if type(gap) == "number" then gap else 0), badge.Position.Y.Scale)
end

local function paintPlate(plate: BillboardGui?, userId: number, displayName: string)
	if not plate then
		return
	end
	local name = plate:FindFirstChild("name_text", true)
	if name and name:IsA("TextLabel") then
		name.Text = string.upper(displayName)
	end
	local crown = plate:FindFirstChild("crown")
	if crown and crown:IsA("GuiObject") then
		crown.Visible = userId == leaderId
	end
	local badge = plate:FindFirstChild("level_badge", true)
	if badge and badge:IsA("GuiObject") then
		local xp = xpValue(userId)
		badge.Visible = xp ~= nil
		local number = badge:FindFirstChild("Number_label")
		if xp and number and number:IsA("TextLabel") then
			number.Text = tostring((PlayerLevel.FromXp(xp.Value)))
		end
	end
	hugName(plate)
end

-- Clones the authored `PartySlots/Nameplate` over their head and pops it open once their tank has landed.
local function addPlate(seat: Seat, head: BasePart, slot: BasePart)
	local folder = slot.Parent
	local template = folder and folder:FindFirstChild(NAMEPLATE)
	if not template or not template:IsA("BillboardGui") then
		return
	end
	local plate = template:Clone()
	local size = plate.Size
	plate.Adornee = head
	local lift = slot:GetAttribute(NAMEPLATE_LIFT_ATTRIBUTE)
	if type(lift) == "number" then
		plate.StudsOffset += Vector3.new(0, lift, 0)
	end
	plate.Size = UDim2.fromScale(0, 0)
	plate.Enabled = true
	plate.Parent = head
	seat.janitor:Add(plate, "Destroy")
	seat.plate = plate
	paintPlate(plate, seat.userId, seat.name)
	local name = plate:FindFirstChild("name_text", true)
	if name and name:IsA("TextLabel") then
		seat.janitor:Add(name:GetPropertyChangedSignal("TextBounds"):Connect(function()
			hugName(plate)
		end), "Disconnect")
	end
	local xp = xpValue(seat.userId)
	if xp then
		seat.janitor:Add(xp.Changed:Connect(function()
			paintPlate(plate, seat.userId, seat.name)
		end), "Disconnect")
	end
	local popIn = math.max(0, seat.joinedAt + DROP_SECONDS + PLATE_DELAY - os.clock())
	seat.janitor:Add(task.delay(popIn, function()
		TweenService:Create(plate, PLATE_POP, { Size = size }):Play()
	end), true)
end

local function animateAvatar(owner: Janitor.Janitor, humanoid: Humanoid, index: number)
	local animator = LobbyRig.Animator(humanoid)
	local idle = LobbyRig.Load(animator, LobbyRig.Idle, Enum.AnimationPriority.Idle)
	if idle then
		idle.Looped = true
		idle:Play()
	end
	local tracks: { [string]: AnimationTrack } = {}
	for _, id in GESTURES do
		local track = if tracks[id] then nil else LobbyRig.Load(animator, id, Enum.AnimationPriority.Action)
		if track then
			tracks[id] = track
		end
	end
	local function perform(id: string)
		local track = tracks[id]
		if track and not track.IsPlaying then
			track:Play(FADE_SECONDS)
		end
	end
	local landWave = DROP_SECONDS + (index - 1) * LANDING_WAVE_STAGGER + math.random() * 0.3
	owner:Add(task.delay(landWave, perform, LobbyRig.Wave), true)
	owner:Add(task.spawn(function()
		-- Each member starts their own clock at a different point, so their gestures drift apart.
		task.wait(math.random() * GESTURE_GAP_MAX)
		while true do
			task.wait(GESTURE_GAP_MIN + math.random() * (GESTURE_GAP_MAX - GESTURE_GAP_MIN))
			if LobbyRig.ClaimGesture() then
				perform(GESTURES[math.random(#GESTURES)])
			end
		end
	end), true)
end

-- Their tank drops onto the slot and their avatar stands in front of it on the slot's `Avatar` spot.
local function seatMember(index: number, member: Member)
	vacate(index)
	local slot = slots[index]
	local userId = member.userId
	local owner = Janitor.new()
	local tank = TankModel.Build(skinOf(userId), Workspace, `PartyTank{index}`, slot.Size.X)
	owner:Add(tank.instance, "Destroy")
	seats[index] = { userId = userId, name = member.name, janitor = owner, tank = tank, joinedAt = os.clock() }
	local seat = seats[index]
	local other = Players:GetPlayerByUserId(userId)
	if other then
		owner:Add(other:GetAttributeChangedSignal(SKIN_ATTRIBUTE):Connect(function()
			TankModel.SetSkin(tank, skinOf(userId))
		end), "Disconnect")
	end
	local spot = slot:FindFirstChild(AVATAR_SPOT)
	if not spot or not spot:IsA("BasePart") then
		return
	end
	owner:Add(task.spawn(function()
		local rig, humanoid = LobbyRig.Build(userId, spot, `PartyAvatar{index}`)
		if not rig or not humanoid then
			return
		end
		owner:Add(rig, "Destroy")
		animateAvatar(owner, humanoid, index)
		local head = rig:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			addPlate(seat, head, slot)
		end
	end), true)
end

-- Members keep their slot while they stay; newcomers take the first free one.
local function arrange()
	if #slots == 0 then
		return
	end
	local wanted: { [number]: Member } = {}
	for _, member in others do
		wanted[member.userId] = member
	end
	local placed: { [number]: true } = {}
	for index, seat in seats do
		local member = wanted[seat.userId]
		if member then
			placed[seat.userId] = true
			seat.name = member.name
			paintPlate(seat.plate, seat.userId, seat.name)
		else
			vacate(index)
		end
	end
	for _, member in others do
		if placed[member.userId] then
			continue
		end
		for index = 1, #slots do
			if not seats[index] then
				seatMember(index, member)
				break
			end
		end
	end
end

local function applyState(data: any)
	if type(data) ~= "table" or type(data.members) ~= "table" then
		return
	end
	local me = Players.LocalPlayer.UserId
	local list: { Member } = {}
	for _, entry in data.members do
		if type(entry) == "table" and type(entry.userId) == "number" and entry.userId ~= me then
			table.insert(list, { userId = entry.userId, name = if type(entry.name) == "string" then entry.name else "" })
		end
	end
	others = list
	leaderId = if type(data.leaderId) == "number" then data.leaderId else nil
	arrange()
end

local function animate()
	if Players.LocalPlayer:GetAttribute(IN_MATCH_ATTRIBUTE) == true then
		return
	end
	local now = os.clock()
	for index, seat in seats do
		local slot = slots[index]
		local t = now - seat.joinedAt
		local height = DROP_HEIGHT * (1 - easeIn(t / DROP_SECONDS))
		local raise = easeOut((t - DROP_SECONDS) / RAISE_SECONDS)
		local aim = AIM_ANGLE + math.sin(now * AIM_SPEED + index) * AIM_SWAY
		seat.tank.origin = slot.CFrame * CFrame.new(0, -slot.Size.Y / 2, 0)
		TankModel.Pose(seat.tank, Vector3.new(0, height, 0), 0, 0, REST_ANGLE + (aim - REST_ANGLE) * raise, false)
	end
end

local function awaitSlots(): { BasePart }
	local found = Maps.LobbyPartySlots()
	while #found == 0 do
		Workspace.DescendantAdded:Wait()
		found = Maps.LobbyPartySlots()
	end
	return found
end

local function paintMarkers()
	local shown = Players.LocalPlayer:GetAttribute(MARKERS_ATTRIBUTE) == true
	local markers: { BasePart? } = { Maps.LobbyPlayerTank(), Maps.LobbyPlayerAvatar() }
	for _, slot in slots do
		table.insert(markers, slot)
		local spot = slot:FindFirstChild(AVATAR_SPOT)
		if spot and spot:IsA("BasePart") then
			table.insert(markers, spot)
		end
	end
	for _, marker in markers do
		if marker then
			marker.Transparency = if shown then MARKER_SHOWN_TRANSPARENCY else 1
		end
	end
end

function LobbyPartyController:Init() end

function LobbyPartyController:Start()
	janitor:Add(PartyState.OnClientEvent:Connect(applyState), "Disconnect")
	janitor:Add(RunService.RenderStepped:Connect(animate), "Disconnect")
	slots = awaitSlots()
	janitor:Add(Players.LocalPlayer:GetAttributeChangedSignal(MARKERS_ATTRIBUTE):Connect(paintMarkers), "Disconnect")
	paintMarkers()
	arrange()
end

return LobbyPartyController
