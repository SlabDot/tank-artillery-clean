--!strict
-- Fills an avatar slot for anyone in a match. A player shows their headshot thumbnail; a bot has no account to
-- thumbnail, so its outfit is built into the slot's authored `AvatarView` ViewportFrame and framed the same way.
local Players = game:GetService("Players")

local BotIdentity = require("@game/ReplicatedStorage/Shared/Util/Match/BotIdentity")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")

local THUMBNAIL = "rbxthumb://type=%s&id=%d&w=150&h=150"
-- A slot can ask for another thumbnail type in its `Thumbnail` attribute: the Versus cards take AvatarBust, whose
-- headroom keeps tall hair whole where a headshot cuts it flat.
local THUMBNAIL_ATTRIBUTE = "Thumbnail"
local DEFAULT_THUMBNAIL = "AvatarHeadShot"
local VIEW_NAME = "AvatarView"
local SHOWN_ATTRIBUTE = "ShownLook"
-- Framed like Roblox's headshots: straight on from far back with a narrow lens (a close, wide one stretched the face
-- and cut off the hair), the whole head and the tops of the shoulders in view.
local CAMERA_FOV = 20
local CAMERA_DISTANCE = 7.5
local CAMERA_LIFT = 0.25
local CAMERA_DROP = -0.15
-- Built rigs kept for reuse; a long session meets many bot outfits, and each rig is a whole character model.
local MAX_RIGS = 12

local AvatarPortrait = {}

local log = Log.new("AvatarPortrait")

-- Built avatars by look, so every slot showing the same bot clones one rig instead of building its own.
local rigs: { [string]: Model } = {}
local rigOrder: { string } = {}
local building: { [string]: { () -> () } } = {}

local function keep(key: string, rig: Model)
	rigs[key] = rig
	table.insert(rigOrder, key)
	while #rigOrder > MAX_RIGS do
		local oldest = table.remove(rigOrder, 1) :: string
		local old = rigs[oldest]
		rigs[oldest] = nil
		if old then
			old:Destroy()
		end
	end
end

local function keyOf(look: any): string
	return `{look.skin}:{look.face or 0}:{look.hair}:{look.hat or 0}:{look.glasses or 0}:{look.shirt}:{look.pants}`
end

-- A viewport never runs the rig's joints, so a classic head (and the hair and hats on it) is left where it was built,
-- floating above the body: it is set on the neck by hand, its accessories moved with it.
local function seatHead(rig: Model)
	local head = rig:FindFirstChild("Head")
	local torso = rig:FindFirstChild("UpperTorso")
	local headNeck = head and head:FindFirstChild("NeckRigAttachment")
	local torsoNeck = torso and torso:FindFirstChild("NeckRigAttachment")
	if not head or not head:IsA("BasePart") or not headNeck or not headNeck:IsA("Attachment") then
		return
	end
	if not torsoNeck or not torsoNeck:IsA("Attachment") then
		return
	end
	local seated = torsoNeck.WorldCFrame * headNeck.CFrame:Inverse()
	local move = seated * head.CFrame:Inverse()
	head.CFrame = seated
	for _, item in rig:GetChildren() do
		local handle = if item:IsA("Accessory") then item:FindFirstChild("Handle") else nil
		if handle and handle:IsA("BasePart") then
			handle.CFrame = move * handle.CFrame
		end
	end
end

local function withRig(look: any, key: string, done: (Model) -> ())
	local rig = rigs[key]
	if rig then
		done(rig)
		return
	end
	local waiting = building[key]
	if waiting then
		table.insert(waiting, function()
			local built = rigs[key]
			if built then
				done(built)
			end
		end)
		return
	end
	building[key] = {}
	task.spawn(function()
		local description = BotIdentity.Description(look)
		local ok, made = pcall(
			Players.CreateHumanoidModelFromDescription,
			Players,
			description or Instance.new("HumanoidDescription"),
			Enum.HumanoidRigType.R15
		)
		local queue = building[key]
		building[key] = nil
		if not ok then
			log:Info("building a bot portrait rig failed: %s; its avatar slots stay empty", tostring(made))
			return
		end
		-- The built rig carries an Animate LocalScript, which runs (and errors) once cloned into a PlayerGui portrait.
		for _, item in made:GetDescendants() do
			if item:IsA("BaseScript") then
				item:Destroy()
			end
		end
		local humanoid = made:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
		keep(key, made)
		done(made)
		for _, callback in queue do
			callback()
		end
	end)
end

local function show(view: ViewportFrame, rig: Model, key: string)
	if view:GetAttribute(SHOWN_ATTRIBUTE) ~= key then
		return
	end
	for _, item in view:GetChildren() do
		if item:IsA("Model") or item:IsA("Camera") then
			item:Destroy()
		end
	end
	local copy = rig:Clone()
	copy:PivotTo(CFrame.identity)
	seatHead(copy)
	copy.Parent = view
	local head = copy:FindFirstChild("Head")
	local focus = if head and head:IsA("BasePart") then head.CFrame else CFrame.new(0, 4.5, 0)
	local target = focus.Position + Vector3.new(0, CAMERA_DROP, 0)
	local camera = Instance.new("Camera")
	camera.FieldOfView = CAMERA_FOV
	-- R15 rigs face -Z, so the camera sits in front of the face.
	camera.CFrame = CFrame.lookAt(target + Vector3.new(0, CAMERA_LIFT, -CAMERA_DISTANCE), target)
	camera.Parent = view
	view.CurrentCamera = camera
end

-- `look` is the bot outfit from a tank row (nil for players).
function AvatarPortrait.Fill(image: ImageLabel, userId: number, look: any?)
	local view = image:FindFirstChild(VIEW_NAME)
	local portrait = if view and view:IsA("ViewportFrame") then view else nil
	if type(look) ~= "table" or not portrait then
		local kind = image:GetAttribute(THUMBNAIL_ATTRIBUTE)
		local thumbnail = if type(kind) == "string" then kind else DEFAULT_THUMBNAIL
		image.Image = if userId > 0 then string.format(THUMBNAIL, thumbnail, userId) else ""
		if portrait then
			portrait.Visible = false
			portrait:SetAttribute(SHOWN_ATTRIBUTE, nil)
		end
		return
	end
	image.Image = ""
	portrait.Visible = true
	local key = keyOf(look)
	if portrait:GetAttribute(SHOWN_ATTRIBUTE) == key then
		return
	end
	portrait:SetAttribute(SHOWN_ATTRIBUTE, key)
	withRig(look, key, function(rig)
		show(portrait, rig, key)
	end)
end

return AvatarPortrait
