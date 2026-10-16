--!strict
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local WeaponSoundConfig = require("@game/ReplicatedStorage/Shared/Config/Weapons/WeaponSoundConfig")
local ArenaScale = require("./ArenaScale")

local SOUNDS = WeaponSoundConfig

export type Props = { VolumeScale: number?, PlaybackSpeed: number? }

local FxSound = {}

-- The arena camera sits far back, so a world position is folded into a small space in front of the listener: on-screen
-- sounds stay loud and pan by screen side, off-screen ones fade. `world` is full size (ArenaScale); the ear keeps its
-- distance from the drawn camera, so every sound is as loud as at full size.
local function earPosition(world: Vector3): Vector3?
	local camera = Workspace.CurrentCamera
	if not camera or camera.ViewportSize.X <= 0 or camera.ViewportSize.Y <= 0 then
		return nil
	end
	local relative = camera.CFrame:PointToObjectSpace(ArenaScale.Out(world))
	local depth = -relative.Z
	if depth <= 0 then
		return nil
	end
	local halfHeight = depth * math.tan(math.rad(camera.FieldOfView / 2))
	local halfWidth = halfHeight * camera.ViewportSize.X / camera.ViewportSize.Y
	local reach = SOUNDS.EarReach
	local screenX = math.clamp(relative.X / halfWidth, -reach, reach)
	local screenY = math.clamp(relative.Y / halfHeight, -reach, reach)
	local offset = Vector3.new(screenX * SOUNDS.EarSpread, screenY * SOUNDS.EarSpread, -SOUNDS.EarDepth)
	return camera.CFrame:PointToWorldSpace(offset)
end

-- `name` is an SFXController sound; `world` places it on screen, nil plays it flat.
function FxSound.Play(name: string, world: Vector3?, props: Props?)
	local sfx = Loader.SFXController
	if not sfx then
		return
	end
	local ear = if world then earPosition(world) else nil
	pcall(function()
		if ear then
			sfx:PlayAt(name, ear, props, "arena")
		else
			sfx:Play(name, props, "arena")
		end
	end)
end

-- A flat copy the caller owns, started `startAt` seconds into the clip; Destroy it to cut it short.
function FxSound.PlayFrom(name: string, startAt: number): Sound?
	local sfx = Loader.SFXController
	if not sfx then
		return nil
	end
	local ok, sound = pcall(function()
		return sfx:PlayFrom(name, startAt)
	end)
	return if ok then sound else nil
end

-- Plays the weapon's named cue from WeaponSoundConfig (a bounce, a split, a pop). `pitch` multiplies the cue's own, so
-- a kit can rise in pitch per bounce or per pierce. Missing cues are silent.
function FxSound.Cue(weaponId: any, cue: string, world: Vector3?, pitch: number?)
	local weapon = if type(weaponId) == "string" then SOUNDS.Weapons[weaponId] else nil
	local cues = if weapon then weapon.cues else nil
	local entry = if cues then cues[cue] else nil
	if not entry then
		return
	end
	FxSound.Play(entry.sound, world, {
		VolumeScale = (entry.volume or 1) * (weapon and weapon.volume or 1),
		PlaybackSpeed = (entry.pitch or 1) * (pitch or 1),
	})
end

return FxSound
