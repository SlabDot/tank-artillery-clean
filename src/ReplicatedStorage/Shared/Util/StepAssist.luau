--!strict
--[[
	StepAssist — "walk over the kerb instead of standing against it".

	Roblox humanoids only clear a step that fits under their root part, and everything in
	the world is low: floors are lipped, props sit on plinths and stairs have kerbs. Both
	NPCs (whose only collider is the HumanoidRootPart) and the player walk into those and
	stop dead against something they could obviously step over.

	This is the geometry half of the fix, shared so NPCs and the player behave the same
	way: given a root part, its hip height and the direction it is TRYING to go, work out
	whether it walked into a low ledge with room to stand on top, and if so return the
	offset that puts it up there. The caller decides when to ask (NPCs: a stalled path
	segment; player: input held but not moving) and applies the offset.

	It only ever raycasts, so asking is cheap and asking when nothing is wrong costs a few
	rays and returns nil.
]]

local Workspace = game:GetService("Workspace")

local StepAssist = {}

local LOOK_AHEAD = 2.75   -- how far ahead of the root to look for what is blocking it
local ONTO = 0.7          -- how far past the ledge face to land (clear of the edge)
local EPS = 0.15          -- land this much high so they settle down onto the ledge
-- Heights above the feet to probe for the obstruction. The low one catches a kerb; the
-- higher one catches a step whose face is undercut or rounded at the bottom, which the
-- single low ray used to miss entirely (the rig was wedged on a ledge the probe said
-- was not there).
local PROBE_HEIGHTS = { 0.35, 1.1, 2.0 }
-- Fan of directions tried in order. A wedged body is rarely square-on to what stopped it
-- — it slides along the face at an angle — and probing only dead ahead missed those.
local FAN = { 0, math.rad(28), -math.rad(28), math.rad(55), -math.rad(55) }

local function flatten(v: Vector3): Vector3?
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude < 0.05 then return nil end
	return flat.Unit
end

-- One direction's worth of the test. Returns the world-space offset to apply, or nil.
local function tryDir(root: BasePart, footY: number, dir: Vector3, maxRise: number,
	rp: RaycastParams, op: OverlapParams, hipHeight: number): Vector3?
	-- What did we walk into?
	local wall: RaycastResult? = nil
	for _, h in ipairs(PROBE_HEIGHTS) do
		if h < maxRise + 1 then
			wall = Workspace:Raycast(
				Vector3.new(root.Position.X, footY + h, root.Position.Z), dir * LOOK_AHEAD, rp)
			if wall then break end
		end
	end
	if not wall then return nil end -- stalled by something else (a crowd, a bad path)

	-- Its top: drop a ray from above, just past the face we hit.
	local ahead = Vector3.new(wall.Position.X, 0, wall.Position.Z) + dir * ONTO
	local top = Workspace:Raycast(
		Vector3.new(ahead.X, footY + maxRise + 1, ahead.Z),
		Vector3.new(0, -(maxRise + 1.2), 0), rp)
	if not top then return nil end
	local rise = top.Position.Y - footY
	if rise <= 0.05 or rise > maxRise then return nil end -- flat, or a genuine wall

	-- Room for the body up there? The box starts above the ledge, so the ledge itself
	-- never counts as the obstruction.
	local standY = top.Position.Y + hipHeight + root.Size.Y / 2
	local width = math.max(root.Size.X, root.Size.Z, 1.5)
	if #Workspace:GetPartBoundsInBox(
		CFrame.new(ahead.X, standY, ahead.Z),
		Vector3.new(width, root.Size.Y + 1, width), op) > 0 then
		return nil
	end

	return Vector3.new(ahead.X - root.Position.X, rise + EPS, ahead.Z - root.Position.Z)
end

--[[
	Can `root` step up from where it is?

	`moveDir` is where the body is trying to go (its MoveDirection / the heading to the next
	waypoint) — NOT necessarily where it is facing, which is the whole point: a body sliding
	along a wall faces one way and pushes another.

	`ignore` is the raycast/overlap exclusion list. NPC rigs are entirely CanQuery=false so
	they pass nothing; a player character MUST pass itself, or its own legs are the ledge.

	Returns the offset to add to the root's CFrame, or nil when there is nothing to step onto.
]]
function StepAssist.solve(root: BasePart, hipHeight: number, moveDir: Vector3, maxRise: number,
	ignore: { Instance }?): Vector3?
	if not root.Parent then return nil end
	local dir = flatten(moveDir) or flatten(root.CFrame.LookVector)
	if not dir then return nil end

	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = ignore or {}
	rp.IgnoreWater = true
	local op = OverlapParams.new()
	op.FilterType = Enum.RaycastFilterType.Exclude
	op.FilterDescendantsInstances = ignore or {}

	-- Where the feet actually are. Probed rather than derived from HipHeight: that
	-- arithmetic differs between R6 and R15, and this runs on both.
	local reach = root.Size.Y / 2 + hipHeight + 2
	local floor = Workspace:Raycast(root.Position, Vector3.new(0, -reach, 0), rp)
	if not floor then return nil end -- airborne: not a step problem
	local footY = floor.Position.Y

	for _, angle in ipairs(FAN) do
		local d = (CFrame.Angles(0, angle, 0) * (dir :: Vector3))
		local hit = tryDir(root, footY, d, maxRise, rp, op, hipHeight)
		if hit then return hit end
	end
	return nil
end

return StepAssist
