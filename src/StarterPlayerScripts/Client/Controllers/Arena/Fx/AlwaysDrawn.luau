--!strict
-- Low graphics levels stop drawing a part once the nearest point of its bounding box is far from the camera (about
-- 500 studs at level 1, less with many parts on screen), and the match camera sits up to 1,600 studs back. A mesh
-- we build ourselves is kept drawn by stretching its bounds, with one invisible zero-area triangle, over every place
-- the camera can be during the match (SetArena), so the camera is always inside or next to its box.
-- The client's editable memory budget charges every growable mesh as a full 20,000-triangle one (about 8 fit), but
-- a fixed-size copy only for what it holds, so finished meshes are frozen.
local AssetService = game:GetService("AssetService")

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local SceneryContext = require("./SceneryContext")

local CAMERA = SceneryConfig.Fx.Camera
-- The engine refuses a mesh wider than 2048 studs on any axis.
local MAX_EXTENT = 2040
-- Where the camera's centre can go, in arena studs: a little under the deepest view and over the highest.
local CAMERA_LOW = -150
local CAMERA_HIGH = ArenaConfig.MaxHeight + 200
local CAMERA_NEAR = 40
-- A part that moves over the whole arena (a tank) can't reach one place; its box spans this far each way of it,
-- every way, so it still covers the camera wherever the part goes and whichever way the part turns.
local ROAM = Vector3.new(1000, 400, 1000)

local AlwaysDrawn = {}

local cameraMin = Vector3.zero
local cameraMax = Vector3.zero
-- Roaming copies of authored meshes, by mesh and size, shared by every part that shows one.
local adopted: { [string]: MeshPart } = {}
local waiting: { MeshPart } = {}
local adopting = false

-- Records where the match camera can be for an arena at `origin`, `width` studs wide.
function AlwaysDrawn.SetArena(origin: Vector3, width: number)
	local fov = SceneryContext.Lens(width)
	local widthShare = math.max(1, width / (ArenaConfig.Columns * ArenaConfig.ColumnWidth))
	local farthest = CAMERA.MaxViewHeight * widthShare / 2 / math.tan(math.rad(fov / 2))
	cameraMin = origin + Vector3.new(0, CAMERA_LOW, CAMERA_NEAR)
	cameraMax = origin + Vector3.new(width, CAMERA_HIGH, farthest)
end

-- A growable mesh to build in, or nil when the budget is spent.
function AlwaysDrawn.Mesh(): EditableMesh?
	local ok, created = pcall(function()
		return AssetService:CreateEditableMesh()
	end)
	return if ok and created then created else nil
end

local function boundsOf(m: EditableMesh): (Vector3, Vector3)
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, id in m:GetVertices() do
		local at = m:GetPosition(id)
		low, high = low:Min(at), high:Max(at)
	end
	return low, high
end

-- Grows [low, high] toward [wantLow, wantHigh] without passing MAX_EXTENT, nearer the camera (high) first.
local function grow(low: number, high: number, wantLow: number, wantHigh: number): (number, number)
	local newHigh = math.min(math.max(high, wantHigh), low + MAX_EXTENT)
	local newLow = math.max(math.min(low, wantLow), newHigh - MAX_EXTENT)
	return newLow, newHigh
end

-- Stretches `m`'s bounds over the camera's whole range, for a mesh whose origin will sit at `place`. `slack`
-- widens that range each way, for a part that moves (a drifting cloud, the sky that follows the camera).
function AlwaysDrawn.Reach(m: EditableMesh, place: CFrame, slack: Vector3?)
	local extra = slack or Vector3.zero
	local corners = {}
	for _, x in { cameraMin.X - extra.X, cameraMax.X + extra.X } do
		for _, y in { cameraMin.Y - extra.Y, cameraMax.Y + extra.Y } do
			for _, z in { cameraMin.Z - extra.Z, cameraMax.Z + extra.Z } do
				table.insert(corners, place:PointToObjectSpace(Vector3.new(x, y, z)))
			end
		end
	end
	local wantLow, wantHigh = corners[1], corners[1]
	for _, corner in corners do
		wantLow, wantHigh = wantLow:Min(corner), wantHigh:Max(corner)
	end
	local low, high = boundsOf(m)
	local x0, x1 = grow(low.X, high.X, wantLow.X, wantHigh.X)
	local y0, y1 = grow(low.Y, high.Y, wantLow.Y, wantHigh.Y)
	local z0, z1 = grow(low.Z, high.Z, wantLow.Z, wantHigh.Z)
	local near = m:AddVertex(Vector3.new(x0, y0, z0))
	local far = m:AddVertex(Vector3.new(x1, y1, z1))
	m:AddTriangle(near, far, far)
end

-- A copy of `m` that cannot grow; its vertices keep their ids and can still be moved. Nil when the engine refuses.
function AlwaysDrawn.Freeze(m: EditableMesh): EditableMesh?
	local ok, frozen = pcall(function()
		return AssetService:CreateEditableMeshAsync(Content.fromObject(m), { FixedSize = true })
	end)
	return if ok and frozen then frozen else nil
end

-- Freezes `m` (destroying it once copied) and makes a plain, non-colliding part showing it. The mesh keeps its own
-- origin rather than centring on its bounds, so the part's CFrame places mesh-space (0, 0, 0). Yields.
function AlwaysDrawn.Part(m: EditableMesh, name: string): (MeshPart?, EditableMesh)
	local frozen = AlwaysDrawn.Freeze(m)
	if frozen then
		m:Destroy()
		m = frozen
	end
	local ok, part = pcall(function()
		return AssetService:CreateMeshPartAsync(Content.fromObject(m))
	end)
	if not ok or not part then
		return nil, m
	end
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
	return part, m
end

-- A copy of `part`'s mesh scaled to its size and centred, stretched ROAM each way, frozen, as a part to apply from.
local function roamingCopy(part: MeshPart): MeshPart?
	local key = `{part.MeshId}|{math.round(part.Size.X * 100)},{math.round(part.Size.Y * 100)},{math.round(part.Size.Z * 100)}`
	local cached = adopted[key]
	if cached then
		return cached
	end
	local ok, source = pcall(function()
		return AssetService:CreateEditableMeshAsync(part.MeshContent, { FixedSize = false })
	end)
	if not ok or not source then
		return nil
	end
	local m = source :: EditableMesh
	local low, high = boundsOf(m)
	local centre, scale = (low + high) / 2, part.Size / (high - low):Max(Vector3.one * 1e-4)
	for _, id in m:GetVertices() do
		m:SetPosition(id, (m:GetPosition(id) - centre) * scale)
	end
	local near = m:AddVertex(-ROAM)
	local far = m:AddVertex(ROAM)
	m:AddTriangle(near, far, far)
	local copy = AlwaysDrawn.Part(m, "Roaming")
	if copy then
		adopted[key] = copy
	end
	return copy
end

local function adoptWaiting()
	adopting = true
	while #waiting > 0 do
		local part = table.remove(waiting, 1) :: MeshPart
		if part.Parent then
			local copy = roamingCopy(part)
			if copy and part.Parent then
				-- ApplyMesh keeps the part's size, which would squeeze the stretched mesh into it.
				part:ApplyMesh(copy)
				part.Size = copy.Size
				part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
			end
		end
	end
	adopting = false
end

-- Swaps an authored MeshPart's mesh for a copy that low graphics levels never stop drawing; its look, place and
-- motion are unchanged (rendered 1:1, so its Size becomes the stretched box's). Copies are built one at a time.
function AlwaysDrawn.Adopt(part: MeshPart)
	table.insert(waiting, part)
	if not adopting then
		task.spawn(adoptWaiting)
	end
end

return AlwaysDrawn
