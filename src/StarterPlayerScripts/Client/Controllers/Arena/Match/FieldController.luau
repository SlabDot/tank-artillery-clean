--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local FieldConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FieldConfig")
local UiTheme = require("@game/ReplicatedStorage/Shared/Util/Ui/UiTheme")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ArenaContext = require("../View/ArenaContext")

local FieldState = Packet("FieldState")

local FOLDER_NAME = "Field"
local DEPTH = 2
local SHELL_TRANSPARENCY = 0.55
local AURA_TRANSPARENCY = 0.88
local TUNNEL_TRANSPARENCY = 0.82
local LABEL_SIZE = UDim2.fromOffset(110, 40)
local LABEL_OFFSET = 3
local RETRY_SECONDS = 0.5
local RETRIES = 20
-- Authored map effects (ReplicatedStorage.Assets.FieldFx, one Part per kind; the second Warp Gate is
-- WarpGatesExit). FxRadius on each is the radius it was built at; it is scaled to the object's own radius.
local ASSETS = "Assets"
local FX_FOLDER = "FieldFx"
local EXIT_SUFFIX = "Exit"
local RADIUS_ATTRIBUTE = "FxRadius"
local MIN_SCALE = 0.6
local MAX_SCALE = 1.5
-- One-shot attachments: played as the object appears and as it goes (collected or expired).
local START_ATTACHMENT = "startup"
local END_ATTACHMENT = "ENd"

local BADGES: { [string]: string } = {
	GravityOrb = "🌀",
	ReboundBarrier = "🛡",
	WarpGates = "🌀",
	PowerBubble2 = "x2",
	PowerBubble3 = "x3",
	BlastBubble = "+25%",
	FrostBubble = "❄",
	RepairOrb = "+HP",
}
local ARROWS: { [string]: string } = { ["0,1"] = "⬆", ["1,0"] = "➡", ["-1,0"] = "⬅" }

type Tag = { label: TextLabel, prefix: string }
type View = { kind: string, folder: Folder, tags: { Tag }, effects: { BasePart } }

local FieldController = {}

local log = Log.new("FieldController")

local latest: { [string]: any }? = nil
local fieldFolder: Folder? = nil
local views: { [number]: View } = {}

local function ball(parent: Instance, x: number, y: number, radius: number, color: Color3, transparency: number): Part
	local part = ArenaContext.MakePart(Vector3.one * radius * 2, color, parent)
	part.Shape = Enum.PartType.Ball
	part.Material = Enum.Material.Neon
	part.Transparency = transparency
	part.Position = ArenaContext.WorldPosition(x, y)
	return part
end

local function roundsText(roundsLeft: number): string
	return if roundsLeft <= 1 then "1 round" else `{roundsLeft} rounds`
end

local function tagText(tag: Tag, rounds: string): string
	return if tag.prefix == "" then rounds else `{tag.prefix} {rounds}`
end

local function label(view: View, adornee: BasePart, prefix: string, offset: number, rounds: string)
	local gui = UiTheme.New("BillboardGui", {
		Name = "Tag",
		Size = LABEL_SIZE,
		StudsOffset = Vector3.new(0, offset, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		Adornee = adornee,
	}) :: BillboardGui
	local text = UiTheme.New("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		TextScaled = true,
		Font = UiTheme.TitleFont,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.3,
	}, gui) :: TextLabel
	gui.Parent = adornee
	local tag = { label = text, prefix = prefix }
	text.Text = tagText(tag, rounds)
	table.insert(view.tags, tag)
end

local function template(name: string): BasePart?
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local folder = assets and assets:FindFirstChild(FX_FOLDER)
	local found = folder and folder:FindFirstChild(name)
	if found and found:IsA("BasePart") then
		return found
	end
	log:WarnOnce(name, "Assets.%s.%s is missing or not a Part: drawn as a plain ball", FX_FOLDER, name)
	return nil
end

local function isOneShot(emitter: ParticleEmitter): boolean
	local holder = emitter.Parent
	return holder ~= nil and (holder.Name == START_ATTACHMENT or holder.Name == END_ATTACHMENT)
end

local function scaled(sequence: NumberSequence, scale: number): NumberSequence
	local points = {}
	for _, point in sequence.Keypoints do
		table.insert(points, NumberSequenceKeypoint.new(point.Time, point.Value * scale, point.Envelope * scale))
	end
	return NumberSequence.new(points)
end

local function emitterDelay(emitter: ParticleEmitter): number
	local delay = emitter:GetAttribute("EmitDelay")
	return if type(delay) == "number" then delay else 0
end

-- Bursts a one-shot attachment's emitters (EmitCount each, after EmitDelay); how long until they have all died.
local function burst(effect: BasePart, attachmentName: string): number
	local holder = effect:FindFirstChild(attachmentName)
	if not holder then
		return 0
	end
	local longest = 0
	for _, emitter in holder:GetChildren() do
		if emitter:IsA("ParticleEmitter") then
			local count = emitter:GetAttribute("EmitCount")
			local amount = if type(count) == "number" and count > 0 then count else 1
			local delay = emitterDelay(emitter)
			task.delay(delay, function()
				if emitter.Parent then
					emitter:Emit(amount)
				end
			end)
			longest = math.max(longest, delay + emitter.Lifetime.Max)
		end
	end
	return longest
end

local function placeEffect(view: View, name: string, x: number, y: number, radius: number): BasePart?
	local source = template(name)
	if not source then
		return nil
	end
	local authored = source:GetAttribute(RADIUS_ATTRIBUTE)
	local scale = if type(authored) == "number" and authored > 0
		then math.clamp(radius / authored, MIN_SCALE, MAX_SCALE)
		else 1
	local effect = source:Clone()
	local parts: { Instance } = effect:GetDescendants()
	table.insert(parts, effect)
	for _, part in parts do
		if part:IsA("BasePart") then
			part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
		end
	end
	effect.CFrame = CFrame.new(ArenaContext.WorldPosition(x, y))
	for _, emitter in effect:GetDescendants() do
		if emitter:IsA("ParticleEmitter") then
			emitter.Size = scaled(emitter.Size, scale)
			emitter.Speed = NumberRange.new(emitter.Speed.Min * scale, emitter.Speed.Max * scale)
			emitter.Acceleration *= scale
			emitter.Enabled = not isOneShot(emitter)
		end
	end
	effect.Parent = view.folder
	burst(effect, START_ATTACHMENT)
	table.insert(view.effects, effect)
	return effect
end

-- The authored effect for this kind, or false when it has none and is drawn as before.
local function drawAuthored(view: View, object: { [string]: any }, spec: FieldConfig.Spec, rounds: string): boolean
	local radius = spec.radius or 1
	local main = placeEffect(view, object.kind, object.x, object.y, radius)
	if not main then
		return false
	end
	label(view, main, "", radius + LABEL_OFFSET, rounds)
	if object.kind == "WarpGates" and type(object.x2) == "number" and type(object.y2) == "number" then
		local exitName = if template(object.kind .. EXIT_SUFFIX) then object.kind .. EXIT_SUFFIX else object.kind
		placeEffect(view, exitName, object.x2, object.y2, radius)
	end
	return true
end

local function drawPlain(view: View, object: { [string]: any }, spec: FieldConfig.Spec, rounds: string)
	local folder = view.folder
	if object.kind == "WindTunnel" then
		local size = Vector3.new((spec.halfWidth or 0) * 2, (spec.halfHeight or 0) * 2, DEPTH)
		local box = ArenaContext.MakePart(size, spec.color, folder)
		box.Material = Enum.Material.ForceField
		box.Transparency = TUNNEL_TRANSPARENCY
		box.Position = ArenaContext.WorldPosition(object.x, object.y)
		label(view, box, ARROWS[`{object.dirX or 0},{object.dirY or 0}`] or "⬆", 0, rounds)
		return
	end
	local radius = spec.radius or 1
	if object.kind == "GravityOrb" then
		ball(folder, object.x, object.y, radius, spec.color, AURA_TRANSPARENCY)
		local core = ball(folder, object.x, object.y, (spec.core or 1) * 1.5, Color3.new(0.05, 0, 0.1), 0)
		label(view, core, BADGES.GravityOrb, LABEL_OFFSET, rounds)
		return
	end
	local main = ball(folder, object.x, object.y, radius, spec.color, SHELL_TRANSPARENCY)
	label(view, main, BADGES[object.kind] or "", radius + LABEL_OFFSET, rounds)
	if object.kind == "WarpGates" and type(object.x2) == "number" and type(object.y2) == "number" then
		local exit = ball(folder, object.x2, object.y2, radius, spec.color, SHELL_TRANSPARENCY)
		label(view, exit, BADGES.WarpGates, radius + LABEL_OFFSET, rounds)
	end
end

local function create(parent: Folder, object: { [string]: any }): View?
	local spec = FieldConfig.Objects[object.kind]
	if not spec or type(object.x) ~= "number" or type(object.y) ~= "number" then
		return nil
	end
	local view: View = {
		kind = object.kind,
		folder = ArenaContext.MakeFolder(object.kind, parent),
		tags = {},
		effects = {},
	}
	local rounds = roundsText(tonumber(object.roundsLeft) or 1)
	if not drawAuthored(view, object, spec, rounds) then
		drawPlain(view, object, spec, rounds)
	end
	return view
end

local function refresh(view: View, object: { [string]: any })
	local rounds = roundsText(tonumber(object.roundsLeft) or 1)
	for _, tag in view.tags do
		tag.label.Text = tagText(tag, rounds)
	end
end

-- Collected or expired: an authored effect stops looping, plays its end burst and is removed once it has faded.
local function vanish(view: View)
	if #view.effects == 0 then
		view.folder:Destroy()
		return
	end
	for _, tag in view.tags do
		local gui = tag.label.Parent
		if gui then
			gui:Destroy()
		end
	end
	local linger = 0
	for _, effect in view.effects do
		for _, emitter in effect:GetDescendants() do
			if emitter:IsA("ParticleEmitter") and emitter.Enabled then
				emitter.Enabled = false
				linger = math.max(linger, emitter.Lifetime.Max)
			end
		end
		linger = math.max(linger, burst(effect, END_ATTACHMENT))
	end
	task.delay(linger, function()
		view.folder:Destroy()
	end)
end

local function render(attempt: number)
	local data = latest
	if not data or type(data.objects) ~= "table" then
		return
	end
	local arena = ArenaContext.folder
	if not arena then
		if attempt < RETRIES and #data.objects > 0 then
			task.delay(RETRY_SECONDS, function()
				if latest == data then
					render(attempt + 1)
				end
			end)
		end
		return
	end
	if not fieldFolder or fieldFolder.Parent ~= arena then
		-- A new arena: the last one's objects went with it.
		table.clear(views)
		fieldFolder = ArenaContext.MakeFolder(FOLDER_NAME, arena)
	end
	local folder: Folder = fieldFolder :: Folder
	local seen: { [number]: boolean } = {}
	for _, object in data.objects do
		if type(object) ~= "table" or type(object.kind) ~= "string" or type(object.id) ~= "number" then
			continue
		end
		seen[object.id] = true
		local view = views[object.id]
		if view and view.kind == object.kind then
			refresh(view, object)
		else
			if view then
				vanish(view)
				views[object.id] = nil
			end
			local created = create(folder, object)
			if created then
				views[object.id] = created
			end
		end
	end
	for id, view in views do
		if not seen[id] then
			vanish(view)
			views[id] = nil
		end
	end
end

function FieldController:Init() end

function FieldController:Start()
	FieldState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		latest = data
		render(0)
	end)
end

return FieldController
