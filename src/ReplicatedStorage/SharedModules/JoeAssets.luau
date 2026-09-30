--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Joe's clips and visual rig are Studio-authored, so they live under ReplicatedStorage.Assets,
-- which default.project.json marks $keepUnknowns so a sync never prunes them. Server and client
-- both load from here, so there is exactly one copy of every clip.
local JoeAssets = {}

function JoeAssets.Folder(): Folder
	return ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Joe") :: Folder
end

function JoeAssets.Animations(): Folder
	return JoeAssets.Folder():WaitForChild("Animations") :: Folder
end

function JoeAssets.VisualTemplate(): Model
	return JoeAssets.Folder():WaitForChild("Visual") :: Model
end

return JoeAssets
