--!strict
local RunService = game:GetService("RunService")

local WeaponConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponConfig")
local Terrain = require("@game/ReplicatedStorage/Shared/Util/Match/Terrain")
local ArenaScale = require("../ArenaScale")
local FxArena = require("../FxArena")
local FxBlasts = require("../FxBlasts")
local FxDraw = require("../FxDraw")
local FxKitArt = require("../FxKitArt")
local FxKitTypes = require("../FxKitTypes")
local FxSound = require("../FxSound")
local SceneryParts = require("../SceneryParts")

local WEAPON_ID = "StompStack"
local TUNE = WeaponConfig.Weapons[WEAPON_ID].tune
local PURPLE = Color3.fromRGB(170, 96, 240)
local PURPLE_DARK = Color3.fromRGB(96, 52, 150)
local PURPLE_LIGHT = Color3.fromRGB(220, 180, 255)
local CREAM = Color3.fromRGB(255, 240, 220)
local SHADOW = Color3.fromRGB(40, 20, 60)
local DUST = Color3.fromRGB(200, 180, 150)
local DUST_BITS = { Color3.fromRGB(200, 180, 150), Color3.fromRGB(170, 150, 120) }
local STAR_COLORS = { PURPLE_LIGHT, CREAM }
local FLASH_SECONDS = 0.2
local COLUMN_WIDTH = 1.4
local COLUMN_RISE = 4
local COLUMN_SECONDS = 0.7
local DUST_COUNT = 5
local DUST_SPEED = 14
local DUST_LIFE = 0.9
local STOMP_PITCH_RISE = 0.12
local RELEASE_PITCH = 1.8
-- The boot drops in over the last moment of the flight, so it lands on the shell's own landing.
local DROP_LEAD = 0.3
local DROP_HEIGHT = 12
local HOP_BASE = 3.5
local HOP_GROWTH = 1.55
local FINAL_HOP = 18
local FINAL_SECONDS = 0.75
local FINAL_SPIN = 2.5
local SQUASH = 0.45
local SQUASH_SECONDS = 0.14
local GROUND_FOLLOW = 30
local LOST_SECONDS = 1.2
local SHADOW_SIZE = Vector3.new(6, 0.25, 3)

type Piece = { part: Part, offset: Vector3, size: Vector3 }
type Boot = {
	holder: Folder,
	pieces: { Piece },
	x: number,
	ground: number,
	shown: number,
	facing: number,
	created: number,
	start: number?,
	squashAt: number,
	shadow: Part?,
}

local Kit: FxKitTypes.Kit = {}

local boots: { [number]: Boot } = {}

local function piece(model: Folder, pieces: { Piece }, name: string, size: Vector3, offset: Vector3, color: Color3)
	local part = SceneryParts.Blob(name, size, color, CFrame.new(), model)
	table.insert(pieces, { part = part, offset = offset, size = size })
end

local function destroyBoot(userId: number, boot: Boot)
	if boots[userId] == boot then
		boots[userId] = nil
	end
	boot.holder:Destroy()
	if boot.shadow then
		boot.shadow:Destroy()
	end
end

local function pose(boot: Boot, y: number, spin: number)
	local squash = math.max(0, 1 - (os.clock() - boot.squashAt) / SQUASH_SECONDS)
	local wide, tall = 1 + SQUASH * 0.6 * squash, 1 - SQUASH * squash
	local base = FxDraw.At(boot.x, y)
	for _, item in boot.pieces do
		local offset = Vector3.new(item.offset.X * wide * boot.facing, item.offset.Y * tall, item.offset.Z)
		item.part.Size = ArenaScale.Vector(item.size * Vector3.new(wide, tall, 1))
		item.part.CFrame = ArenaScale.OutFrame(CFrame.new(base) * CFrame.Angles(0, 0, spin) * CFrame.new(offset))
	end
end

-- Hop k rises higher than hop k - 1 and lands just as the next stomp goes off; after the last, one big boing away.
local function height(boot: Boot, now: number): (number, number, boolean)
	local start = boot.start
	if not start then
		local u = math.clamp((now - boot.created) / DROP_LEAD, 0, 1)
		return DROP_HEIGHT * (1 - u * u), 0, false
	end
	local since = now - start
	local last = TUNE.gap * (TUNE.count - 1)
	if since < last then
		local hop = math.floor(since / TUNE.gap)
		local u = since / TUNE.gap - hop
		return HOP_BASE * HOP_GROWTH ^ hop * 4 * u * (1 - u), 0, false
	end
	local u = math.clamp((since - last) / FINAL_SECONDS, 0, 1)
	return FINAL_HOP * (1 - (1 - u) ^ 2), u * FINAL_SPIN * boot.facing, u >= 1
end

local function run(userId: number, boot: Boot)
	local fading = false
	local connection: RBXScriptConnection? = nil
	connection = RunService.Heartbeat:Connect(function(dt: number)
		local now = FxArena.Clock()
		local gone = not boot.pieces[1].part.Parent or not FxArena.active
		local lost = not boot.start and now - boot.created > DROP_LEAD + LOST_SECONDS
		local y, spin, done = height(boot, now)
		if gone or lost or done then
			(connection :: RBXScriptConnection):Disconnect()
			if done then
				FxKitArt.Puff(FxDraw.At(boot.x, boot.shown + y + 2), 6, PURPLE_LIGHT, 0.8)
			end
			destroyBoot(userId, boot)
			return
		end
		boot.shown += (boot.ground - boot.shown) * math.min(1, dt * GROUND_FOLLOW)
		pose(boot, boot.shown + y, spin)
		if spin ~= 0 and not fading then
			fading = true
			FxSound.Cue(WEAPON_ID, "Stomp", FxDraw.At(boot.x, boot.shown), RELEASE_PITCH)
			for _, item in boot.pieces do
				local fade = FxArena.Real(FINAL_SECONDS)
				FxArena.Tween(item.part, fade, { Transparency = 1 }, nil, nil, fade * 0.4)
			end
		end
	end)
end

-- A big cartoon boot: sole, round toe, ankle and a cream cuff. Built facing +X; `facing` mirrors it.
local function newBoot(userId: number, x: number, ground: number): Boot?
	local folder = FxDraw.Folder()
	if not folder then
		return nil
	end
	local old = boots[userId]
	if old then
		destroyBoot(userId, old)
	end
	local holder = Instance.new("Folder")
	holder.Name = "StompBoot"
	holder.Parent = folder
	local pieces: { Piece } = {}
	piece(holder, pieces, "Sole", Vector3.new(4.6, 0.9, 2.6), Vector3.new(0.3, 0.45, 0), PURPLE_DARK)
	piece(holder, pieces, "Toe", Vector3.new(2.6, 1.9, 2.4), Vector3.new(1.2, 1.3, 0), PURPLE)
	piece(holder, pieces, "Ankle", Vector3.new(2.4, 3.6, 2.2), Vector3.new(-0.6, 2.4, 0), PURPLE)
	piece(holder, pieces, "Cuff", Vector3.new(2.9, 0.8, 2.5), Vector3.new(-0.6, 4.3, 0), CREAM)
	local shooter = FxArena.tankSpots[userId]
	local boot: Boot = {
		holder = holder,
		pieces = pieces,
		x = x,
		ground = ground,
		shown = ground,
		facing = if shooter and shooter.x > x then -1 else 1,
		created = FxArena.Clock(),
		start = nil,
		squashAt = -math.huge,
		shadow = nil,
	}
	local lifetime = DROP_LEAD + TUNE.gap * TUNE.count + FINAL_SECONDS + LOST_SECONDS
	task.delay(FxArena.Real(lifetime) + 1, holder.Destroy, holder)
	boots[userId] = boot
	pose(boot, ground + DROP_HEIGHT, 0)
	run(userId, boot)
	return boot
end

local function shadowAt(x: number, y: number, seconds: number): Part?
	local part = FxKitArt.Piece("StompShadow", SHADOW_SIZE * 0.2, SHADOW, CFrame.new(FxDraw.At(x, y)), seconds + 0.3, {
		transparency = 0.45,
	})
	if not part then
		return nil
	end
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	FxArena.Tween(part, FxArena.Real(seconds), { Size = SHADOW_SIZE }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	return part
end

-- Upright the whole way. Once it lands the boot takes over: the stack's own trip down the shaft is not drawn.
function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind == "Bore" then
		return { hidden = true }
	end
	return { spin = 0 }
end

-- As the stack comes down, a shadow grows on the landing spot and the boot drops in on top of it.
function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Shell" or info.resting then
		return nil
	end
	local last = info.samples[#info.samples]
	local dropped = false
	return {
		Step = function(elapsed: number)
			if dropped or info.flight - elapsed > DROP_LEAD then
				return
			end
			dropped = true
			local boot = newBoot(info.userId, last[1], last[2])
			if boot then
				boot.created = FxArena.Clock() - (DROP_LEAD - (info.flight - elapsed))
				boot.shadow = shadowAt(last[1], last[2], info.flight - elapsed)
			end
		end,
		-- The stack vanishes in a poof as the boot lands on it.
		Finish = function(position: Vector3)
			FxKitArt.Puff(position, 3, DUST, 0.5)
			FxDraw.Spray(position, 6, STAR_COLORS, 18, false, 0.4)
		end,
	}
end

-- A thin column of dust from the stomp up to the surface, rising as it fades.
local function dustColumn(x: number, y: number)
	local surface = math.max(Terrain.HeightAt(FxArena.heights, x), y)
	local height = surface - y + COLUMN_RISE
	local base = FxDraw.At(x, y)
	local size = Vector3.new(COLUMN_WIDTH, height, COLUMN_WIDTH)
	local cframe = CFrame.new(base + Vector3.new(0, height / 2, 0))
	local column = FxKitArt.Piece("StompDust", size, DUST, cframe, COLUMN_SECONDS, {
		transparency = 0.35,
	})
	if column then
		local goal = {
			CFrame = ArenaScale.InFrame(column.CFrame) + Vector3.new(0, COLUMN_RISE, 0),
			Size = Vector3.new(COLUMN_WIDTH * 0.3, height, COLUMN_WIDTH * 0.3),
			Transparency = 1,
		}
		FxArena.Tween(column, COLUMN_SECONDS, goal)
	end
end

local function slam(userId: number, x: number, y: number, stomp: number)
	local boot = boots[userId] or newBoot(userId, x, y)
	if not boot then
		return
	end
	local now = FxArena.Clock()
	if stomp == 1 or not boot.start then
		boot.start = now - (stomp - 1) * TUNE.gap
	end
	boot.ground = Terrain.HeightAt(FxArena.heights, x)
	boot.squashAt = os.clock()
	local shadow = boot.shadow
	if shadow then
		boot.shadow = nil
		FxArena.Tween(shadow, 0.15, { Transparency = 1 })
	end
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local x, y, radius = FxDraw.Number(data.x), FxDraw.Number(data.y), FxDraw.Number(data.radius)
	if not x or not y or not radius or radius <= 0 then
		return
	end
	local center = FxDraw.At(x, y)
	local fx = data.fx
	local stomp = if type(fx) == "table" and type(fx.stomp) == "number" then fx.stomp else 1
	local surface = math.max(Terrain.HeightAt(FxArena.heights, x), y)
	if type(data.userId) == "number" then
		slam(data.userId, x, y, stomp)
	end
	FxSound.Cue(data.weaponId, "Stomp", center, 1 + (stomp - 1) * STOMP_PITCH_RISE)
	local flash = FxBlasts.GlowBall(center, radius * 0.4, PURPLE_LIGHT, FLASH_SECONDS + 0.1)
	if flash then
		FxArena.Tween(flash, FLASH_SECONDS, { Size = Vector3.one * radius, Transparency = 1 })
	end
	local top = FxDraw.At(x, surface)
	FxKitArt.Stars(top + Vector3.new(0, 1, 0), 3 + stomp, STAR_COLORS, 0.8, 4 + stomp * 1.5, FLASH_SECONDS)
	FxDraw.Spray(top, DUST_COUNT + stomp * 2, DUST_BITS, DUST_SPEED + stomp * 3, false, DUST_LIFE)
	FxKitArt.Puff(top, 2 + stomp, DUST, 0.5 + stomp * 0.15)
	dustColumn(x, y)
end

return Kit
