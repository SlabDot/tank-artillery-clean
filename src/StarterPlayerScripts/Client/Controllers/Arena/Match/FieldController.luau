--!strict
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
require("@game/ReplicatedStorage/Shared/PacketSync")
local Packet = require("@game/ReplicatedStorage/Packages/Packet")
local AirdropConfig = require("@game/ReplicatedStorage/Shared/Config/Match/AirdropConfig")
local FieldConfig = require("@game/ReplicatedStorage/Shared/Config/Match/FieldConfig")
local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local ScreenFit = require("@game/ReplicatedStorage/Shared/Util/Ui/ScreenFit")
local ArenaScale = require("../Fx/ArenaScale")
local FxAirdrop = require("../Fx/FxAirdrop")
local FxArena = require("../Fx/FxArena")
local FxLabels = require("../Fx/FxLabels")
local FxSound = require("../Fx/FxSound")
local ArenaContext = require("../View/ArenaContext")

local FieldState = Packet("FieldState")
local AirdropCollected = Packet("AirdropCollected")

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
local PLACE_BIND = "FieldFxPlace"
local LABEL_TEMPLATE = "FieldLabel"
local LABEL_OUTLINE_DARKEN = 0.55
-- The authored label's share: at full size its scaled text stood about three times the tanks' name tags.
local LABEL_SCALE = 0.6
-- Airdrop crates (AirdropConfig): their models, and how their centre sits over the ground (as FieldService places it).
local AIRDROP = "AirdropCrate"
local CRATE_FOLDER = "AirdropCrates"
local CRATE_REST = 0.5
local CRATE_POP = 1.4
local CRATE_POP_SECONDS = 0.3
-- The crate models face Roblox's front (-Z), but the arena camera looks from +Z: turned round, their fronts face it.
local CRATE_FACING = CFrame.Angles(0, math.pi, 0)
local PICKUP_RISE = 4

type Emitter = { emitter: ParticleEmitter, size: NumberSequence, speed: NumberRange, acceleration: Vector3 }
type Effect = {
	part: BasePart,
	rest: Vector3,
	emitters: { Emitter },
	label: BillboardGui?,
	glow: { BasePart },
	lift: number,
	dropStart: number?,
	-- A settling crate falls this far instead of FieldConfig.DropHeight.
	dropHeight: number?,
	-- Airdrop crates: the arrival under a parachute, half the crate's height, its full drawn size and its beacon.
	arrival: FxAirdrop.Arrival?,
	beacon: BasePart?,
	top: number?,
	fullSize: Vector3?,
	facing: CFrame?,
}
type View = { kind: string, folder: Folder, effects: { Effect }, labels: { BillboardGui } }

local FieldController = {}

local log = Log.new("FieldController")

local latest: { [string]: any }? = nil
local fieldFolder: Folder? = nil
local views: { [number]: View } = {}
local placed: { Effect } = {}

local function ball(parent: Instance, x: number, y: number, radius: number, color: Color3, transparency: number): Part
	local part = ArenaContext.MakePart(Vector3.one * radius * 2, color, parent)
	part.Shape = Enum.PartType.Ball
	part.Material = Enum.Material.Neon
	part.Transparency = transparency
	part.Position = ArenaScale.Out(ArenaContext.WorldPosition(x, y))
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

local function applyScale(effect: Effect)
	for _, entry in effect.emitters do
		local emitter = entry.emitter
		emitter.Size = entry.size
		emitter.Speed = entry.speed
		emitter.Acceleration = entry.acceleration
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
	return (effect.dropHeight or FieldConfig.DropHeight) * (1 - eased)
end

-- Moves the objects that drop in, settle or arrive by airdrop, every frame.
local function place()
	local now = os.clock()
	for index = #placed, 1, -1 do
		local effect = placed[index]
		if not effect.part.Parent then
			table.remove(placed, index)
			continue
		end
		local at = effect.rest + Vector3.new(0, dropLift(effect, now), 0)
		local roll = 0
		local arrival = effect.arrival
		if arrival then
			local posed, tipped, visible, arriving = FxAirdrop.Pose(arrival, effect.rest, effect.top or 0)
			at, roll = posed, tipped
			effect.part.Transparency = if visible then 0 else 1
			if effect.label then
				effect.label.Enabled = visible
			end
			if not arriving then
				effect.arrival = nil
			end
		end
		local frame = CFrame.new(ArenaScale.Out(at))
		effect.part.CFrame = frame * CFrame.Angles(0, 0, roll) * (effect.facing or CFrame.identity)
		for _, glow in effect.glow do
			glow.CFrame = frame
		end
		local beacon = effect.beacon
		if beacon then
			local lift = (effect.top or 0) + AirdropConfig.Beacon.Height / 2
			beacon.CFrame = CFrame.new(ArenaScale.Out(at + Vector3.new(0, lift, 0)))
			beacon.Transparency = if effect.arrival then 1 else AirdropConfig.Beacon.Transparency
		end
	end
end

-- A solid core and a soft halo under the particles, which low graphics levels thin out until the object flickers.
local function glowBalls(view: View, x: number, y: number, radius: number, color: Color3): { BasePart }
	local drawn = radius * FieldConfig.DrawScale
	local glow = FieldConfig.Glow
	return {
		ball(view.folder, x, y, drawn * glow.Halo, color, glow.HaloTransparency),
		ball(view.folder, x, y, drawn * glow.Core, color, glow.CoreTransparency),
	}
end

local function placeEffect(view: View, name: string, x: number, y: number, radius: number, color: Color3): Effect?
	local source = template(name)
	if not source then
		return nil
	end
	local authored = source:GetAttribute(RADIUS_ATTRIBUTE)
	local scale = if type(authored) == "number" and authored > 0
		then math.clamp(radius / authored * FieldConfig.DrawScale, MIN_SCALE, MAX_SCALE)
		else 1
	local effect = source:Clone()
	ArenaScale.Fit(effect)
	local parts: { Instance } = effect:GetDescendants()
	table.insert(parts, effect)
	for _, part in parts do
		if part:IsA("BasePart") then
			part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
		end
	end
	local rest = ArenaContext.WorldPosition(x, y)
	effect.CFrame = CFrame.new(ArenaScale.Out(rest))
	local emitters: { Emitter } = {}
	for _, emitter in effect:GetDescendants() do
		if emitter:IsA("ParticleEmitter") then
			table.insert(emitters, {
				emitter = emitter,
				size = scaled(emitter.Size, scale),
				speed = NumberRange.new(emitter.Speed.Min * scale, emitter.Speed.Max * scale),
				acceleration = emitter.Acceleration * scale,
			})
			-- The effect is moved every frame by place(); locked particles move with it instead of smearing.
			emitter.LockedToPart = true
			emitter.Enabled = not isOneShot(emitter)
		end
	end
	local glow = glowBalls(view, x, y, radius, color)
	local spawned: Effect = { part = effect, rest = rest, emitters = emitters, glow = glow, lift = 0 }
	applyScale(spawned)
	effect.Parent = view.folder
	burst(effect, START_ATTACHMENT)
	table.insert(view.effects, spawned)
	table.insert(placed, spawned)
	return spawned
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
	ArenaScale.Fit(label)
	local fit = ScreenFit.Scale() * LABEL_SCALE
	label.Size = UDim2.fromOffset(source.Size.X.Offset * fit, source.Size.Y.Offset * fit)
	label.StudsOffsetWorldSpace = ArenaScale.Vector(Vector3.new(0, lift, 0))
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
	effect.label = addLabel(view, effect.part, spec, effect.lift)
end

-- The authored effect for this kind, or false when it has none and is drawn as before.
local function drawAuthored(view: View, object: { [string]: any }, spec: FieldConfig.Spec): boolean
	local radius = spec.radius or 1
	local main = placeEffect(view, object.kind, object.x, object.y, radius, spec.color)
	if not main then
		return false
	end
	labelEffect(view, main, spec, radius)
	if object.kind == "WarpGates" and type(object.x2) == "number" and type(object.y2) == "number" then
		local exitName = if template(object.kind .. EXIT_SUFFIX) then object.kind .. EXIT_SUFFIX else object.kind
		labelEffect(view, placeEffect(view, exitName, object.x2, object.y2, radius, spec.color), spec, radius)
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
		box.Position = ArenaScale.Out(ArenaContext.WorldPosition(object.x, object.y))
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

local function crateRest(object: { [string]: any }, top: number): Vector3
	return ArenaContext.WorldPosition(object.x, object.y - AirdropConfig.Radius * CRATE_REST + top)
end

-- The crate model for its contents (Assets.AirdropCrates), resting on the ground under its word; a new one arrives
-- by jet and parachute.
local function drawCrate(view: View, object: { [string]: any })
	local look = AirdropConfig.Looks[object.contents] or AirdropConfig.Looks.Weapon
	local assets = ReplicatedStorage:FindFirstChild(ASSETS)
	local models = assets and assets:FindFirstChild(CRATE_FOLDER)
	local source = models and models:FindFirstChild(look.Crate)
	local crate: BasePart
	local size: Vector3
	if source and source:IsA("BasePart") then
		size = source.Size * (AirdropConfig.CrateStuds / math.max(source.Size.X, source.Size.Y, source.Size.Z))
		crate = source:Clone()
		crate.Size = ArenaScale.Vector(size)
		crate.Anchored, crate.CanCollide, crate.CanQuery, crate.CanTouch = true, false, false, false
		crate.Parent = view.folder
	else
		log:WarnOnce(look.Crate, "Assets.%s.%s is missing: crates drawn as boxes", CRATE_FOLDER, look.Crate)
		size = Vector3.one * AirdropConfig.CrateStuds * 0.7
		crate = ArenaContext.MakePart(size, look.Color, view.folder)
	end
	local top = size.Y / 2
	local rest = crateRest(object, top)
	crate.CFrame = CFrame.new(ArenaScale.Out(rest)) * CRATE_FACING
	local arrival = if type(object.droppedAt) == "number"
		then FxAirdrop.Start(object.x, object.y, object.droppedAt, view.folder, object.paused == true)
		else nil
	local effect: Effect = {
		part = crate,
		rest = rest,
		emitters = {},
		glow = {},
		lift = top + FieldConfig.LabelGap,
		arrival = arrival,
		top = top,
		fullSize = size,
		facing = CRATE_FACING,
	}
	local beam = AirdropConfig.Beacon
	local beacon = ArenaContext.MakePart(Vector3.new(beam.Width, beam.Height, beam.Width), look.Color, view.folder)
	beacon.Name = "Beacon"
	beacon.Material = Enum.Material.Neon
	beacon.Transparency = 1
	effect.beacon = beacon
	local spec = { short = look.Label, color = look.Color } :: any
	effect.label = addLabel(view, crate, spec, effect.lift)
	table.insert(view.effects, effect)
	table.insert(placed, effect)
end

-- Blasts dug under a crate: it drops onto the ground that is left.
local function settleCrate(view: View, object: { [string]: any })
	local effect = view.effects[1]
	if not effect or type(object.y) ~= "number" then
		return
	end
	local rest = crateRest(object, effect.top or 0)
	local drop = effect.rest.Y - rest.Y
	if math.abs(drop) < 0.05 then
		return
	end
	effect.rest = rest
	if drop > 0 then
		effect.dropHeight, effect.dropStart = drop, os.clock()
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
	if object.kind == AIRDROP then
		drawCrate(view, object)
	elseif drawAuthored(view, object, spec) then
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
		-- place() would keep re-showing the crate, its chute and its beacon over the fade tweens.
		local index = table.find(placed, effect)
		if index then
			table.remove(placed, index)
		end
		for _, glow in effect.glow do
			glow.Transparency = 1
		end
		if effect.arrival then
			FxAirdrop.Finish(effect.arrival)
		end
		if effect.beacon then
			FxArena.Tween(effect.beacon, CRATE_POP_SECONDS, { Transparency = 1 })
		end
		if effect.fullSize then
			local popped = { Size = effect.fullSize * CRATE_POP, Transparency = 1 }
			FxArena.Tween(effect.part, CRATE_POP_SECONDS, popped, Enum.EasingStyle.Back)
			linger = math.max(linger, CRATE_POP_SECONDS)
		end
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
		if view and view.kind == AIRDROP and object.kind == AIRDROP then
			settleCrate(view, object)
		elseif not (view and view.kind == object.kind) then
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

-- What a collected airdrop gave, over where it was; the collector also gets a message.
local function announcePickup(data: any)
	if type(data) ~= "table" or type(data.x) ~= "number" or type(data.y) ~= "number" or not FxArena.active then
		return
	end
	local look = AirdropConfig.Looks[data.contents]
	if not look then
		return
	end
	local amount = if type(data.amount) == "number" then data.amount else 0
	local weapon = if type(data.weaponId) == "string" then WeaponConfig.Weapons[data.weaponId] else nil
	local text = if weapon then `+{amount} {string.upper(weapon.name)}`
		elseif data.contents == "Armor" then `+{amount} ARMOR`
		else `+{amount} HP`
	local at = FxArena.World(data.x, data.y + PICKUP_RISE, 2)
	FxLabels.Pickup(at, text, look.Color)
	FxSound.Play("Reveal_Burst", at)
	if weapon then
		FxSound.Play("Reveal_Chime", at)
	end
	-- A weapon gets its own reveal (AirdropRewardController); health and armor just say what they gave.
	local notifications = Loader.NotificationController
	if notifications and not weapon and data.userId == ArenaContext.MyId() then
		local what = if data.contents == "Armor" then `{amount} armor` else `{amount} health`
		notifications:Show(`Airdrop: you got {what}!`, "info")
	end
end

function FieldController:Start()
	AirdropCollected.OnClientEvent:Connect(announcePickup)
	FieldState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		latest = data
		render(0)
	end)
	RunService:BindToRenderStep(PLACE_BIND, Enum.RenderPriority.Camera.Value + 2, place)
end

return FieldController
