--!strict

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local ArenaScale = require("./ArenaScale")
local SceneryParts = require("./SceneryParts")

local PARKED = CFrame.new(0, 1e4, 0)

export type Pool = { folder: Instance, name: string, free: { Part }, keep: number }

-- Takes full-size frames and sizes (ArenaScale), like SceneryParts.
-- Blasts fire dozens of short-lived parts; handing them back here instead of destroying them
-- saves an Instance.new, a reparent and a Destroy per piece on every explosion.
local FxPartPool = {}

function FxPartPool.new(folder: Instance, name: string): Pool
	return { folder = folder, name = name, free = {}, keep = SceneryConfig.Fx.Limits.PooledParts }
end

function FxPartPool.Take(
	pool: Pool,
	cframe: CFrame,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType
): Part
	local part = table.remove(pool.free)
	if not part then
		return SceneryParts.Part(pool.name, size, color, cframe, pool.folder, { material = material, shape = shape })
	end
	part.Shape = shape
	part.Material = material
	part.Size = ArenaScale.Vector(size)
	part.Color = color
	part.Transparency = 0
	part.CFrame = ArenaScale.OutFrame(cframe)
	return part
end

function FxPartPool.Give(pool: Pool, part: Part)
	if part.Parent ~= pool.folder then
		return
	end
	if #pool.free >= pool.keep then
		part:Destroy()
		return
	end
	part:ClearAllChildren()
	part.Transparency = 1
	part.CFrame = PARKED
	table.insert(pool.free, part)
end

function FxPartPool.GiveLater(pool: Pool, part: Part, seconds: number)
	task.delay(seconds, FxPartPool.Give, pool, part)
end

return FxPartPool
