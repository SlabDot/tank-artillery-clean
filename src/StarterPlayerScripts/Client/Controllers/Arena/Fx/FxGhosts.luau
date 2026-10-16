--!strict
local Players = game:GetService("Players")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local SceneryParts = require("./SceneryParts")

local GHOST = SceneryConfig.Fx.Ghost
local STEP_SECONDS = 0.1
local TRANSPARENCY_STEP = 0.02
local DASH_LOOK: SceneryParts.Look = { material = Enum.Material.SmoothPlastic }

type Ghost = { folder: Folder, dashes: { Part }, mark: { Part }, born: number, transparency: number }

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
		mark = {},
		born = 0,
		transparency = GHOST.StartTransparency,
	}
	ghosts[userId] = ghost
	return ghost
end

local function dashAt(list: { Part }, folder: Folder, index: number, a: Vector3, b: Vector3, color: Color3)
	local size = Vector3.new(GHOST.Thickness, GHOST.Thickness, (b - a).Magnitude)
	local cframe = CFrame.lookAt((a + b) / 2, b)
	local dash = list[index]
	if not dash then
		dash = SceneryParts.Part("Dash", size, color, cframe, folder, DASH_LOOK)
		list[index] = dash
	end
	dash.Size = ArenaScale.Vector(size)
	dash.Color = color
	dash.CFrame = ArenaScale.OutFrame(cframe)
	dash.Transparency = GHOST.StartTransparency
end

-- The player's own last shot is what they aim the next one from, so it stays until they fire again.
local function fades(userId: number): boolean
	local me = Players.LocalPlayer
	return not me or userId ~= me.UserId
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
		dashAt(ghost.dashes, ghost.folder, used, a, b, style.color)
	end
	for index = #ghost.dashes, used + 1, -1 do
		ghost.dashes[index]:Destroy()
		ghost.dashes[index] = nil
	end
	local landing = FxArena.SamplePosition(samples, #samples)
	local reach = GHOST.MarkSize / 2
	local rising, falling = Vector3.new(reach, reach, 0), Vector3.new(reach, -reach, 0)
	dashAt(ghost.mark, ghost.folder, 1, landing - rising, landing + rising, style.color)
	dashAt(ghost.mark, ghost.folder, 2, landing - falling, landing + falling, style.color)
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
		if not fades(userId) then
			continue
		end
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
			for _, dash in ghost.mark do
				dash.Transparency = transparency
			end
		end
	end
end

return FxGhosts
