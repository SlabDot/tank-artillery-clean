--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.ArenaConfig)
local Ballistics = require(ReplicatedStorage.Shared.Util.Ballistics)
local Terrain = require(ReplicatedStorage.Shared.Util.Terrain)
local WeaponConfig = require(ReplicatedStorage.Shared.Config.WeaponConfig)
local GroundMotion = require(script.Parent.GroundMotion)
local PlanCore = require(script.Parent.PlanCore)

type Ctx = PlanCore.Ctx
type Shot = Ballistics.Shot

local FamilyCluster = {}

local function impact(share: number?): PlanCore.LandFn
	return function(ctx: Ctx, shot: Shot)
		PlanCore.Impact(ctx, shot, share)
	end
end

local function inside(x: number): boolean
	return x >= 0 and x <= Terrain.Width()
end

-- Where a landed shell rests: on the hull of the tank it hit, or on the ground.
local function restingPoint(ctx: Ctx, shot: Shot): (number, number)
	if shot.kind == "Tank" then
		return PlanCore.OnHull(ctx, shot.hitId, shot.impactX, shot.impactY)
	end
	local x = math.clamp(shot.impactX, 0, Terrain.Width())
	return x, math.max(shot.impactY, PlanCore.Surface(ctx, x))
end

function FamilyCluster.Bloom(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		local x, y = restingPoint(inner, shot)
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, tune.openDelay), "Pod", function()
			for index = 1, tune.petals do
				local angle = 90 - tune.petalSpread / 2 + tune.petalSpread * (index - 1) / math.max(1, tune.petals - 1)
				local radians = math.rad(angle)
				PlanCore.Fly(inner, {
					x = x,
					y = y + WeaponConfig.SurfaceLift,
					vx = math.cos(radians) * tune.petalSpeed,
					vy = math.sin(radians) * tune.petalSpeed,
					wind = inner.input.wind,
					targets = {},
					ignoreId = shot.hitId,
					graceSeconds = ArenaConfig.ShooterGraceSeconds,
				}, "Petal", impact(tune.share))
			end
		end)
	end)
end

function FamilyCluster.Quills(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		PlanCore.Impact(inner, shot, tune.share)
		if shot.kind == "Out" then
			return
		end
		local x, y = restingPoint(inner, shot)
		local skip = if shot.hitId then { [shot.hitId] = true } else nil
		local quilled: { [number]: boolean } = {}
		for index = 1, tune.quills do
			local radians = math.rad(180 * (index - 0.5) / tune.quills)
			PlanCore.Fly(inner, {
				x = x,
				y = y + WeaponConfig.SurfaceLift,
				vx = math.cos(radians) * tune.speed,
				vy = math.sin(radians) * tune.speed,
				wind = 0,
				targets = {},
				skip = skip,
				gravityMul = 0,
				maxDistance = tune.range,
			}, "Quill", function(last: Ctx, quill: Shot)
				local hitId = quill.hitId
				if hitId and quilled[hitId] then
					return
				end
				if hitId then
					quilled[hitId] = true
				end
				if quill.kind == "Tank" or quill.kind == "Terrain" then
					PlanCore.Impact(last, quill, tune.quillShare, {
						x = 0,
						y = 0,
						radiusMul = tune.quillRadiusMul,
						craterMul = tune.quillRadiusMul,
						skip = skip,
					})
				end
			end)
		end
	end)
end

function FamilyCluster.Sticky(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Goo", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		local x, y = restingPoint(inner, shot)
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, tune.fuse), "Goo", function()
			PlanCore.Blast(inner, { x = x, y = y, directId = shot.hitId, stickTo = shot.hitId, fx = { stuck = shot.hitId } })
		end)
	end)
end

function FamilyCluster.Pull(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Gum", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			PlanCore.Impact(inner, shot, 1)
			return
		end
		local x, y = restingPoint(inner, shot)
		local radius = tune.pullRadius * inner.input.blastMul
		PlanCore.Pull(inner, { x = x, radius = radius, distance = tune.pullDistance })
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, tune.gap), "Gum", function()
			PlanCore.Blast(inner, {
				x = x,
				y = PlanCore.Surface(inner, x),
				directId = shot.hitId,
				fx = { pull = { x = x, radius = radius } },
			})
		end)
	end)
end

local function dropAt(ctx: Ctx, x: number, height: number, share: number, kind: string)
	if not inside(x) then
		return
	end
	PlanCore.Fly(ctx, PlanCore.Drop(ctx, x, PlanCore.Surface(ctx, x) + height), kind, impact(share))
end

function FamilyCluster.Drops(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Marker", function(inner: Ctx, shot: Shot)
		local x = shot.impactX
		PlanCore.At(inner, tune.delay, function()
			for index = 1, tune.count do
				dropAt(inner, x + (index - (tune.count + 1) / 2) * tune.spacing, tune.height, tune.share, "Drop")
			end
		end)
	end)
end

function FamilyCluster.Shower(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			return
		end
		-- The shower is this weapon's direct-hit bonus, so the impact itself deals only A.
		local x, y = PlanCore.OnHull(inner, shot.hitId, shot.impactX, shot.impactY)
		PlanCore.Blast(inner, { x = x, y = y })
		local target = if shot.kind == "Tank" then PlanCore.Tank(inner, shot.hitId) else nil
		if not target then
			return
		end
		local centre = target.x
		PlanCore.At(inner, tune.delay, function()
			for index = 1, tune.count do
				local x = centre - tune.spread + 2 * tune.spread * (index - 1) / math.max(1, tune.count - 1)
				dropAt(inner, x, tune.height, tune.showerShare, "Crayon")
			end
		end)
	end)
end

function FamilyCluster.Waves(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Marker", function(inner: Ctx, shot: Shot)
		local centre = shot.impactX
		for wave = 0, tune.waves - 1 do
			local stagger = if wave % 2 == 1 then tune.spacing / 2 else 0
			for index = 0, tune.perWave - 1 do
				local x = centre + (index - (tune.perWave - 1) / 2) * tune.spacing + stagger
				PlanCore.At(inner, tune.delay + wave * tune.waveGap + index * tune.dropGap, function()
					dropAt(inner, x, tune.height, tune.share, "Drop")
				end)
			end
		end
	end)
end

local function tankNear(ctx: Ctx, x: number, y: number, radius: number): boolean
	for _, tank in ctx.tanks do
		if tank.alive and (tank.x - x) ^ 2 + (tank.y - y) ^ 2 <= radius * radius then
			return true
		end
	end
	return false
end

function FamilyCluster.Mines(ctx: Ctx)
	local tune = ctx.tune
	local function settle(inner: Ctx, mine: Shot)
		if mine.kind ~= "Terrain" then
			PlanCore.Impact(inner, mine, tune.share)
			return
		end
		local x, y = restingPoint(inner, mine)
		local wait = if tankNear(inner, x, y, tune.trigger) then tune.armSeconds else tune.timeout
		PlanCore.Follow(inner, GroundMotion.Hold(x, y, wait), "Mine", function()
			PlanCore.Blast(inner, { x = x, y = PlanCore.Surface(inner, x), share = tune.share })
		end)
	end
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Shell", function(inner: Ctx, shot: Shot)
		if shot.kind == "Out" then
			PlanCore.Impact(inner, shot, tune.share)
			return
		end
		local x, y = restingPoint(inner, shot)
		local hop = tune.hopSeconds
		for index = 1, tune.count do
			local goal = x + (index - (tune.count + 1) / 2) * tune.spacing
			PlanCore.Fly(inner, {
				x = x,
				y = y + WeaponConfig.SurfaceLift,
				vx = (goal - x) / hop,
				vy = ArenaConfig.Gravity * hop / 2,
				wind = inner.input.wind,
				windMul = 0,
				targets = {},
				ignoreId = shot.hitId,
				graceSeconds = ArenaConfig.ShooterGraceSeconds,
			}, "Mine", settle)
		end
	end)
end

local function chainTarget(ctx: Ctx, from: PlanCore.SimTank, range: number): PlanCore.SimTank?
	local best: PlanCore.SimTank? = nil
	local bestDistance = range
	for _, tank in ctx.tanks do
		local distance = math.sqrt((tank.x - from.x) ^ 2 + (tank.y - from.y) ^ 2)
		if tank ~= from and PlanCore.IsEnemy(ctx, tank) and distance <= bestDistance then
			best, bestDistance = tank, distance
		end
	end
	return best
end

-- The first link is the enemy hit directly, or failing that the enemy closest to the blast.
local function firstLink(ctx: Ctx, shot: Shot, radius: number): PlanCore.SimTank?
	local direct = PlanCore.Tank(ctx, shot.hitId)
	if direct and PlanCore.IsEnemy(ctx, direct) then
		return direct
	end
	local best: PlanCore.SimTank? = nil
	local bestDistance = radius
	for _, tank in ctx.tanks do
		local distance = math.sqrt((tank.x - shot.impactX) ^ 2 + (tank.y - shot.impactY) ^ 2)
		if PlanCore.IsEnemy(ctx, tank) and distance <= bestDistance then
			best, bestDistance = tank, distance
		end
	end
	return best
end

function FamilyCluster.Chain(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Bug", function(inner: Ctx, shot: Shot)
		local first = firstLink(inner, shot, inner.weapon.radius * inner.input.blastMul)
		PlanCore.Impact(inner, shot, 1)
		local second = if first then chainTarget(inner, first, tune.range) else nil
		if not first or not second then
			return
		end
		local fromX, fromY = first.x, first.y
		PlanCore.At(inner, tune.delay, function()
			if not second.alive then
				return
			end
			PlanCore.Blast(inner, {
				x = second.x,
				y = second.y,
				shape = "Single",
				targetId = second.userId,
				share = tune.chainShare,
				radiusMul = 0.4,
				craterMul = 0,
				effect = "None",
				fx = { chain = { fromX, fromY, second.x, second.y } },
			})
		end)
	end)
end

function FamilyCluster.Ring(ctx: Ctx)
	local tune = ctx.tune
	PlanCore.Fly(ctx, PlanCore.Muzzle(ctx), "Ghost", function(inner: Ctx, shot: Shot)
		local x, y = restingPoint(inner, shot)
		local hollow = tune.hollow * inner.input.blastMul
		PlanCore.Blast(inner, {
			x = x,
			y = y,
			shape = "Ring",
			inner = hollow,
			fx = { ring = { inner = hollow, outer = inner.weapon.radius * inner.input.blastMul } },
		})
	end)
end

return FamilyCluster
