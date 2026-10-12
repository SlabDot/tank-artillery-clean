--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SceneryConfig = require(ReplicatedStorage.Shared.Config.Ui.SceneryConfig)
local FxArena = require(script.Parent:WaitForChild("FxArena"))
local SceneryParts = require(script.Parent:WaitForChild("SceneryParts"))

local GHOST = SceneryConfig.Fx.Ghost
local STEP_SECONDS = 0.1
local TRANSPARENCY_STEP = 0.02
local NEON: SceneryParts.Look = { material = Enum.Material.Neon }

type Ghost = { folder: Folder, dashes: { Part }, born: number, transparency: number }

local FxGhosts = {}

local ghosts: { [number]: Ghost } = {}
local parent: Folder? = nil
local sinceStep = 0

local function ghostFor(userId: number, container: Folder): Ghost
	local ghost = ghosts[userId]
	if ghost then
		return ghost
	end
	ghost = {
		folder = SceneryParts.Folder(`Player{userId}`, container),
		dashes = {},
		born = 0,
		transparency = GHOST.StartTransparency,
	}
	ghosts[userId] = ghost
	return ghost
end

local function dashAt(ghost: Ghost, index: number, a: Vector3, b: Vector3, color: Color3)
	local size = Vector3.new(GHOST.Thickness, GHOST.Thickness, (b - a).Magnitude)
	local cframe = CFrame.lookAt((a + b) / 2, b)
	local dash = ghost.dashes[index]
	if not dash then
		dash = SceneryParts.Part("Dash", size, color, cframe, ghost.folder, NEON)
		ghost.dashes[index] = dash
	end
	dash.Size = size
	dash.Color = color
	dash.CFrame = cframe
	dash.Transparency = GHOST.StartTransparency
end

function FxGhosts.Reset(folder: Folder?)
	table.clear(ghosts)
	parent = folder
	sinceStep = 0
end

function FxGhosts.Draw(userId: number, samples: { { number } }, style: FxArena.Style)
	local container = parent
	if not container then
		return
	end
	local ghost = ghostFor(userId, container)
	local maxDashes = FxArena.Count(GHOST.MaxDashes)
	local stride = math.max(GHOST.MinStride, math.ceil(#samples / (maxDashes * 2)))
	local used = 0
	for index = 1, #samples - stride, stride * 2 do
		used += 1
		local a = FxArena.SamplePosition(samples, index)
		local b = FxArena.SamplePosition(samples, index + stride)
		dashAt(ghost, used, a, b, style.color)
	end
	for index = #ghost.dashes, used + 1, -1 do
		ghost.dashes[index]:Destroy()
		ghost.dashes[index] = nil
	end
	ghost.born = os.clock()
	ghost.transparency = GHOST.StartTransparency
end

function FxGhosts.Step(dt: number)
	sinceStep += dt
	if sinceStep < STEP_SECONDS then
		return
	end
	sinceStep = 0
	local now = os.clock()
	for userId, ghost in ghosts do
		local fraction = (now - ghost.born) / GHOST.Seconds
		if fraction >= 1 then
			ghost.folder:Destroy()
			ghosts[userId] = nil
			continue
		end
		local raw = GHOST.StartTransparency + (1 - GHOST.StartTransparency) * fraction
		local transparency = math.floor(raw / TRANSPARENCY_STEP) * TRANSPARENCY_STEP
		if transparency > ghost.transparency then
			ghost.transparency = transparency
			for _, dash in ghost.dashes do
				dash.Transparency = transparency
			end
		end
	end
end

return FxGhosts
