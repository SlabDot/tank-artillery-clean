--!strict
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local FieldConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FieldConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local ArenaContext = require("../View/ArenaContext")

local FieldState = Packet("FieldState")

local FOLDER_NAME = "Field"
local DEPTH = 2
local SHELL_TRANSPARENCY = 0.55
local AURA_TRANSPARENCY = 0.88
local TUNNEL_TRANSPARENCY = 0.82
local RETRY_SECONDS = 0.5
local RETRIES = 20
-- Authored map effects (ReplicatedStorage.Assets.FieldFx, one Part per kind; the second Warp Gate is
-- WarpGatesExit). FxRadius on each is the radius it was built at; it is scaled to the object's own radius.
local ASSETS = "Assets"
local FX_FOLDER = "FieldFx"
local EXIT_SUFFIX = "Exit"
local RADIUS_ATTRIBUTE = "FxRadius"
local MIN_SCALE = 0.6
local MAX_SCALE = 2.5
-- One-shot attachments: played as the object appears and as it goes (collected or expired).
local START_ATTACHMENT = "startup"
local END_ATTACHMENT = "ENd"
-- Roblox stops drawing particles far from the camera, and the zoomed-out arena camera sits well past that. Effects
-- farther than this are drawn this far away instead, shrunk to match, so they look the same on screen.
local PULL_DISTANCE = 400
local RESCALE_STEP = 0.02
local PULL_BIND = "FieldFxPull"
local LABEL_TEMPLATE = "FieldLabel"
local LABEL_OUTLINE_DARKEN = 0.55

type Emitter = { emitter: ParticleEmitter, size: NumberSequence, speed: NumberRange, acceleration: Vector3 }
type Effect = {
	part: BasePart,
	rest: Vector3,
	emitters: { Emitter },
	shown: number,
	label: BillboardGui?,
	lift: number,
	dropStart: number?,
}
type View = { kind: string, folder: Folder, effects: { Effect }, labels: { BillboardGui } }

local FieldController = {}

local log = Log.new("FieldController")

local latest: { [string]: any }? = nil
local fieldFolder: Folder? = nil
local views: { [number]: View } = {}
local pulled: { Effect } = {}

local function ball(parent: Instance, x: number, y: number, radius: number, color: Color3, transparency: number): Part
	local part = ArenaContext.MakePart(Vector3.one * radius * 2, color, parent)
	part.Shape = Enum.PartType.Ball
	part.Material = Enum.Material.Neon
	part.Transparency = transparency
	part.Position = ArenaContext.WorldPosition(x, y)
	return part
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

local function rescale(effect: Effect, shown: number)
	effect.shown = shown
	for _, entry in effect.emitters do
		local emitter = entry.emitter
		emitter.Size = scaled(entry.size, shown)
		emitter.Speed = NumberRange.new(entry.speed.Min * shown, entry.speed.Max * shown)
		emitter.Acceleration = entry.acceleration * shown
	end
	if effect.label then
		effect.label.StudsOffsetWorldSpace = Vector3.new(0, effect.lift * shown, 0)
	end
end

local function dropLift(effect: Effect, now: number): number
	local started = effect.dropStart
	if not started then
		return 0
	end
	local alpha = (now - started) / FieldConfig.DropSeconds
	if alpha >= 1 then
		effect.dropStart = nil
		return 0
	end
	local eased = TweenService:GetValue(alpha, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out)
	return FieldConfig.DropHeight * (1 - eased)
end

local function pull()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	local now = os.clock()
	for index = #pulled, 1, -1 do
		local effect = pulled[index]
		if not effect.part.Parent then
			table.remove(pulled, index)
			continue
		end
		local at = effect.rest + Vector3.new(0, dropLift(effect, now), 0)
		local shown = math.min(1, PULL_DISTANCE / math.max((at - eye).Magnitude, 1))
		if math.abs(shown - effect.shown) > RESCALE_STEP or (shown == 1 and effect.shown ~= 1) then
			rescale(effect, shown)
		end
		effect.part.CFrame = CFrame.new(eye + (at - eye) * effect.shown)
	end
end

local function placeEffect(view: View, name: string, x: number, y: number, radius: number): Effect?
	local source = template(name)
	if not source then
		return nil
	end
	local authored = source:GetAttribute(RADIUS_ATTRIBUTE)
	local scale = if type(authored) == "number" and authored > 0
		then math.clamp(radius / authored * FieldConfig.DrawScale, MIN_SCALE, MAX_SCALE)
		else 1
	local effect = source:Clone()
	local parts: { Instance } = effect:GetDescendants()
	table.insert(parts, effect)
	for _, part in parts do
		if part:IsA("BasePart") then
			part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
		end
	end
	local rest = ArenaContext.WorldPosition(x, y)
	effect.CFrame = CFrame.new(rest)
	local emitters: { Emitter } = {}
	for _, emitter in effect:GetDescendants() do
		if emitter:IsA("ParticleEmitter") then
			table.insert(emitters, {
				emitter = emitter,
				size = scaled(emitter.Size, scale),
				speed = NumberRange.new(emitter.Speed.Min * scale, emitter.Speed.Max * scale),
				acceleration = emitter.Acceleration * scale,
			})
			-- The effect is moved every frame by pull(); locked particles move with it instead of smearing.
			emitter.LockedToPart = true
			emitter.Enabled = not isOneShot(emitter)
		end
	end
	local placed: Effect = { part = effect, rest = rest, emitters = emitters, shown = 1, lift = 0 }
	rescale(placed, 1)
	effect.Parent = view.folder
	burst(effect, START_ATTACHMENT)
	table.insert(view.effects, placed)
	table.insert(pulled, placed)
	return placed
end

-- The object's short name floating `lift` studs over the middle of `anchor`.
local function addLabel(view: View, anchor: BasePart, spec: FieldConfig.Spec, lift: number): BillboardGui?
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local source = assets and assets:FindFirstChild(LABEL_TEMPLATE)
	if not source or not source:IsA("BillboardGui") then
		log:WarnOnce(LABEL_TEMPLATE, "Assets.%s (BillboardGui) is missing: field objects have no names", LABEL_TEMPLATE)
		return nil
	end
	local label = source:Clone()
	local fit = ScreenFit.Scale()
	label.Size = UDim2.fromOffset(source.Size.X.Offset * fit, source.Size.Y.Offset * fit)
	label.StudsOffsetWorldSpace = Vector3.new(0, lift, 0)
	local text = label:FindFirstChild("name_text")
	if text and text:IsA("TextLabel") then
		text.Text = spec.short
		local outline = text:FindFirstChildOfClass("UIStroke")
		if outline then
			outline.Color = spec.color:Lerp(Color3.new(0, 0, 0), LABEL_OUTLINE_DARKEN)
		end
	end
	label.Adornee = anchor
	label.Parent = anchor
	table.insert(view.labels, label)
	return label
end

local function labelEffect(view: View, effect: Effect?, spec: FieldConfig.Spec, radius: number)
	if not effect then
		return
	end
	effect.lift = radius * FieldConfig.DrawScale + FieldConfig.LabelGap
	effect.label = addLabel(view, effect.part, spec, effect.lift * effect.shown)
end

-- The authored effect for this kind, or false when it has none and is drawn as before.
local function drawAuthored(view: View, object: { [string]: any }, spec: FieldConfig.Spec): boolean
	local radius = spec.radius or 1
	local main = placeEffect(view, object.kind, object.x, object.y, radius)
	if not main then
		return false
	end
	labelEffect(view, main, spec, radius)
	if object.kind == "WarpGates" and type(object.x2) == "number" and type(object.y2) == "number" then
		local exitName = if template(object.kind .. EXIT_SUFFIX) then object.kind .. EXIT_SUFFIX else object.kind
		labelEffect(view, placeEffect(view, exitName, object.x2, object.y2, radius), spec, radius)
	end
	return true
end

local function drawPlain(view: View, object: { [string]: any }, spec: FieldConfig.Spec)
	local folder = view.folder
	if object.kind == "WindTunnel" then
		local size = Vector3.new((spec.halfWidth or 0) * 2, (spec.halfHeight or 0) * 2, DEPTH)
		local box = ArenaContext.MakePart(size, spec.color, folder)
		box.Material = Enum.Material.ForceField
		box.Transparency = TUNNEL_TRANSPARENCY
		box.Position = ArenaContext.WorldPosition(object.x, object.y)
		addLabel(view, box, spec, (spec.halfHeight or 0) + FieldConfig.LabelGap)
		return
	end
	local radius = spec.radius or 1
	local lift = radius + FieldConfig.LabelGap
	if object.kind == "GravityOrb" then
		addLabel(view, ball(folder, object.x, object.y, radius, spec.color, AURA_TRANSPARENCY), spec, lift)
		ball(folder, object.x, object.y, (spec.core or 1) * 1.5, Color3.new(0.05, 0, 0.1), 0)
		return
	end
	addLabel(view, ball(folder, object.x, object.y, radius, spec.color, SHELL_TRANSPARENCY), spec, lift)
	if object.kind == "WarpGates" and type(object.x2) == "number" and type(object.y2) == "number" then
		addLabel(view, ball(folder, object.x2, object.y2, radius, spec.color, SHELL_TRANSPARENCY), spec, lift)
	end
end

-- Pickups like the Repair Orb fall in from the sky and bounce to rest, so a new one is noticed.
local function dropIn(view: View)
	local now = os.clock()
	for _, effect in view.effects do
		effect.dropStart = now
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
		effects = {},
		labels = {},
	}
	if drawAuthored(view, object, spec) then
		if FieldConfig.DropIn[object.kind] then
			dropIn(view)
		end
	else
		drawPlain(view, object, spec)
	end
	return view
end

-- Collected or expired: an authored effect stops looping, plays its end burst and is removed once it has faded.
local function vanish(view: View)
	for _, label in view.labels do
		label.Enabled = false
	end
	if #view.effects == 0 then
		view.folder:Destroy()
		return
	end
	local linger = 0
	for _, effect in view.effects do
		for _, entry in effect.emitters do
			local emitter = entry.emitter
			if emitter.Enabled then
				emitter.Enabled = false
				linger = math.max(linger, emitter.Lifetime.Max)
			end
		end
		linger = math.max(linger, burst(effect.part, END_ATTACHMENT))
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
		if not (view and view.kind == object.kind) then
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
	RunService:BindToRenderStep(PULL_BIND, Enum.RenderPriority.Camera.Value + 2, pull)
end

return FieldController
