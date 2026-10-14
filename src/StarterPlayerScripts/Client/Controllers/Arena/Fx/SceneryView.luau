--!strict
local Workspace = game:GetService("Workspace")

local SceneryConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/SceneryConfig")
local ArenaScale = require("./ArenaScale")

local MIN_FACING = 0.9

local SceneryView = {}

local reliable = false
local eyeX = 0
local eyeZ = 0
local widthPerDepth = 0

-- Answers "could the side-on camera see this?" from one camera read per update, so animated
-- backdrop pieces can skip property writes while they are off screen.
function SceneryView.Update(origin: Vector3)
	local camera = Workspace.CurrentCamera
	reliable = false
	if not camera then
		return
	end
	local frame = ArenaScale.InFrame(camera.CFrame)
	local viewport = camera.ViewportSize
	if frame.LookVector.Z > -MIN_FACING or viewport.Y <= 0 then
		return
	end
	local eye = frame.Position - origin
	eyeX, eyeZ = eye.X, eye.Z
	local halfHeight = math.tan(math.rad(camera.FieldOfView) / 2)
	widthPerDepth = halfHeight * viewport.X / viewport.Y * SceneryConfig.Quality.CullMargin
	reliable = true
end

function SceneryView.Sees(x: number, z: number, radius: number): boolean
	if not reliable then
		return true
	end
	local depth = eyeZ - z
	if depth <= 0 then
		return true
	end
	return math.abs(x - eyeX) <= depth * widthPerDepth + radius
end

return SceneryView
