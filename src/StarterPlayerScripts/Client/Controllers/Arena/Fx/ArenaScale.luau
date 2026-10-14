--!strict
local Workspace = game:GetService("Workspace")

-- Low graphics levels stop drawing anything whose nearest point is more than about 300 studs from the camera, and
-- the arena (with its backdrop) spans thousands of studs. So the arena is simulated, and worked out everywhere in
-- code, at full size, but drawn shrunk by `scale` about its origin, the camera with it: the picture is the same.
-- Values are converted only where they meet an instance: positions and frames with Out, sizes and offsets with
-- Studs/Vector, authored instances with Fit; whatever is read back from an instance goes through In first.
local ArenaScale = {
	origin = Vector3.zero,
	scale = 1,
}

function ArenaScale.Set(origin: Vector3, scale: number)
	ArenaScale.origin = origin
	ArenaScale.scale = scale
end

function ArenaScale.Out(at: Vector3): Vector3
	return ArenaScale.origin + (at - ArenaScale.origin) * ArenaScale.scale
end

function ArenaScale.OutFrame(frame: CFrame): CFrame
	return frame.Rotation + ArenaScale.Out(frame.Position)
end

function ArenaScale.In(at: Vector3): Vector3
	return ArenaScale.origin + (at - ArenaScale.origin) / ArenaScale.scale
end

function ArenaScale.InFrame(frame: CFrame): CFrame
	return frame.Rotation + ArenaScale.In(frame.Position)
end

function ArenaScale.Studs(length: number): number
	return length * ArenaScale.scale
end

function ArenaScale.Vector(offset: Vector3): Vector3
	return offset * ArenaScale.scale
end

-- The full-size length of a drawn one, such as a part's Size read back.
function ArenaScale.Unstuds(length: number): number
	return length / ArenaScale.scale
end

function ArenaScale.Unvector(offset: Vector3): Vector3
	return offset / ArenaScale.scale
end

-- Where a full-size point shows in the viewport (Camera:WorldToViewportPoint).
function ArenaScale.Screen(at: Vector3): (Vector3, boolean)
	return Workspace.CurrentCamera:WorldToViewportPoint(ArenaScale.Out(at))
end

-- Shrinks an authored instance (a model, a part, or an effect, light or attachment) to the drawn size, keeping its
-- pivot. Model:ScaleTo covers parts, attachments, joints, particles, beams, trails, smoke, fire, billboards, sounds'
-- roll-off and textures; light ranges and file meshes' scale it leaves alone, so they are done here.
function ArenaScale.Fit(instance: Instance)
	local scale = ArenaScale.scale
	if scale == 1 then
		return
	end
	if instance:IsA("Model") then
		instance:ScaleTo(instance:GetScale() * scale)
	else
		local parent = instance.Parent
		local holder = Instance.new("Model")
		if instance:IsA("PVInstance") then
			local pivot = instance:GetPivot()
			instance.Parent = holder
			holder.WorldPivot = pivot
		else
			local base = Instance.new("Part")
			base.Parent = holder
			instance.Parent = base
			holder.WorldPivot = base.CFrame
		end
		holder:ScaleTo(scale)
		instance.Parent = parent
		holder:Destroy()
	end
	local pieces = instance:GetDescendants()
	table.insert(pieces, instance)
	for _, piece in pieces do
		if piece:IsA("PointLight") or piece:IsA("SpotLight") or piece:IsA("SurfaceLight") then
			piece.Range *= scale
		elseif piece:IsA("SpecialMesh") and piece.MeshType == Enum.MeshType.FileMesh then
			piece.Scale *= scale
		elseif piece:IsA("BillboardGui") then
			-- Negative means no limit; ScaleTo shrinks it into a tiny real one that hides the billboard. The type
			-- definitions lack the property.
			local billboard = piece :: any
			if billboard.DistanceUpperLimit < 0 then
				billboard.DistanceUpperLimit = -1
			end
		end
	end
end

return ArenaScale
